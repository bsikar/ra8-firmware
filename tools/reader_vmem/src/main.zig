//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Drive the real ra8_vmem/ra8_vsource archive with a deterministic reader trace.

const std = @import("std");
const c = @import("vmem_c");
const workspace = @import("workspace.zig");
const trace_io = @import("trace_io.zig");

const max_budget: u32 = 1024;
const def_budget: u32 = 256;

const header_frames: u32 = 4;
const chapters: u32 = 24;
const chap_min_fr: u32 = 8;
const chap_span_fr: u32 = 160;
const backglance_pct: u32 = 12;
const toc_rounds: u32 = 600;
const toc_read_fr: u32 = 6;
const sr_rounds: u32 = 40;
const sr_hot_pass: u32 = 3;
const sr_hot_fr: u32 = 200;
const sr_scan_fr: u32 = 1200;
const pct_base: u32 = 100;
const max_objs: u32 = 2;

const fill_mul: u64 = 2654435761;
const fill_shift: u6 = 24;
const rng_seed: u64 = 0x9E3779B97F4A7C15;

const max_workspace_bytes: usize =
    (@as(usize, max_budget) * (workspace.frame_bytes + @sizeOf(c.ra8_vmem_frame_t) + @sizeOf(c.ra8_vmem_key_t))) +
    (@as(usize, workspace.bucket_count) * @sizeOf(i32)) +
    (3 * (workspace.max_alignment - 1));

var s_reader_workspace: [max_workspace_bytes]u8 align(workspace.max_alignment) = undefined;

pub export fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void {
    trace_io.diag("[ra8_log] ");
    trace_io.diagZ(tag);
    trace_io.diag(": ");
    trace_io.diagZ(message);
    trace_io.diag("\n");
}

pub export fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void {
    trace_io.diag("[ra8_log] ");
    trace_io.diagZ(tag);
    trace_io.diag(": ");
    trace_io.diagZ(message);
    trace_io.diag(" =");
    trace_io.diagU64(value);
    trace_io.diag("\n");
}

const Chapter = struct { first: u32, count: u32 };
const Book = struct { bytes: u64 };

const Driver = struct {
    chapters: [chapters]Chapter = undefined,
    total_frames: u32 = 0,
    rng: u64 = rng_seed,
    vm: *c.ra8_vmem_t = undefined,
    trace: *trace_io.Trace = undefined,
    object_id: u32 = 0,
    accesses: u64 = 0,
    failed: bool = false,
};

fn nextRng(state: *u64) u64 {
    var v = state.*;
    v ^= v << 13;
    v ^= v >> 7;
    v ^= v << 17;
    state.* = v;
    return v;
}

fn below(state: *u64, span: u32) u32 {
    return if (span == 0) 0 else @intCast(nextRng(state) % span);
}

fn bookRead(context: ?*anyopaque, offset: u64, buffer: [*c]u8, length: u32) callconv(.c) c.ra8_err_t {
    const book_ptr: ?*const Book = @ptrCast(@alignCast(context));
    if (book_ptr == null or buffer == null) return c.k_ra8_err_null_ptr;
    const book = book_ptr.?;
    if (offset > book.bytes or length > (book.bytes - offset)) return c.k_ra8_err_out_of_range;
    var i: u32 = 0;
    while (i < length) : (i += 1) {
        const abs = offset + i;
        buffer[i] = @truncate((abs *% fill_mul) >> fill_shift);
    }
    return c.k_ra8_ok;
}

fn layoutBook(driver: *Driver) void {
    var cursor: u32 = header_frames;
    for (&driver.chapters) |*ch| {
        const count = chap_min_fr + below(&driver.rng, chap_span_fr);
        ch.* = .{ .first = cursor, .count = count };
        cursor += count;
    }
    driver.total_frames = cursor;
}

