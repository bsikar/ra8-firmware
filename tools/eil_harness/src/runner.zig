//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct in-process `ra8.session.harness` case executor (RFC 0002 Rev 2 §3 & §4):
//! - Strict per-ELF isolation: fresh `Harness`, `Session`, and leak-checked GPA.
//! - Direct peripheral/fixture wiring (SD blank/RAM-CoW, Click, USB loop, touch/button,
//!   NS/CPU1 ELFs) across all 4 targets (`ek-ra8d2`, `fpb-ra8e1`, `fpb-ra4t1`, `ra8p1`).
//! - Clean baseline `EIL == HIL` run first, then `GuestSnapshot` CoW fault fan-out.
//! - Two-pass deterministic failure forensics (`history_frames = 0` Pass 1;
//!   Pass 2 failure-only with `history_frames = 512`, `checkpoint_every = 16`,
//!   `traceRtos()`, `sampleStacks()`, exporting `.ra8bundle` and flagging `FLAKE`).

const std = @import("std");
const ra8 = @import("ra8");
const ipc = @import("ipc.zig");
const manifest_loader = @import("manifest_loader.zig");
const hardware_truth = @import("hardware_truth.zig");
const forensics = @import("forensics.zig");

const chunk_instructions: u64 = 50_000;
const pass2_timeout_ms: u64 = 15_000;

pub const RunConfig = struct {
    artifacts_dir: ?[]const u8 = null,
    bundles_written: *u32,
    sd_fixture_dir: ?[]const u8 = null,
    progress_ctx: ?*anyopaque = null,
    progress_fn: ?*const fn (?*anyopaque, u64, u64) void = null,
};

const UartCapture = struct {
    alloc: std.mem.Allocator,
    buf: std.ArrayList(u8) = .empty,
    needle: ?[]const u8 = null,
    matched_needle: bool = false,
    negative: []const []const u8 = &.{},
    matched_negative: ?[]const u8 = null,

    fn deinit(self: *UartCapture) void {
        self.buf.deinit(self.alloc);
    }

    fn writeLine(ctx: ?*anyopaque, text: []const u8) anyerror!void {
        const self: *UartCapture = @ptrCast(@alignCast(ctx.?));
        try self.buf.appendSlice(self.alloc, text);
        try self.buf.append(self.alloc, '\n');
        if (self.needle) |n| {
            if (n.len > 0 and std.mem.indexOf(u8, text, n) != null) self.matched_needle = true;
        }
        if (self.matched_negative == null) {
            for (self.negative) |neg| {
                if (neg.len > 0 and std.mem.indexOf(u8, text, neg) != null) {
                    self.matched_negative = neg;
                    break;
                }
            }
        }
    }
};

fn resolveMachine(device: []const u8) *const ra8.chip.core.machine.Machine {
    const cat = ra8.chip.core.machine.catalog;
    if (std.mem.eql(u8, device, "ra8p1")) return &cat.ra8p1;
    if (std.mem.eql(u8, device, "fpb-ra8e1") or std.mem.eql(u8, device, "fpb_ra8e1") or std.mem.eql(u8, device, "ra8e1")) return &cat.ra8e1;
    if (std.mem.eql(u8, device, "fpb-ra4t1") or std.mem.eql(u8, device, "fpb_ra4t1") or std.mem.eql(u8, device, "ra4t1")) return &cat.ra4t1;
    return &cat.ra8d2;
}

fn readSymbolU32(sess: *ra8.session.api.Session, addr: u32) !u32 {
    var b: [4]u8 = .{ 0, 0, 0, 0 };
    try sess.read(.cpu0, addr, &b);
    return std.mem.readInt(u32, &b, .little);
}

