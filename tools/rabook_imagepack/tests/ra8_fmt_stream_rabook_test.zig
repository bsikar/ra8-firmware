//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Strict streamed RBKC inspector tests over a production-built book.
//! Builds real bounded RBKC fixtures and verifies strict streamed inspection,
//! corruption rejection, reporting, and workspace limits. Also supports
//! `--emit <path>` for CLI integration testing.

const std = @import("std");
const c = @import("c");
const fix = @import("rabook_compile_test_fixture");

const k_test_chunk_bytes: u32 = 128;
const k_test_rbkc_cap: usize = 16384;
const k_test_compressed_cap: usize = 512;
const k_test_table_cap: u32 = 64;
const k_test_scratch_cap: usize = 1024;
const k_test_report_cap: usize = 8192;

const TestObject = struct {
    bytes: [*]u8,
    len: u32 = 0,
    cap: u32 = 0,
    max_step: u32 = 0,
};

const TestReport = struct {
    bytes: [k_test_report_cap]u8 = @splat(0),
    used: u32 = 0,
    reject: bool = false,
};

var s_fixture: fix.ra8_test_rabook_fixture_t = std.mem.zeroes(fix.ra8_test_rabook_fixture_t);
var s_rbkc: [k_test_rbkc_cap]u8 = @splat(0);
var s_input: [k_test_chunk_bytes]u8 = @splat(0);
var s_compressed: [k_test_compressed_cap]u8 = @splat(0);
var s_offsets: [k_test_table_cap]u64 = @splat(0);
var s_compressor: [c.k_ra8_compress_scratch_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_inspect_table: [k_test_table_cap]u64 = @splat(0);
var s_inspect_compressed: [k_test_compressed_cap]u8 = @splat(0);
var s_inspect_chunk: [k_test_chunk_bytes]u8 = @splat(0);
var s_inspect_scratch: [k_test_scratch_cap]u8 = @splat(0);

fn internalLog(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn internalFlatRead(
    opaque_ctx: ?*anyopaque,
    offset: u32,
    dst: [*c]u8,
    requested: u32,
    out_read: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const object: *const TestObject = @ptrCast(@alignCast(opaque_ctx.?));
    out_read.* = 0;
    if (offset > object.len or requested > (object.len - offset)) {
        return c.k_ra8_err_invalid_size;
    }
    @memcpy(dst[0..requested], object.bytes[offset .. offset + requested]);
    out_read.* = requested;
    return c.k_ra8_ok;
}

fn internalWriteAt(
    opaque_ctx: ?*anyopaque,
    offset: u64,
    src: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const object: *TestObject = @ptrCast(@alignCast(opaque_ctx.?));
    out_written.* = 0;
    if (offset > object.cap or @as(u64, requested) > (@as(u64, object.cap) - offset)) {
        return c.k_ra8_err_invalid_size;
    }
    const off: usize = @intCast(offset);
    @memcpy(object.bytes[off .. off + requested], src[0..requested]);
    out_written.* = requested;
    return c.k_ra8_ok;
}

fn internalReadAt(
    opaque_ctx: ?*anyopaque,
    offset: u64,
    dst: [*c]u8,
    requested: usize,
    out_read: [*c]usize,
) callconv(.c) c.ra8_err_t {
    const object: *const TestObject = @ptrCast(@alignCast(opaque_ctx.?));
    out_read.* = 0;
    if (offset >= object.len) return c.k_ra8_ok;
    const off: usize = @intCast(offset);
    var count: usize = @min(requested, @as(usize, object.len) - off);
    if (object.max_step != 0 and count > object.max_step) {
        count = object.max_step;
    }
    @memcpy(dst[0..count], object.bytes[off .. off + count]);
    out_read.* = count;
    return c.k_ra8_ok;
}

fn internalValidate(opaque_ctx: ?*anyopaque, expected_size: u64) callconv(.c) c.ra8_err_t {
    const object: *const TestObject = @ptrCast(@alignCast(opaque_ctx.?));
    return if (object.len == expected_size) c.k_ra8_ok else c.k_ra8_err_validation_failed;
}

fn internalReport(opaque_ctx: ?*anyopaque, bytes: [*c]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const report: *TestReport = @ptrCast(@alignCast(opaque_ctx.?));
    if (report.reject) return c.k_ra8_fail;
    if (len >= (k_test_report_cap - report.used)) return c.k_ra8_err_no_mem;
    @memcpy(report.bytes[report.used .. report.used + len], bytes[0..len]);
    report.used += @intCast(len);
    report.bytes[report.used] = 0;
    return c.k_ra8_ok;
}

fn internalBuild(corrupt_inner: bool) !u32 {
    s_fixture = std.mem.zeroes(fix.ra8_test_rabook_fixture_t);
    @memset(&s_rbkc, 0);
    var ctx: c.fw_rabook_ctx_t = std.mem.zeroes(c.fw_rabook_ctx_t);
    fix.ra8_test_rabook_init(&s_fixture, &ctx);
    var roundtrip: fix.ra8_test_rabook_roundtrip_t = std.mem.zeroes(fix.ra8_test_rabook_roundtrip_t);
    fix.ra8_test_rabook_populate(&s_fixture, &ctx, &roundtrip, false);

    var blob: ?*const anyopaque = null;
    var flat_len: u32 = 0;
    if (c.fw_rabook_finalize(&ctx, &blob, &flat_len) != c.k_ra8_ok) return error.TestFailed;
    if (@as(?*const anyopaque, @ptrCast(&s_fixture.out)) != blob) return error.TestFailed;
    if (corrupt_inner) {
        s_fixture.out[flat_len - 1] ^= 0x01;
    }

    var flat: TestObject = .{
        .bytes = &s_fixture.out,
        .len = flat_len,
        .cap = flat_len,
    };
    var packed_obj: TestObject = .{
        .bytes = &s_rbkc,
        .len = 0,
        .cap = s_rbkc.len,
    };
    var ws: c.fw_rabook_container_workspace_t = .{
        .input = &s_input,
        .compressed = &s_compressed,
        .compressor = &s_compressor,
        .offsets = &s_offsets,
        .input_cap = s_input.len,
        .compressed_cap = s_compressed.len,
        .compressor_cap = s_compressor.len,
        .offset_cap = k_test_table_cap,
    };
    var rbkc_len: u64 = 0;
    if (c.fw_rabook_container_write(
        internalFlatRead,
        &flat,
        flat_len,
        k_test_chunk_bytes,
        internalWriteAt,
        &packed_obj,
        &ws,
        &rbkc_len,
    ) != c.k_ra8_ok) {
        return error.TestFailed;
    }
    if (rbkc_len > s_rbkc.len) return error.TestFailed;
    return @intCast(rbkc_len);
}

fn internalInspect(
    object: *TestObject,
    verbose: bool,
    table_cap: u32,
    capture: *TestReport,
) c.ra8_err_t {
    const source: c.fw_fmt_source_t = .{
        .read_at = internalReadAt,
        .validate = internalValidate,
        .ctx = object,
        .size = object.len,
    };
    var workspace: c.fw_fmt_rabook_inspect_workspace_t = .{
        .table = &s_inspect_table,
        .table_cap = table_cap,
        .compressed = &s_inspect_compressed,
        .compressed_cap = s_inspect_compressed.len,
        .chunk = &s_inspect_chunk,
        .chunk_cap = s_inspect_chunk.len,
        .scratch = &s_inspect_scratch,
        .scratch_cap = s_inspect_scratch.len,
    };
    const report: c.fw_fmt_sink_t = .{
        .write = internalReport,
        .ctx = capture,
    };
    return c.fw_fmt_rabook_inspect_stream(&source, verbose, &workspace, &report);
}

fn testValid() !void {
    const rbkc_len = try internalBuild(false);
    var object: TestObject = .{
        .bytes = &s_rbkc,
        .len = rbkc_len,
        .cap = rbkc_len,
        .max_step = 7,
    };
    var capture: TestReport = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        internalInspect(&object, false, k_test_table_cap, &capture),
    );
    const flat_len = c.book_header(&s_fixture.out).*.total_size;
    const chunks = (flat_len + k_test_chunk_bytes - 1) / k_test_chunk_bytes;
    var expected_buf: [512]u8 = @splat(0);
    const expected = try std.fmt.bufPrint(
        &expected_buf,
        "RBKC rabook container: {d} bytes\n" ++
            "  chunk_bytes    : {d}\n" ++
            "  inflated_total : {d}\n" ++
            "  chunk_count    : {d}\n" ++
            "  reserved       : 0\n" ++
            "verdict: VALID (chunk table monotonic and complete)\n",
        .{ rbkc_len, k_test_chunk_bytes, flat_len, chunks },
    );
    try std.testing.expectEqualStrings(expected, capture.bytes[0..capture.used]);
}

fn testFaults() !void {
    var rbkc_len = try internalBuild(false);
    var object: TestObject = .{
        .bytes = &s_rbkc,
        .len = rbkc_len,
        .cap = rbkc_len,
    };
    var capture: TestReport = .{};
    s_rbkc[0] = 'X';
    try std.testing.expect(internalInspect(&object, false, k_test_table_cap, &capture) != c.k_ra8_ok);
    try std.testing.expectEqualStrings(
        "verdict: INVALID (strict RBKC/RABOOK1 validation failed)\n",
        capture.bytes[0..capture.used],
    );

    rbkc_len = try internalBuild(true);
    object = .{
        .bytes = &s_rbkc,
        .len = rbkc_len,
        .cap = rbkc_len,
    };
    capture = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_range_check_failed,
        internalInspect(&object, false, k_test_table_cap, &capture),
    );

    capture = .{};
    try std.testing.expect(internalInspect(&object, false, 1, &capture) != c.k_ra8_ok);
}

