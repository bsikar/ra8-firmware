//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_eil bench`: measures single-core MIPS, CoW `GuestSnapshot` restore
//! latency (min/avg/p95/max microseconds), and multi-worker pool throughput &
//! peak RSS across `N` OS-isolated workers.

const std = @import("std");
const builtin = @import("builtin");
const ra8 = @import("ra8");
const manifest_loader = @import("manifest_loader.zig");
const reports = @import("reports.zig");
const supervisor = @import("supervisor.zig");

pub const BenchOptions = struct {
    elf_path: []const u8,
    device: []const u8 = "ek-ra8d2",
    instructions: u64 = 200_000,
    cow_iters: u32 = 50,
    workers: usize = 2,
    worker_exe: []const u8,
    mem_limit_bytes: u64 = 1024 * 1024 * 1024,
    timeout_ms: u64 = 30_000,
};

pub const BenchResult = struct {
    elf_path: []const u8,
    device: []const u8,
    retired_instructions: u64,
    exec_elapsed_ns: u64,
    mips: f64,
    cow_iters: u32,
    cow_min_us: f64,
    cow_avg_us: f64,
    cow_p95_us: f64,
    cow_max_us: f64,
    workers: usize,
    pool_cases: usize,
    pool_wall_ms: u64,
    pool_retired: u64,
    pool_mips: f64,
    self_peak_rss_kib: u64,
    children_peak_rss_kib: u64,
};

fn resolveMachine(device: []const u8) *const ra8.chip.core.machine.Machine {
    const cat = ra8.chip.core.machine.catalog;
    if (std.mem.eql(u8, device, "ra8p1")) return &cat.ra8p1;
    if (std.mem.eql(u8, device, "fpb-ra8e1") or std.mem.eql(u8, device, "fpb_ra8e1") or std.mem.eql(u8, device, "ra8e1")) return &cat.ra8e1;
    if (std.mem.eql(u8, device, "fpb-ra4t1") or std.mem.eql(u8, device, "fpb_ra4t1") or std.mem.eql(u8, device, "ra4t1")) return &cat.ra4t1;
    return &cat.ra8d2;
}

fn peakRssKib(who: i32) u64 {
    if (builtin.os.tag == .linux) {
        var ru: std.os.linux.rusage = std.mem.zeroes(std.os.linux.rusage);
        const rc = std.os.linux.getrusage(who, &ru);
        if (rc == 0 and ru.maxrss > 0) return @intCast(ru.maxrss);
    }
    return 0;
}

fn lessThanU64(_: void, a: u64, b: u64) bool {
    return a < b;
}

pub fn run(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    opts: BenchOptions,
) !BenchResult {
    const elf_bytes = try std.Io.Dir.cwd().readFileAlloc(io, opts.elf_path, arena, .limited(64 * 1024 * 1024));
    const machine = resolveMachine(opts.device);

    // 1. Measure single-core in-process execution throughput (MIPS).
    var harness = try ra8.session.harness.open(gpa, io, .{
        .elf_path = opts.elf_path,
        .elf_bytes = elf_bytes,
        .machine = machine,
        .bus_errors = true,
        .idle_skip = true,
        .history_frames = 0,
        .checkpoint_every = 0,
    });
    defer harness.deinit();
    harness.state.bus_miss = 0;
    harness.state.bus_tally = .{};
    harness.session().history = null;

    const sess = harness.session();
    const target_insns = @max(@as(u64, 1), opts.instructions);
    const max_virtual_ns: u64 = 5_000_000_000;
    const max_wall_ns: i96 = 5 * std.time.ns_per_s;
    const t0 = std.Io.Clock.awake.now(io);
    while (harness.state.cpu.retired < target_insns) {
        if ((sess.now() catch 0) >= max_virtual_ns) break;
        if (t0.durationTo(std.Io.Clock.awake.now(io)).nanoseconds >= max_wall_ns) break;
        const rem = target_insns - harness.state.cpu.retired;
        try sess.setRunBudget(.cpu0, @min(rem, 50_000));
        const ended = try sess.run(.cpu0, .cont);
        if (ended != .count) break;
    }
    const t1 = std.Io.Clock.awake.now(io);
    const exec_ns: u64 = @intCast(@max(@as(i96, 1), t0.durationTo(t1).nanoseconds));
    const retired = harness.state.cpu.retired;
    const mips = (@as(f64, @floatFromInt(retired)) / (@as(f64, @floatFromInt(exec_ns)) / 1e9)) / 1e6;

    // 2. Measure CoW GuestSnapshot capture + dirty-step + restore latency.
    var snap = ra8.session.fuzz.snapshot.GuestSnapshot.init(gpa, &harness, null, true);
    defer snap.deinit();
    try snap.capture();

    const iters = @max(@as(u32, 1), opts.cow_iters);
    const samples = try arena.alloc(u64, iters);
    var sum_ns: u128 = 0;
    for (0..iters) |k| {
        try sess.setRunBudget(.cpu0, 64);
        _ = sess.run(.cpu0, .cont) catch {};
        const r0 = std.Io.Clock.awake.now(io);
        _ = try snap.restore();
        const r1 = std.Io.Clock.awake.now(io);
        const dt: u64 = @intCast(@max(@as(i96, 0), r0.durationTo(r1).nanoseconds));
        samples[k] = dt;
        sum_ns += dt;
    }
    std.mem.sort(u64, samples, {}, lessThanU64);
    const p95_idx = @min(samples.len - 1, (samples.len * 95) / 100);
    const min_us = @as(f64, @floatFromInt(samples[0])) / 1000.0;
    const max_us = @as(f64, @floatFromInt(samples[samples.len - 1])) / 1000.0;
    const avg_us = (@as(f64, @floatFromInt(sum_ns)) / @as(f64, @floatFromInt(iters))) / 1000.0;
    const p95_us = @as(f64, @floatFromInt(samples[p95_idx])) / 1000.0;

    // 3. Measure N-worker pool throughput and peak RSS.
    const n_workers = @max(@as(usize, 1), opts.workers);
    const pool_cases = try arena.alloc(manifest_loader.CaseSpec, n_workers);
    for (0..n_workers) |wi| {
        pool_cases[wi] = .{
            .id = try std.fmt.allocPrint(arena, "bench/worker_{d}", .{wi}),
            .app = try std.fmt.allocPrint(arena, "bench_{d}", .{wi}),
            .board = opts.device,
            .device = opts.device,
            .elf_path = opts.elf_path,
            .mode = "alive",
            .budgets = .{
                .max_virtual_ms = 5_000,
                .max_instructions = target_insns,
            },
        };
    }

    const summary = try supervisor.runPool(gpa, arena, io, pool_cases, .{
        .worker_exe = opts.worker_exe,
        .workers = n_workers,
        .mem_limit_bytes = opts.mem_limit_bytes,
        .case_timeout_ms = opts.timeout_ms,
    });
    var pool_retired: u64 = 0;
    for (summary.cases) |c| pool_retired += c.retired_instructions;
    const wall_ms = @max(@as(u64, 1), summary.wall_ms);
    const pool_mips = (@as(f64, @floatFromInt(pool_retired)) / (@as(f64, @floatFromInt(wall_ms)) / 1000.0)) / 1e6;

    const rusage_self: i32 = 0;
    const rusage_children: i32 = -1;

    return .{
        .elf_path = opts.elf_path,
        .device = opts.device,
        .retired_instructions = retired,
        .exec_elapsed_ns = exec_ns,
        .mips = mips,
        .cow_iters = iters,
        .cow_min_us = min_us,
        .cow_avg_us = avg_us,
        .cow_p95_us = p95_us,
        .cow_max_us = max_us,
        .workers = n_workers,
        .pool_cases = pool_cases.len,
        .pool_wall_ms = summary.wall_ms,
        .pool_retired = pool_retired,
        .pool_mips = pool_mips,
        .self_peak_rss_kib = peakRssKib(rusage_self),
        .children_peak_rss_kib = peakRssKib(rusage_children),
    };
}