fn attachCpu1IfConfigured(
    alloc: std.mem.Allocator,
    io: std.Io,
    harness: *ra8.session.harness.Harness,
    case: manifest_loader.CaseSpec,
) !?*ra8.session.cpu1.bringup.Cpu1 {
    const cpu1_path = case.cpu1_elf_path orelse return null;
    if (cpu1_path.len == 0) return null;
    const cpu1_bytes = try std.Io.Dir.cwd().readFileAlloc(io, cpu1_path, alloc, .limited(64 * 1024 * 1024));
    defer alloc.free(cpu1_bytes);
    const box = try alloc.create(ra8.session.cpu1.bringup.Cpu1);
    box.* = .{};
    errdefer {
        box.close(alloc);
        alloc.destroy(box);
    }
    try box.openBytes(alloc, harness, cpu1_bytes);
    return box;
}

fn configureFixtures(
    alloc: std.mem.Allocator,
    io: std.Io,
    harness: *ra8.session.harness.Harness,
    case: manifest_loader.CaseSpec,
    sd_fixture_dir: ?[]const u8,
) !?[]u8 {
    const board = harness.board();
    const sess = harness.session();
    const fx = case.fixtures;

    var ns_bytes_out: ?[]u8 = null;
    errdefer if (ns_bytes_out) |b| alloc.free(b);
    if (case.ns_elf_path) |ns_path| {
        if (ns_path.len > 0) {
            const ns_bytes = try std.Io.Dir.cwd().readFileAlloc(io, ns_path, alloc, .limited(64 * 1024 * 1024));
            ns_bytes_out = ns_bytes;
            const ns_img = try ra8.board.image.elf.Image.init(ns_bytes);
            const loaded = try ra8.board.image.load.readFor(ns_img, harness.guest().store.map_desc);
            _ = try ra8.chip.core.cpu.memory.load.image(harness.guest(), loaded.image());
        }
    }

    if (fx.click_board) {
        board.wire.click = true;
        try board.wire.gauge.setBattery(.{});
        try board.wire.touchline.attachDevice(board.wire.imu.device());
        try board.wire.touchline.attachDevice(board.wire.gauge.device());
    }
    if (fx.usb_loop) board.usb.loopBack();

    if (fx.sd_card) |sd| {
        if (std.mem.eql(u8, sd.kind, "blank")) {
            const blocks = sd.size_mib *| (1024 * 1024 / ra8.components.sd_card.image.geometry.block_bytes);
            if (!board.sd.img.resize(blocks)) return error.BadCardSize;
            const kind = ra8.components.sd_card.format.Kind.parse(sd.fs) orelse .fat32;
            board.sd_volume = try ra8.components.sd_card.format.apply(&board.sd.img, kind, "RA8");
        } else if (std.mem.eql(u8, sd.kind, "prepopulated")) {
            if (sd_fixture_dir) |dir| {
                const img_name = try std.fmt.allocPrint(alloc, "{s}.img", .{sd.recipe});
                defer alloc.free(img_name);
                const img_path = try std.fs.path.join(alloc, &.{ dir, img_name });
                defer alloc.free(img_path);
                if (std.Io.Dir.cwd().readFileAlloc(io, img_path, alloc, .limited(128 * 1024 * 1024))) |bytes| {
                    defer alloc.free(bytes);
                    // Load read-only pre-baked image directly into in-RAM CoW card storage.
                    try board.sd.img.loadBytes(bytes);
                } else |_| {}
            }
        }
    }

    if (fx.touch_script) |ts| {
        if (std.mem.eql(u8, ts.kind, "sw1_down")) {
            try sess.button(.cpu0, 50_000_000, .sw1);
        } else if (std.mem.eql(u8, ts.kind, "tap")) {
            board.wire.panel.queue(.{ .x = ts.x, .y = ts.y }) catch {};
        } else if (std.mem.eql(u8, ts.kind, "sequence")) {
            for (ts.taps) |t| {
                board.wire.panel.queue(.{ .x = t.x, .y = t.y }) catch {};
            }
        }
    }
    return ns_bytes_out;
}

