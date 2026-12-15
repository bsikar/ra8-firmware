//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fault tests for bounded RABOOK import source-key streaming.

const std = @import("std");
const testing = std.testing;
const ra8_core = @import("ra8_core");
const rabook_import = @import("rabook_import");

const CrcReader = struct {
    data: [*]const u8,
    len: u32,
    off: u32 = 0,
    calls: u32 = 0,
    fail_call: u32 = 0,
    report_excess: bool = false,
};

fn internalCrcRead(ctx: ?*anyopaque, buf: ?[*]u8, requested: u32, out_read: ?*u32) callconv(.c) ra8_core.err.ra8_err_t {
    const rd: *CrcReader = @ptrCast(@alignCast(ctx.?));
    rd.calls += 1;
    if (rd.fail_call != 0 and rd.calls == rd.fail_call) {
        return ra8_core.err.k_ra8_err_hw_timeout;
    }
    if (rd.report_excess) {
        out_read.?.* = requested + 1;
        return ra8_core.err.k_ra8_ok;
    }
    var available: u32 = rd.len - rd.off;
    if (available > requested) {
        available = requested;
    }
    if (available != 0) {
        @memcpy(buf.?[0..available], rd.data[rd.off..][0..available]);
        rd.off += available;
    }
    out_read.?.* = available;
    return ra8_core.err.k_ra8_ok;
}

test "rabook import CRC exact bounded success" {
    const data = [_]u8{ 'a', 'b', 'c', 'd' };
    var rd = CrcReader{ .data = &data, .len = data.len };
    var buf: [3]u8 = @splat(0);
    var size: u32 = std.math.maxInt(u32);
    var crc: u32 = 0;

    try testing.expectEqual(
        ra8_core.err.k_ra8_ok,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, data.len, &buf, buf.len, 2, &size, &crc),
    );
    try testing.expectEqual(@as(u32, data.len), size);
    try testing.expectEqual(@as(u32, 0xED82CD11), crc);
    try testing.expectEqual(@as(u32, 3), rd.calls);

    var empty = CrcReader{ .data = &data, .len = 0 };
    size = std.math.maxInt(u32);
    crc = std.math.maxInt(u32);
    try testing.expectEqual(
        ra8_core.err.k_ra8_ok,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &empty, 0, &buf, buf.len, 1, &size, &crc),
    );
    try testing.expectEqual(@as(u32, 0), size);
    try testing.expectEqual(@as(u32, 0), crc);
    try testing.expectEqual(@as(u32, 1), empty.calls);
}

test "rabook import CRC preflight rejection" {
    const data = [_]u8{ 1, 2, 3 };
    var rd = CrcReader{ .data = &data, .len = data.len };
    var buf: [1]u8 = @splat(0);
    var size: u32 = 0x11223344;
    var crc: u32 = 0x55667788;

    try testing.expectEqual(
        ra8_core.err.k_ra8_err_null_ptr,
        rabook_import.rabook_import_crc_stream_test(null, &rd, data.len, &buf, buf.len, std.math.maxInt(u32), &size, &crc),
    );
    try testing.expectEqual(@as(u32, 0), rd.calls);

    try testing.expectEqual(
        ra8_core.err.k_ra8_err_invalid_size,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, data.len, &buf, buf.len, 2, &size, &crc),
    );
    try testing.expectEqual(@as(u32, 0), rd.calls);
    try testing.expectEqual(@as(u32, 0x11223344), size);
    try testing.expectEqual(@as(u32, 0x55667788), crc);

    try testing.expectEqual(
        ra8_core.err.k_ra8_err_invalid_size,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, data.len, &buf, 0, std.math.maxInt(u32), &size, &crc),
    );
    try testing.expectEqual(@as(u32, 0), rd.calls);

    try testing.expectEqual(
        ra8_core.err.k_ra8_err_invalid_size,
        rabook_import.rabook_import_crc_stream_test(
            internalCrcRead,
            &rd,
            @as(u64, std.math.maxInt(u32)) + 1,
            &buf,
            buf.len,
            std.math.maxInt(u32),
            &size,
            &crc,
        ),
    );
    try testing.expectEqual(@as(u32, 0), rd.calls);
}

test "rabook import CRC progress faults preserve outputs" {
    const data = [_]u8{ 1, 2, 3, 4 };
    var buf: [4]u8 = @splat(0);
    var size: u32 = 0x11223344;
    var crc: u32 = 0x55667788;

    var rd = CrcReader{ .data = &data, .len = 0 };
    try testing.expectEqual(
        ra8_core.err.k_ra8_err_invalid_size,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, 1, &buf, buf.len, 1, &size, &crc),
    );
    try testing.expectEqual(@as(u32, 0x11223344), size);
    try testing.expectEqual(@as(u32, 0x55667788), crc);

    rd = .{ .data = &data, .len = 2 };
    try testing.expectEqual(
        ra8_core.err.k_ra8_err_invalid_size,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, 3, &buf, buf.len, 1, &size, &crc),
    );
    try testing.expectEqual(@as(u32, 0x11223344), size);
    try testing.expectEqual(@as(u32, 0x55667788), crc);
}

test "rabook import CRC read faults preserve outputs" {
    const data = [_]u8{ 1, 2, 3, 4 };
    var buf: [4]u8 = @splat(0);
    var size: u32 = 0x11223344;
    var crc: u32 = 0x55667788;

    var rd = CrcReader{ .data = &data, .len = data.len, .report_excess = true };
    try testing.expectEqual(
        ra8_core.err.k_ra8_err_invalid_size,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, 3, &buf, buf.len, 1, &size, &crc),
    );

    rd = .{ .data = &data, .len = data.len };
    try testing.expectEqual(
        ra8_core.err.k_ra8_err_invalid_size,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, 3, &buf, buf.len, 1, &size, &crc),
    );

    rd = .{ .data = &data, .len = data.len, .fail_call = 1 };
    try testing.expectEqual(
        ra8_core.err.k_ra8_err_hw_timeout,
        rabook_import.rabook_import_crc_stream_test(internalCrcRead, &rd, 3, &buf, buf.len, 1, &size, &crc),
    );
    try testing.expectEqual(@as(u32, 0x11223344), size);
    try testing.expectEqual(@as(u32, 0x55667788), crc);
}