pub fn formatBenchJson(alloc: std.mem.Allocator, r: BenchResult) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;
    try w.writeAll("{\n  \"schema_version\": 1,\n  \"engine\": \"ra8_eil\",\n  \"elf\": ");
    try reports.writeJsonString(w, r.elf_path);
    try w.writeAll(",\n  \"device\": ");
    try reports.writeJsonString(w, r.device);
    try w.print(
        ",\n  \"exec\": {{\"retired_instructions\":{d},\"elapsed_ns\":{d},\"mips\":{d:.3}}},\n" ++
            "  \"cow_restore\": {{\"iters\":{d},\"min_us\":{d:.2},\"avg_us\":{d:.2},\"p95_us\":{d:.2},\"max_us\":{d:.2}}},\n" ++
            "  \"pool\": {{\"workers\":{d},\"cases\":{d},\"wall_ms\":{d},\"retired_instructions\":{d},\"aggregate_mips\":{d:.3}}},\n" ++
            "  \"rss_kib\": {{\"self_peak\":{d},\"children_peak\":{d}}}\n}}\n",
        .{
            r.retired_instructions,
            r.exec_elapsed_ns,
            r.mips,
            r.cow_iters,
            r.cow_min_us,
            r.cow_avg_us,
            r.cow_p95_us,
            r.cow_max_us,
            r.workers,
            r.pool_cases,
            r.pool_wall_ms,
            r.pool_retired,
            r.pool_mips,
            r.self_peak_rss_kib,
            r.children_peak_rss_kib,
        },
    );
    return aw.toOwnedSlice();
}

pub fn formatBenchTable(alloc: std.mem.Allocator, r: BenchResult) ![]u8 {
    return std.fmt.allocPrint(
        alloc,
        "ra8_eil bench ({s}, {s}):\n" ++
            "  exec:        {d} insns in {d:.2} ms ({d:.3} MIPS)\n" ++
            "  cow restore: {d} iters | min={d:.1}us avg={d:.1}us p95={d:.1}us max={d:.1}us\n" ++
            "  worker pool: {d} workers, {d} cases, wall={d}ms, retired={d} ({d:.3} agg MIPS)\n" ++
            "  peak rss:    self={d} KiB | children={d} KiB\n",
        .{
            r.device,
            r.elf_path,
            r.retired_instructions,
            @as(f64, @floatFromInt(r.exec_elapsed_ns)) / 1e6,
            r.mips,
            r.cow_iters,
            r.cow_min_us,
            r.cow_avg_us,
            r.cow_p95_us,
            r.cow_max_us,
            r.workers,
            r.pool_cases,
            r.pool_wall_ms,
            r.pool_retired,
            r.pool_mips,
            r.self_peak_rss_kib,
            r.children_peak_rss_kib,
        },
    );
}