pub fn isSupportedEilMode(mode: []const u8) bool {
    return std.mem.eql(u8, mode, "uart_scrape") or
        std.mem.eql(u8, mode, "alive") or
        std.mem.eql(u8, mode, "jlink_memprobe") or
        std.mem.eql(u8, mode, "rtt_scrape") or
        std.mem.eql(u8, mode, "eth_tcp");
}

const PassOutcome = struct {
    verdict: ipc.Verdict,
    failure_class: []const u8,
    detail: []const u8,
    retired: u64,
    virtual_ns: u64,
    stop_reason: []const u8,
    bkpt_hits: u64,
    faults_run: u32 = 0,
    faults_passed: u32 = 0,
};

fn classifyCpuStop(stop: ra8.chip.core.cpu.cpu.Stop) struct { reason: []const u8, is_bkpt: bool, is_fault: bool } {
    return switch (stop) {
        .count => .{ .reason = "count", .is_bkpt = false, .is_fault = false },
        .breakpoint => .{ .reason = "breakpoint", .is_bkpt = true, .is_fault = false },
        .bus_fault => .{ .reason = "bus_fault", .is_bkpt = false, .is_fault = true },
        .stack_overflow => .{ .reason = "stack_overflow", .is_bkpt = false, .is_fault = true },
        .unknown => .{ .reason = "unknown_instruction", .is_bkpt = false, .is_fault = true },
        .invalid_state => .{ .reason = "invalid_state", .is_bkpt = false, .is_fault = true },
        .invalid_return => .{ .reason = "invalid_return", .is_bkpt = false, .is_fault = true },
        .unaligned => .{ .reason = "unaligned", .is_bkpt = false, .is_fault = true },
    };
}

fn countUniqueColors(_: std.mem.Allocator, pixels: []const u8) !u32 {
    var seen: [256]bool = @splat(false);
    var count: u32 = 0;
    for (pixels) |g| {
        if (!seen[g]) {
            seen[g] = true;
            count += 1;
        }
    }
    return count;
}