fn touch(driver: *Driver, frame: u32) void {
    const offset: u64 = @as(u64, frame) * workspace.frame_bytes;
    var page: ?*anyopaque = null;
    const get_rc = c.ra8_vmem_get(driver.vm, driver.object_id, offset, &page);
    if (get_rc == c.k_ra8_ok) {
        if (c.ra8_vmem_put(driver.vm, page) != c.k_ra8_ok) {
            driver.failed = true;
        }
    } else {
        trace_io.diag("vm_get(frame ");
        trace_io.diagU64(frame);
        trace_io.diag(") failed: ");
        trace_io.diagU64(@intCast(get_rc));
        trace_io.diag("\n");
        driver.failed = true;
    }
    if (!driver.trace.reference(driver.object_id, frame)) {
        driver.failed = true;
    }
    driver.accesses += 1;
}

fn touchHeader(driver: *Driver) void {
    var f: u32 = 0;
    while (f < header_frames) : (f += 1) touch(driver, f);
}

fn phaseLinear(driver: *Driver) void {
    for (driver.chapters) |ext| {
        var idx: u32 = 0;
        while (idx < ext.count) : (idx += 1) {
            const frame = ext.first + idx;
            touchHeader(driver);
            touch(driver, frame);
            const glance = below(&driver.rng, pct_base) < backglance_pct;
            if (glance and idx > 0) touch(driver, frame - 1);
        }
    }
}

fn phaseToc(driver: *Driver) void {
    var r: u32 = 0;
    while (r < toc_rounds) : (r += 1) {
        touchHeader(driver);
        const ext = driver.chapters[below(&driver.rng, chapters)];
        var p: u32 = 0;
        while (p < toc_read_fr and p < ext.count) : (p += 1) {
            touch(driver, ext.first + p);
        }
    }
}

fn phaseScan(driver: *Driver) void {
    var scan_at: u32 = header_frames + sr_hot_fr;
    var r: u32 = 0;
    while (r < sr_rounds) : (r += 1) {
        var pass: u32 = 0;
        while (pass < sr_hot_pass) : (pass += 1) {
            var hot: u32 = 0;
            while (hot < sr_hot_fr) : (hot += 1) touch(driver, header_frames + hot);
        }
        const span = driver.total_frames - header_frames;
        var scan: u32 = 0;
        while (scan < sr_scan_fr) : (scan += 1) {
            touch(driver, header_frames + ((scan_at + scan) % span));
        }
        scan_at += sr_scan_fr;
    }
}

fn reportRate(hits: u32, accesses: u64) void {
    const scaled: u64 = if (accesses != 0)
        ((@as(u64, hits) * 10000) + (accesses / 2)) / accesses
    else
        0;
    trace_io.diagU64(scaled / 100);
    trace_io.diag(".");
    const frac = scaled % 100;
    if (frac < 10) trace_io.diag("0");
    trace_io.diagU64(frac);
}

fn printUsage() void {
    trace_io.diag("usage: reader_vmem [TRACE [FRAME_BUDGET]]\ncompiled maximum frame budget: ");
    trace_io.diagU64(max_budget);
    trace_io.diag("\n");
}

