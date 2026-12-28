// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const c = @import("core_if_api");
const fw_core = @import("fw_core");

const error_sink_cap: usize = 128;

const ErrorSinkCapture = struct {
    text: [error_sink_cap]u8 = @splat(0),
    len: u32 = 0,
    dropped: u32 = 0,
};

var capture: ErrorSinkCapture = .{};

fn captureByte(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    const cap: *ErrorSinkCapture = @ptrCast(@alignCast(ctx.?));
    if (cap.len >= error_sink_cap - 1) {
        cap.dropped += 1;
        return;
    }
    cap.text[cap.len] = byte;
    cap.len += 1;
    cap.text[cap.len] = 0;
}

fn captureReset() void {
    capture = .{};
}

fn expectCapture(expected: []const u8) !void {
    try std.testing.expectEqual(@as(u32, 0), capture.dropped);
    try std.testing.expectEqualStrings(expected, capture.text[0..capture.len]);
}

fn bindCapture() void {
    c.ra8_fake_mmap_reset();
    c.ra8_log_set_byte_sink(captureByte, &capture);
    c.ra8_log_init();
}

test "g_ra8_error_sink_log is bound and stateless" {
    try std.testing.expect(fw_core.error_interface.g_ra8_error_sink_log.report != null);
    try std.testing.expect(fw_core.error_interface.g_ra8_error_sink_log.ctx == null);
}

test "sink renders a report as an ERROR line" {
    bindCapture();
    defer c.ra8_log_set_byte_sink(null, null);
    captureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(
        fw_core.error_interface.g_ra8_error_sink_log.ctx,
        "UNIT",
        "degraded sensor",
        c.k_ra8_err_timeout,
    );
    try expectCapture("[UNIT] ERROR: degraded sensor=264\r\n");
}

test "sink substitutes a NULL tag and message" {
    bindCapture();
    defer c.ra8_log_set_byte_sink(null, null);
    captureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(null, null, null, c.k_ra8_err_null_ptr);
    try expectCapture("[ERR_SINK] ERROR: (no message)=1284\r\n");
}

test "sink substitutes only the NULL argument" {
    bindCapture();
    defer c.ra8_log_set_byte_sink(null, null);
    captureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(null, "RETRY", null, c.k_ra8_err_timeout);
    try expectCapture("[RETRY] ERROR: (no message)=264\r\n");
}

test "sink drops a report when no backend sink is installed" {
    bindCapture();
    c.ra8_log_set_byte_sink(null, null);
    captureReset();

    fw_core.error_interface.g_ra8_error_sink_log.report.?(null, "UNIT", "crc mismatch", c.k_ra8_err_crc_mismatch);

    try std.testing.expectEqual(@as(u32, 0), capture.len);
    try std.testing.expectEqual(@as(u32, 0), capture.dropped);
}