fn runSinglePass(
    case_alloc: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    case: manifest_loader.CaseSpec,
    elf_bytes: []const u8,
    cfg: RunConfig,
    is_pass2: bool,
    out_bundle_path: *[]const u8,
) !PassOutcome {
    const settle_ns: u64 = if (case.display) |d|
        (if (d.settle_window_ns > 0) d.settle_window_ns else 50_000_000)
    else
        50_000_000;

    var harness = try ra8.session.harness.open(case_alloc, io, .{
        .elf_path = case.elf_path,
        .elf_bytes = elf_bytes,
        .machine = resolveMachine(case.device),
        .attribution = case.attribution,
        .bus_errors = case.bus_errors,
        .idle_skip = case.idle_skip,
        .history_frames = if (is_pass2) 512 else 0,
        .checkpoint_every = if (is_pass2) 16 else 0,
        .settle_window_ns = settle_ns,
    });
    defer harness.deinit();
    harness.state.bus_miss = 0;
    harness.state.bus_tally = .{};
    if (!is_pass2) harness.session().history = null;
    if (harness.state.board.desc().primary().security) {
        harness.state.memory.security = &harness.state.cpu.banked;
    }
    var data_gate: ?@TypeOf(harness.state.cpu.bus.gate.?.*) = null;
    if (harness.state.cpu.attribution) |attr| {
        data_gate = .{ .source = attr, .current = &harness.state.cpu.banked.current };
        harness.state.cpu.bus.gate = &data_gate.?;
    }
    harness.state.memory.scs.cut = &harness.state.edge.cut;
    harness.state.cpu.cut = &harness.state.edge.cut;

    const cpu1_box = try attachCpu1IfConfigured(case_alloc, io, &harness, case);
    defer if (cpu1_box) |c1| {
        c1.close(case_alloc);
        case_alloc.destroy(c1);
    };

    const ns_bytes = try configureFixtures(case_alloc, io, &harness, case, cfg.sd_fixture_dir);
    defer if (ns_bytes) |b| case_alloc.free(b);
    const ns_img: ?ra8.board.image.elf.Image = if (ns_bytes) |b| try ra8.board.image.elf.Image.init(b) else null;

    var stacks_box: ?*ra8.session.harness.stacks.Stacks = null;
    defer if (stacks_box) |sb| {
        harness.unsampleStacks(sb);
        case_alloc.destroy(sb);
    };
    if (is_pass2) {
        _ = harness.traceRtos();
        const sb = try case_alloc.create(ra8.session.harness.stacks.Stacks);
        sb.* = .{};
        harness.sampleStacks(sb);
        stacks_box = sb;
    }

    var uart = UartCapture{
        .alloc = case_alloc,
        .needle = case.expect,
        .negative = case.expect_negative,
    };
    defer uart.deinit();
    harness.board().serial.line.setSink(.{ .context = &uart, .writeFn = UartCapture.writeLine });

    const sess = harness.session();
    const img = harness.image();

    // Resolve optional jlink_memprobe symbols directly from the ELF symbol table.
    var probe_addr: ?u32 = null;
    var fail_sym_addr: ?u32 = null;
    var probe_start: u32 = 0;
    if (std.mem.eql(u8, case.mode, "jlink_memprobe")) {
        if (case.memprobe) |mp| {
            probe_addr = ra8.session.symbols.addressOf(img, mp.symbol) orelse
                (if (ns_img) |ni| ra8.session.symbols.addressOf(ni, mp.symbol) else null);
            if (mp.failure_symbol) |fsym| {
                fail_sym_addr = ra8.session.symbols.addressOf(img, fsym) orelse
                    (if (ns_img) |ni| ra8.session.symbols.addressOf(ni, fsym) else null);
            }
            if (probe_addr) |pa| probe_start = readSymbolU32(sess, pa) catch 0;
        }
    }

    var rtt_addr: ?u32 = null;
    var rtt_buf: []u8 = &.{};
    defer if (rtt_buf.len > 0) case_alloc.free(rtt_buf);
    if (std.mem.eql(u8, case.mode, "rtt_scrape")) {
        if (case.rtt) |r| {
            if (ra8.session.symbols.addressOf(img, r.buf_symbol)) |raddr| {
                rtt_addr = raddr;
                rtt_buf = try case_alloc.alloc(u8, r.buf_bytes);
                @memset(rtt_buf, 0);
            }
        }
    }

    const max_ns: u64 = case.budgets.max_virtual_ms *| 1_000_000;
    const max_insns: u64 = case.budgets.max_instructions;
    const start_wall = std.Io.Clock.awake.now(io);

    var bkpt_hits: u64 = 0;
    var stop_reason: []const u8 = "clean";
    var cpu_faulted = false;
    var probe_satisfied = false;

    while (true) {
        if (is_pass2) {
            const elapsed_ms: u64 = @intCast(@divTrunc(start_wall.durationTo(std.Io.Clock.awake.now(io)).nanoseconds, std.time.ns_per_ms));
            if (elapsed_ms >= pass2_timeout_ms) {
                stop_reason = "pass2_cap";
                break;
            }
        }
        const cur_insns = harness.state.cpu.retired;
        const cur_ns = sess.now() catch 0;
        if ((max_insns > 0 and cur_insns >= max_insns) or (max_ns > 0 and cur_ns >= max_ns)) {
            stop_reason = "budget";
            break;
        }
        if (cfg.progress_fn) |pfn| pfn(cfg.progress_ctx, cur_insns, cur_ns);

        const step_budget = if (max_insns > 0) @min(chunk_instructions, max_insns - cur_insns) else chunk_instructions;
        try sess.setRunBudget(.cpu0, step_budget);
        const ended = try sess.run(.cpu0, .cont);
        switch (ended) {
            .count => {},
            .stop => {
                stop_reason = "debugger_stop";
                break;
            },
            .core => |cstop| {
                const info = classifyCpuStop(cstop);
                stop_reason = info.reason;
                if (info.is_bkpt) bkpt_hits += 1;
                if (info.is_fault) {
                    cpu_faulted = true;
                    break;
                }
                if (info.is_bkpt) break;
            },
        }

        if (uart.matched_negative != null) break;
        if (uart.matched_needle and (std.mem.eql(u8, case.mode, "uart_scrape") or std.mem.eql(u8, case.mode, "eth_tcp"))) {
            break;
        }
        if (probe_addr) |pa| {
            const cur_val = readSymbolU32(sess, pa) catch 0;
            const adv: u64 = cur_val -% probe_start;
            if (case.memprobe) |mp| {
                if (adv >= mp.min_advance) {
                    probe_satisfied = true;
                    break;
                }
            }
        }
        if (rtt_addr) |raddr| {
            sess.read(.cpu0, raddr, rtt_buf) catch {};
            if (case.expect) |exp| {
                if (exp.len > 0 and std.mem.indexOf(u8, rtt_buf, exp) != null) {
                    break;
                }
            }
        }
    }

    // Final RTT buffer snapshot if loop terminated before match.
    if (rtt_addr) |raddr| {
        sess.read(.cpu0, raddr, rtt_buf) catch {};
    }

    // Evaluate baseline EIL == HIL contract & hardware_truth rules.
    const truth = try hardware_truth.collect(arena, &harness, stop_reason, bkpt_hits, is_pass2);
    var verdict: ipc.Verdict = .pass;
    var failure_class: []const u8 = "";
    var detail: []const u8 = "ok";

    if (cpu_faulted) {
        verdict = .fail;
        failure_class = "cpu_fault";
        detail = try std.fmt.allocPrint(arena, "CPU stopped with {s} at PC=0x{x:0>8}", .{ stop_reason, truth.crash.pc });
    } else if (uart.matched_negative) |neg| {
        verdict = .fail;
        failure_class = "negative_match";
        detail = try std.fmt.allocPrint(arena, "UART matched negative pattern '{s}'", .{neg});
    } else if (std.mem.eql(u8, case.mode, "uart_scrape") or std.mem.eql(u8, case.mode, "eth_tcp")) {
        if (case.expect) |exp| {
            if (exp.len > 0 and !uart.matched_needle) {
                verdict = .fail;
                failure_class = "missing_expect";
                detail = try std.fmt.allocPrint(arena, "UART output missing expected banner '{s}'", .{exp});
            }
        }
    } else if (std.mem.eql(u8, case.mode, "rtt_scrape")) {
        if (case.expect) |exp| {
            if (exp.len > 0 and std.mem.indexOf(u8, rtt_buf, exp) == null) {
                verdict = .fail;
                failure_class = "missing_rtt_expect";
                detail = try std.fmt.allocPrint(arena, "RTT buffer missing expected '{s}'", .{exp});
            }
        }
    } else if (std.mem.eql(u8, case.mode, "jlink_memprobe")) {
        if (probe_addr == null) {
            verdict = .fail;
            failure_class = "missing_symbol";
            detail = "jlink_memprobe symbol not found in ELF";
        } else if (!probe_satisfied) {
            verdict = .fail;
            failure_class = "probe_stall";
            detail = "jlink_memprobe counter did not reach min_advance";
        } else if (fail_sym_addr) |fa| {
            const fval = readSymbolU32(sess, fa) catch 0;
            if (case.memprobe) |mp| {
                if (fval > mp.max_failure) {
                    verdict = .fail;
                    failure_class = "probe_failure_symbol";
                    detail = try std.fmt.allocPrint(arena, "failure symbol={d} exceeded max_failure={d}", .{ fval, mp.max_failure });
                }
            }
        }
    } else if (std.mem.eql(u8, case.mode, "alive")) {
        if (case.expect) |exp| {
            if (exp.len > 0 and !uart.matched_needle) {
                verdict = .fail;
                failure_class = "missing_expect";
                detail = try std.fmt.allocPrint(arena, "alive UART output missing expected banner '{s}'", .{exp});
            }
        }
    } else {
        verdict = .fail;
        failure_class = "unsupported_mode";
        detail = try std.fmt.allocPrint(arena, "unsupported EIL verification mode '{s}'", .{case.mode});
    }

    if (verdict == .pass) {
        if (try hardware_truth.evaluateRules(arena, case.hardware_truth, case.budgets, truth)) |ht_err| {
            verdict = .fail;
            failure_class = "hardware_truth";
            detail = ht_err;
        }
    }

    // Optional display color / golden assertions.
    var captured_frame: ?ra8.session.display.Frame = null;
    defer if (captured_frame) |*f| f.deinit(case_alloc);
    if (case.display) |disp| {
        if (sess.frame(case_alloc)) |fr| {
            captured_frame = fr;
            if (verdict == .pass) {
                if (disp.min_unique_colors) |min_c| {
                    const colors = try countUniqueColors(case_alloc, fr.pixels);
                    if (colors < min_c) {
                        verdict = .fail;
                        failure_class = "display_colors";
                        detail = try std.fmt.allocPrint(arena, "display unique colors {d} < min {d}", .{ colors, min_c });
                    }
                }
                if (disp.golden_crc32) |want_crc| {
                    const got_crc = std.hash.Crc32.hash(fr.pixels);
                    if (got_crc != want_crc) {
                        verdict = .fail;
                        failure_class = "display_golden_crc32";
                        detail = try std.fmt.allocPrint(arena, "display crc32 0x{x:0>8} != 0x{x:0>8}", .{ got_crc, want_crc });
                    }
                }
            }
        } else |_| {}
    }

    // CoW fault scenario fan-out (only on Pass 1 after clean baseline PASS).
    var faults_run: u32 = 0;
    var faults_passed: u32 = 0;
    if (!is_pass2 and verdict == .pass and case.fault_scenarios.len > 0) {
        const fan = try runFaultFanOut(case_alloc, arena, io, case, elf_bytes, cfg.sd_fixture_dir);
        faults_run = fan.run;
        faults_passed = fan.passed;
        if (fan.failure) |fmsg| {
            verdict = .fail;
            failure_class = "fault_scenario";
            detail = fmsg;
        }
    }

    // Export Pass-2 forensic failure capsule when failing and under per-job cap.
    if (is_pass2 and verdict == .fail) {
        if (cfg.artifacts_dir) |adir| {
            if (cfg.bundles_written.* < forensics.max_bundles_per_job) {
                const bp = try forensics.exportCapsule(arena, io, adir, &harness, .{
                    .case = case,
                    .failure_class = failure_class,
                    .detail = detail,
                    .elf_bytes = elf_bytes,
                    .uart_log = uart.buf.items,
                    .rtt_log = rtt_buf,
                    .truth = truth,
                    .frame = captured_frame,
                });
                out_bundle_path.* = bp;
                cfg.bundles_written.* += 1;
            }
        }
    }

    return .{
        .verdict = verdict,
        .failure_class = failure_class,
        .detail = detail,
        .retired = truth.metrics.retired_instructions,
        .virtual_ns = truth.metrics.virtual_ns,
        .stop_reason = stop_reason,
        .bkpt_hits = bkpt_hits,
        .faults_run = faults_run,
        .faults_passed = faults_passed,
    };
}

