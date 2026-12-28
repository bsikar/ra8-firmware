// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_esp_hosted_log`.
//! Drives the esp-hosted logging bridge (`ra8_esp_hosted_log`) via a
//! byte sink registered with `ra8_log_set_byte_sink`.

const std = @import("std");
const ep = @import("ra8_c6proto").esp_port;
const fw_core = @import("fw_core");

const t_log_sink_cap: usize = 512;
const t_log_dump_over: u32 = 40;
const t_log_dump_shown: usize = 32;
const t_log_dump_per_byte: usize = 3;

const t_log_level_below_min: c_int = -5;
const t_log_level_above_max: c_int = 99;
const t_log_vwrite_int: c_int = 5;

const t_log_retry_arg: u32 = 7;
const t_log_edge_arg: u32 = 0xAB;
const t_log_alloc_size: usize = 1600;

var sink_buf: [t_log_sink_cap]u8 = @splat(0);
var sink_len: u32 = 0;

fn vaArgFor(
    comptime Fn: type,
    comptime idx: usize,
    ap: *std.builtin.VaList,
) @typeInfo(Fn).@"fn".param_types[idx].? {
    const Target = @typeInfo(Fn).@"fn".param_types[idx].?;
    return switch (@typeInfo(Target)) {
        .pointer => if (@typeInfo(std.builtin.VaList) == .pointer) @ptrCast(ap.*) else @ptrCast(ap),
        else => @bitCast(ap.*),
    };
}

fn sink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    if (sink_len < t_log_sink_cap - 1) {
        sink_buf[sink_len] = byte;
        sink_len += 1;
        sink_buf[sink_len] = 0;
    }
}

fn sinkReset() void {
    sink_len = 0;
    sink_buf[0] = 0;
}

fn sinkInit() void {
    fw_core.log.init();
    fw_core.log.setByteSink(sink, null);
    sinkReset();
}

fn sinkDeinit() void {
    fw_core.log.setByteSink(null, null);
}

fn assertLine(tag: []const u8, level: []const u8, msg: []const u8) !void {
    var want_buf: [t_log_sink_cap]u8 = undefined;
    const want = try std.fmt.bufPrint(&want_buf, "[{s}] {s}: {s}\r\n", .{ tag, level, msg });
    try std.testing.expectEqualStrings(want, sink_buf[0..sink_len]);
}

fn assertSilent() !void {
    try std.testing.expectEqual(@as(u32, 0), sink_len);
}

fn assertInfoLine(tag: []const u8, msg: []const u8) !void {
    if (comptime ep.types.RA8_LOG_LEVEL >= ep.types.RA8_LOG_LEVEL_INFO) {
        try assertLine(tag, "INFO", msg);
    } else {
        try assertSilent();
    }
}

fn assertDebugLine(tag: []const u8, msg: []const u8) !void {
    if (comptime ep.types.RA8_LOG_LEVEL >= ep.types.RA8_LOG_LEVEL_DEBUG) {
        try assertLine(tag, "DEBUG", msg);
    } else {
        try assertSilent();
    }
}

fn vwrite(level: c_int, tag: ?[*:0]const u8, fmt: ?[*:0]const u8, ...) callconv(.c) void {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    ep.log.logVwrite(
        level,
        tag,
        fmt,
        vaArgFor(@TypeOf(ep.log.logVwrite), 3, &ap),
    );
}

// Must run first so it observes the load-time default threshold.
test "log level default and clamping" {
    try std.testing.expectEqual(@as(c_int, ep.types.ESP_LOG_INFO), ep.log.logLevelGet());

    ep.log.ra8_esp_hosted_log_level_set("rpc_core", @as(c_int, ep.types.ESP_LOG_WARN));
    try std.testing.expectEqual(@as(c_int, ep.types.ESP_LOG_WARN), ep.log.logLevelGet());

    ep.log.ra8_esp_hosted_log_level_set(null, t_log_level_below_min);
    try std.testing.expectEqual(@as(c_int, ep.types.ESP_LOG_NONE), ep.log.logLevelGet());

    ep.log.ra8_esp_hosted_log_level_set(null, t_log_level_above_max);
    try std.testing.expectEqual(@as(c_int, ep.types.ESP_LOG_VERBOSE), ep.log.logLevelGet());

    // Both bounds are inclusive: setting exact extremes is not clamping.
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_NONE));
    try std.testing.expectEqual(@as(c_int, ep.types.ESP_LOG_NONE), ep.log.logLevelGet());
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));
    try std.testing.expectEqual(@as(c_int, ep.types.ESP_LOG_VERBOSE), ep.log.logLevelGet());
}

test "log accepts threshold" {
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_INFO));
    try std.testing.expect(ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_INFO)));
    try std.testing.expect(!ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_NONE)));
    try std.testing.expect(!ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_DEBUG)));
    try std.testing.expect(!ep.log.logAccepts(-1));

    try std.testing.expect(ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_ERROR)));
    try std.testing.expect(ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_WARN)));

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));
    try std.testing.expect(ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_DEBUG)));
    try std.testing.expect(ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_VERBOSE)));

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_NONE));
    try std.testing.expect(!ep.log.logAccepts(@as(c_int, ep.types.ESP_LOG_ERROR)));

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));
}