fn execute(io: std.Io, trace_path: []const u8, budget: u32) bool {
    var driver = Driver{};
    layoutBook(&driver);
    const book = Book{ .bytes = @as(u64, driver.total_frames) * workspace.frame_bytes };

    const need = workspace.require(budget) orelse {
        trace_io.diag("reader_vmem: invalid workspace requirement\n");
        return false;
    };
    if (budget > max_budget or need.total_bytes > s_reader_workspace.len) {
        trace_io.diag("reader_vmem: budget ");
        trace_io.diagU64(budget);
        trace_io.diag(" requires ");
        trace_io.diagU64(need.total_bytes);
        trace_io.diag(" workspace bytes; compiled max budget ");
        trace_io.diagU64(max_budget);
        trace_io.diag(" provides ");
        trace_io.diagU64(s_reader_workspace.len);
        trace_io.diag(" bytes\n");
        return false;
    }

    const view = workspace.bind(&s_reader_workspace, need) orelse {
        trace_io.diag("reader_vmem: cache workspace/source setup failed\n");
        return false;
    };
    var objects: [max_objs]c.ra8_vsource_obj_t = std.mem.zeroes([max_objs]c.ra8_vsource_obj_t);
    var sources: c.ra8_vsource_t = std.mem.zeroes(c.ra8_vsource_t);
    if (c.ra8_vsource_init(&sources, &objects, max_objs) != c.k_ra8_ok or
        c.ra8_vsource_add_paged(&sources, bookRead, @constCast(&book), 0, book.bytes, &driver.object_id) != c.k_ra8_ok)
    {
        trace_io.diag("reader_vmem: cache workspace/source setup failed\n");
        return false;
    }

    var vm: c.ra8_vmem_t = std.mem.zeroes(c.ra8_vmem_t);
    var cfg: c.ra8_vmem_cfg_t = std.mem.zeroes(c.ra8_vmem_cfg_t);
    cfg.frame_mem = view.frame_mem;
    cfg.frame_bytes = workspace.frame_bytes;
    cfg.frame_count = budget;
    cfg.meta = view.meta;
    cfg.keys = view.keys;
    cfg.buckets = view.buckets;
    cfg.bucket_count = workspace.bucket_count;
    cfg.loader = c.ra8_vsource_loader;
    cfg.loader_ctx = &sources;
    if (c.ra8_vmem_init(&vm, &cfg) != c.k_ra8_ok) {
        trace_io.diag("reader_vmem: vmem setup failed\n");
        return false;
    }

    var trace = trace_io.Trace.begin(io, trace_path) orelse {
        trace_io.diag("reader_vmem: cannot open trace file ");
        trace_io.diag(trace_path);
        trace_io.diag("\n");
        return false;
    };

    driver.vm = &vm;
    driver.trace = &trace;
    phaseLinear(&driver);
    phaseToc(&driver);
    phaseScan(&driver);

    var hits: u32 = 0;
    var misses: u32 = 0;
    var evictions: u32 = 0;
    const stats_ok = c.ra8_vmem_stats(&vm, &hits, &misses, &evictions) == c.k_ra8_ok;
    const run_ok = !driver.failed and stats_ok;
    if (!run_ok or !trace.commit()) {
        trace.abort();
        trace_io.diag("reader_vmem: trace generation failed\n");
        return false;
    }

    trace_io.diag("reader_vmem: book=");
    trace_io.diagU64(driver.total_frames);
    trace_io.diag(" frames (");
    trace_io.diagU64(book.bytes);
    trace_io.diag(" bytes), budget=");
    trace_io.diagU64(budget);
    trace_io.diag(" frames\n  accesses=");
    trace_io.diagU64(driver.accesses);
    trace_io.diag("  trace=");
    trace_io.diag(trace_path);
    trace_io.diag("\n  ra8_vmem SLRU: hits=");
    trace_io.diagU64(hits);
    trace_io.diag(" misses=");
    trace_io.diagU64(misses);
    trace_io.diag(" evictions=");
    trace_io.diagU64(evictions);
    trace_io.diag("  hit_rate=");
    reportRate(hits, driver.accesses);
    trace_io.diag("%\n");
    return true;
}

pub fn main(init: std.process.Init) !u8 {
    const raw_args = try init.minimal.args.toSlice(init.arena.allocator());
    if (raw_args.len > 3 or (raw_args.len > 1 and std.mem.eql(u8, raw_args[1], "--help"))) {
        printUsage();
        return if (raw_args.len > 3) 2 else 0;
    }
    const trace_path: []const u8 = if (raw_args.len > 1) raw_args[1] else "reader_vmem.trace";
    var budget: u32 = def_budget;
    if (raw_args.len > 2) {
        budget = std.fmt.parseInt(u32, raw_args[2], 10) catch {
            printUsage();
            return 2;
        };
        if (budget == 0) {
            printUsage();
            return 2;
        }
    }
    return if (execute(init.io, trace_path, budget)) 0 else 1;
}