fn testSinkFault() !void {
    const rbkc_len = try internalBuild(false);
    var object: TestObject = .{
        .bytes = &s_rbkc,
        .len = rbkc_len,
        .cap = rbkc_len,
    };
    var capture: TestReport = .{ .reject = true };
    try std.testing.expectEqual(
        c.k_ra8_fail,
        internalInspect(&object, true, k_test_table_cap, &capture),
    );
}

fn internalEmit(path: [*:0]const u8) u8 {
    const len = internalBuild(false) catch return 1;
    const fd = c.open(path, c.O_WRONLY | c.O_CREAT | c.O_TRUNC, @as(c.mode_t, 0o600));
    if (fd < 0) return 1;
    var done: u32 = 0;
    while (done < len) {
        const wrote = c.write(fd, &s_rbkc[done], len - done);
        if (wrote <= 0) {
            _ = c.close(fd);
            return 1;
        }
        done += @intCast(wrote);
    }
    return if (c.close(fd) == 0) 0 else 1;
}

pub fn main(init: std.process.Init) !u8 {
    c.ra8_log_set_byte_sink(internalLog, null);
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 3 and std.mem.eql(u8, args[1], "--emit")) {
        return internalEmit(args[2].ptr);
    }
    testValid() catch return 1;
    testFaults() catch return 1;
    testSinkFault() catch return 1;
    return 0;
}