test "log level mapping" {
    sinkInit();
    defer sinkDeinit();
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_ERROR), "H_t", "code %d", @as(c_int, -3));
    try assertLine("H_t", "ERROR", "code -3");

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_WARN), "H_t", "retry %u", t_log_retry_arg);
    try assertLine("H_t", "WARN", "retry 7");

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(
        @as(c_int, ep.types.ESP_LOG_INFO),
        "H_t",
        "link %s",
        @as(?[*]const u8, "up"),
    );
    try assertInfoLine("H_t", "link up");

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_DEBUG), "H_t", "edge %x", t_log_edge_arg);
    try assertDebugLine("H_t", "edge ab");

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_VERBOSE), "H_t", "frame %u", @as(u32, 1));
    try assertDebugLine("H_t", "frame 1");
}

test "log write guards" {
    sinkInit();
    defer sinkDeinit();
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_ERROR));

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_ERROR), "H_t", "kept");
    try assertLine("H_t", "ERROR", "kept");

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_WARN), "H_t", "dropped");
    try assertSilent();

    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_ERROR), "H_t", null);
    try assertSilent();

    // Null tag falls back to the bridge tag ("C6LINK").
    sinkReset();
    ep.log.ra8_esp_hosted_log_write(@as(c_int, ep.types.ESP_LOG_ERROR), null, "anon");
    try assertLine("C6LINK", "ERROR", "anon");

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));
}

test "log vwrite direct" {
    sinkInit();
    defer sinkDeinit();
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_WARN));

    sinkReset();
    vwrite(
        @as(c_int, ep.types.ESP_LOG_WARN),
        "H_v",
        "n=%d s=%s",
        t_log_vwrite_int,
        @as(?[*]const u8, "ok"),
    );
    try assertLine("H_v", "WARN", "n=5 s=ok");

    sinkReset();
    vwrite(@as(c_int, ep.types.ESP_LOG_INFO), "H_v", "filtered");
    try assertSilent();

    sinkReset();
    vwrite(@as(c_int, ep.types.ESP_LOG_WARN), "H_v", null);
    try assertSilent();

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));
}

test "log hexdump" {
    sinkInit();
    defer sinkDeinit();
    const bytes = [_]u8{ 0x00, 0x0F, 0xA5 };
    var wide: [t_log_dump_over]u8 = @splat(0);

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));

    sinkReset();
    ep.log.ra8_esp_hosted_log_hexdump(@as(c_int, ep.types.ESP_LOG_ERROR), "H_d", &bytes, bytes.len);
    try assertLine("H_d", "ERROR", "00 0f a5 ");

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_NONE));
    sinkReset();
    ep.log.ra8_esp_hosted_log_hexdump(@as(c_int, ep.types.ESP_LOG_ERROR), "H_d", &bytes, bytes.len);
    try assertSilent();

    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));

    sinkReset();
    ep.log.ra8_esp_hosted_log_hexdump(@as(c_int, ep.types.ESP_LOG_ERROR), "H_d", null, bytes.len);
    try assertSilent();

    sinkReset();
    ep.log.ra8_esp_hosted_log_hexdump(@as(c_int, ep.types.ESP_LOG_ERROR), "H_d", &bytes, 0);
    try assertSilent();

    for (0..t_log_dump_over) |i| {
        wide[i] = @intCast(i);
    }
    sinkReset();
    ep.log.ra8_esp_hosted_log_hexdump(@as(c_int, ep.types.ESP_LOG_ERROR), "H_d", &wide, t_log_dump_over);
    const framing = "[H_d] ERROR: ".len + "\r\n".len;
    const payload = t_log_dump_shown * t_log_dump_per_byte;
    try std.testing.expectEqual(@as(u32, @intCast(framing + payload)), sink_len);

    sinkReset();
    ep.log.ra8_esp_hosted_log_hexdump(@as(c_int, ep.types.ESP_LOG_ERROR), null, &bytes, bytes.len);
    try assertLine("C6LINK", "ERROR", "00 0f a5 ");
}

test "log mem dump" {
    sinkInit();
    defer sinkDeinit();
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));

    if (comptime ep.types.RA8_LOG_LEVEL >= ep.types.RA8_LOG_LEVEL_INFO) {
        sinkReset();
        ep.log.ra8_esp_hosted_mem_dump("probe");
        const captured = sink_buf[0..sink_len];
        try std.testing.expect(std.mem.indexOf(u8, captured, "[C6LINK] INFO: probe: pool free ") != null);
        try std.testing.expect(std.mem.indexOf(u8, captured, " fragments\r\n") != null);

        sinkReset();
        ep.log.ra8_esp_hosted_mem_dump(null);
        const unnamed = sink_buf[0..sink_len];
        try std.testing.expect(std.mem.indexOf(u8, unnamed, "(unnamed): pool free ") != null);
    } else {
        sinkReset();
        ep.log.ra8_esp_hosted_mem_dump("probe");
        try assertSilent();
        ep.log.ra8_esp_hosted_mem_dump(null);
        try assertSilent();
    }
}

test "log alloc failed" {
    sinkInit();
    defer sinkDeinit();
    ep.log.ra8_esp_hosted_log_level_set(null, @as(c_int, ep.types.ESP_LOG_VERBOSE));

    sinkReset();
    ep.log.ra8_esp_hosted_alloc_failed("internal_h_malloc", t_log_alloc_size);
    try assertLine("C6LINK", "ERROR", "internal_h_malloc: pool cannot serve 1600 bytes");

    sinkReset();
    ep.log.ra8_esp_hosted_alloc_failed(null, 0);
    try assertLine("C6LINK", "ERROR", "(unnamed): pool cannot serve 0 bytes");
}