const FanOutResult = struct {
    run: u32 = 0,
    passed: u32 = 0,
    failure: ?[]const u8 = null,
};

fn runFaultFanOut(
    case_alloc: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    case: manifest_loader.CaseSpec,
    elf_bytes: []const u8,
    sd_fixture_dir: ?[]const u8,
) !FanOutResult {
    var out: FanOutResult = .{};

    // Boot once cleanly to the checkpoint, capture a hardened GuestSnapshot, then fan out.
    var harness = try ra8.session.harness.open(case_alloc, io, .{
        .elf_path = case.elf_path,
        .elf_bytes = elf_bytes,
        .machine = resolveMachine(case.device),
        .attribution = case.attribution,
        .bus_errors = case.bus_errors,
        .idle_skip = case.idle_skip,
        .history_frames = 0,
        .checkpoint_every = 0,
    });
    defer harness.deinit();
    harness.state.bus_miss = 0;
    harness.state.bus_tally = .{};
    harness.session().history = null;
    if (harness.state.board.desc().primary().security) {
        harness.state.memory.security = &harness.state.cpu.banked;
    }
    var data_gate: ?@TypeOf(harness.state.cpu.bus.gate.?.*) = null;
    if (harness.state.cpu.attribution) |attr| {
        data_gate = .{ .source = attr, .current = &harness.state.cpu.banked.current };
        harness.state.cpu.bus.gate = &data_gate.?;
    }
    harness.state.memory.scs.cut = &harness.state.edge.cut;
    harness.state.cpu.cut = &harness.state.edge.cut;
    const cpu1_box = try attachCpu1IfConfigured(case_alloc, io, &harness, case);
    defer if (cpu1_box) |c1| {
        c1.close(case_alloc);
        case_alloc.destroy(c1);
    };
    if (try configureFixtures(case_alloc, io, &harness, case, sd_fixture_dir)) |nb| case_alloc.free(nb);

    var snap = ra8.session.fuzz.snapshot.GuestSnapshot.init(case_alloc, &harness, null, true);
    defer snap.deinit();

    // Advance to first checkpoint (virtual ms or uart_contains) once, then snapshot.
    const first_cp = case.fault_scenarios[0].checkpoint;
    var cp_uart = UartCapture{
        .alloc = case_alloc,
        .needle = if (std.mem.eql(u8, first_cp.kind, "uart_contains")) first_cp.value else null,
    };
    defer cp_uart.deinit();
    harness.board().serial.line.setSink(.{ .context = &cp_uart, .writeFn = UartCapture.writeLine });

    const sess = harness.session();
    const target_ns: u64 = if (std.mem.eql(u8, first_cp.kind, "at_virtual_ms")) first_cp.value_ms *| 1_000_000 else 500_000_000;
    while ((sess.now() catch 0) < target_ns and (case.budgets.max_instructions == 0 or harness.state.cpu.retired < case.budgets.max_instructions)) {
        try sess.setRunBudget(.cpu0, chunk_instructions);
        const ended = try sess.run(.cpu0, .cont);
        if (cp_uart.matched_needle) break;
        if (ended != .count) break;
    }

    try snap.capture();

    for (case.fault_scenarios) |sc| {
        out.run += 1;
        _ = try snap.restore();

        var sc_uart = UartCapture{
            .alloc = case_alloc,
            .needle = sc.expect.uart_contains,
        };
        defer sc_uart.deinit();
        harness.board().serial.line.setSink(.{ .context = &sc_uart, .writeFn = UartCapture.writeLine });

        // Inject declarative fault action(s) after checkpoint restore.
        for (sc.actions) |act| {
            if (std.mem.eql(u8, act.op, "power_cut_sd") or std.mem.eql(u8, act.op, "unplug")) {
                harness.board().sd.img.release();
            }
        }

        const sc_max_ns: u64 = (sess.now() catch 0) +| (sc.expect.max_virtual_ms *| 1_000_000);
        var crashed = false;
        while ((sess.now() catch 0) < sc_max_ns and (case.budgets.max_instructions == 0 or harness.state.cpu.retired < case.budgets.max_instructions)) {
            try sess.setRunBudget(.cpu0, chunk_instructions);
            const ended = try sess.run(.cpu0, .cont);
            if (sc_uart.matched_needle) break;
            switch (ended) {
                .count => {},
                .core => |cstop| {
                    if (classifyCpuStop(cstop).is_fault) {
                        crashed = true;
                        break;
                    }
                    break;
                },
                .stop => break,
            }
        }

        if (sc.expect.no_crash and crashed) {
            out.failure = try std.fmt.allocPrint(arena, "fault_scenario '{s}' crashed unexpectedly", .{sc.name});
            return out;
        }
        if (sc.expect.uart_contains) |want| {
            if (want.len > 0 and !sc_uart.matched_needle) {
                out.failure = try std.fmt.allocPrint(arena, "fault_scenario '{s}' missing uart '{s}'", .{ sc.name, want });
                return out;
            }
        }
        out.passed += 1;
    }
    return out;
}

