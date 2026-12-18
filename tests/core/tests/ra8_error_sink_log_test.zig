// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_error_sink_log.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const fw_core = @import("fw_core");

const k_error_sink_cap: usize = 128;

const ErrorSinkCapture = struct {
    text: [k_error_sink_cap]u8 = @splat(0),
    len: u32 = 0,
    dropped: u32 = 0,
};

var s_capture: ErrorSinkCapture = .{};

fn internalCaptureByte(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    const cap: *ErrorSinkCapture = @ptrCast(@alignCast(ctx.?));
    if (cap.len >= k_error_sink_cap - 1) {
        cap.dropped += 1;
        return;
    }
    cap.text[cap.len] = byte;
    cap.len += 1;
    cap.text[cap.len] = 0;
}

fn internalCaptureReset() void {
    s_capture = .{};
}

fn internalExpectCapture(expected: []const u8) !void {
    try std.testing.expectEqual(@as(u32, 0), s_capture.dropped);
    try std.testing.expectEqualStrings(expected, s_capture.text[0..s_capture.len]);
}

fn internalBindCapture() void {
    c.ra8_fake_mmap_reset();
    c.ra8_log_set_byte_sink(internalCaptureByte, &s_capture);
    c.ra8_log_init();
}

test "g_ra8_error_sink_log is bound and stateless" {
    try std.testing.expect(fw_core.error_interface.g_ra8_error_sink_log.report != null);
    try std.testing.expect(fw_core.error_interface.g_ra8_error_sink_log.ctx == null);
}

test "sink renders a report as an ERROR line" {
    internalBindCapture();
    defer c.ra8_log_set_byte_sink(null, null);
    internalCaptureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(
        fw_core.error_interface.g_ra8_error_sink_log.ctx,
        "UNIT",
        "degraded sensor",
        c.k_ra8_err_timeout,
    );
    try internalExpectCapture("[UNIT] ERROR: degraded sensor=264\r\n");
}

test "sink substitutes a NULL tag and message" {
    internalBindCapture();
    defer c.ra8_log_set_byte_sink(null, null);
    internalCaptureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(null, null, null, c.k_ra8_err_null_ptr);
    try internalExpectCapture("[ERR_SINK] ERROR: (no message)=1284\r\n");
}

test "sink substitutes only the NULL argument" {
    internalBindCapture();
    defer c.ra8_log_set_byte_sink(null, null);
    internalCaptureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(null, "RETRY", null, c.k_ra8_err_timeout);
    try internalExpectCapture("[RETRY] ERROR: (no message)=264\r\n");
}

test "sink drops a report when no backend sink is installed" {
    internalBindCapture();
    c.ra8_log_set_byte_sink(null, null);
    internalCaptureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(null, "UNIT", "crc mismatch", c.k_ra8_err_crc_mismatch);

    try std.testing.expectEqual(@as(u32, 0), s_capture.len);
    try std.testing.expectEqual(@as(u32, 0), s_capture.dropped);
}