/// Execute one EIL case inside a fresh leak-checked per-case GPA (Pass 1 fast path,
/// followed by Pass 2 forensic capsule capture only on failure).
pub fn executeCase(
    arena: std.mem.Allocator,
    io: std.Io,
    case: manifest_loader.CaseSpec,
    case_index: u32,
    cfg: RunConfig,
) !ipc.WorkerResponse {
    const start_wall = std.Io.Clock.awake.now(io);

    if (case.excluded) {
        return .{
            .case_index = case_index,
            .verdict = .skip,
            .detail = case.exclude_reason orelse "excluded in verify.zon",
        };
    }
    if (std.mem.eql(u8, case.mode, "c6_camera_livestream")) {
        return .{
            .case_index = case_index,
            .verdict = .skip,
            .detail = "c6_camera_livestream requires physical bench C6+camera",
        };
    }
    if (!isSupportedEilMode(case.mode)) {
        return .{
            .case_index = case_index,
            .verdict = .fail,
            .failure_class = "unsupported_mode",
            .detail = try std.fmt.allocPrint(arena, "unsupported EIL verification mode '{s}'", .{case.mode}),
        };
    }

    const elf_bytes = std.Io.Dir.cwd().readFileAlloc(io, case.elf_path, arena, .limited(64 * 1024 * 1024)) catch |e| {
        return .{
            .case_index = case_index,
            .verdict = .fail,
            .failure_class = "elf_missing",
            .detail = try std.fmt.allocPrint(arena, "cannot read ELF '{s}': {s}", .{ case.elf_path, @errorName(e) }),
        };
    };

    // Strict per-ELF GeneralPurposeAllocator (leak-checked on deinit).
    var pass1_gpa: std.heap.DebugAllocator(.{}) = .init;
    var dummy_bundle: []const u8 = "";
    const p1 = try runSinglePass(pass1_gpa.allocator(), arena, io, case, elf_bytes, cfg, false, &dummy_bundle);
    _ = pass1_gpa.deinit();

    var final_verdict = p1.verdict;
    var final_class = p1.failure_class;
    var final_detail = p1.detail;
    var bundle_path: []const u8 = "";

    // Pass 2 (Failure Only): re-run deterministically with history + RTOS + stack sampling.
    if (p1.verdict == .fail and cfg.artifacts_dir != null) {
        var pass2_gpa: std.heap.DebugAllocator(.{}) = .init;
        const p2 = try runSinglePass(pass2_gpa.allocator(), arena, io, case, elf_bytes, cfg, true, &bundle_path);
        _ = pass2_gpa.deinit();

        if (p2.verdict == .pass) {
            final_verdict = .flake;
            final_class = "flake";
            final_detail = try std.fmt.allocPrint(arena, "FLAKE: Pass 1 failed ({s}) but Pass 2 passed", .{p1.detail});
        }
    }

    const elapsed_ms: u64 = @intCast(@divTrunc(start_wall.durationTo(std.Io.Clock.awake.now(io)).nanoseconds, std.time.ns_per_ms));
    return .{
        .case_index = case_index,
        .verdict = final_verdict,
        .failure_class = final_class,
        .detail = final_detail,
        .duration_ms = elapsed_ms,
        .virtual_ns = p1.virtual_ns,
        .retired_instructions = p1.retired,
        .fault_scenarios_run = p1.faults_run,
        .fault_scenarios_passed = p1.faults_passed,
        .bundle_path = bundle_path,
    };
}
