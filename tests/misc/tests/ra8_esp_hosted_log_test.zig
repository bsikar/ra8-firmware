// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_esp_hosted_log.c`.
//! Drives the esp-hosted logging bridge (`ra8_esp_hosted_log.c`) via a
//! byte sink registered with `ra8_log_set_byte_sink`.

const std = @import("std");
const c = @import("misc_part2_esp_compat");

const k_t_log_sink_cap: usize = 512;
const k_t_log_dump_over: u32 = 40;
const k_t_log_dump_shown: usize = 32;
const k_t_log_dump_per_byte: usize = 3;

const k_t_log_level_below_min: c_int = -5;
const k_t_log_level_above_max: c_int = 99;
const k_t_log_vwrite_int: c_int = 5;

const k_t_log_retry_arg: u32 = 7;
const k_t_log_edge_arg: u32 = 0xAB;
const k_t_log_alloc_size: usize = 1600;

var s_sink_buf: [k_t_log_sink_cap]u8 = @splat(0);
var s_sink_len: u32 = 0;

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

fn internalSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    if (s_sink_len < k_t_log_sink_cap - 1) {
        s_sink_buf[s_sink_len] = byte;
        s_sink_len += 1;
        s_sink_buf[s_sink_len] = 0;
    }
}

fn internalSinkReset() void {
    s_sink_len = 0;
    s_sink_buf[0] = 0;
}

fn internalSinkInit() void {
    c.ra8_log_init();
    c.ra8_log_set_byte_sink(internalSink, null);
    internalSinkReset();
}

fn internalSinkDeinit() void {
    c.ra8_log_set_byte_sink(null, null);
}

fn internalAssertLine(tag: []const u8, level: []const u8, msg: []const u8) !void {
    var want_buf: [k_t_log_sink_cap]u8 = undefined;
    const want = try std.fmt.bufPrint(&want_buf, "[{s}] {s}: {s}\r\n", .{ tag, level, msg });
    try std.testing.expectEqualStrings(want, s_sink_buf[0..s_sink_len]);
}

fn internalAssertSilent() !void {
    try std.testing.expectEqual(@as(u32, 0), s_sink_len);
}

fn internalAssertInfoLine(tag: []const u8, msg: []const u8) !void {
    if (comptime c.RA8_LOG_LEVEL >= c.RA8_LOG_LEVEL_INFO) {
        try internalAssertLine(tag, "INFO", msg);
    } else {
        try internalAssertSilent();
    }
}

fn internalAssertDebugLine(tag: []const u8, msg: []const u8) !void {
    if (comptime c.RA8_LOG_LEVEL >= c.RA8_LOG_LEVEL_DEBUG) {
        try internalAssertLine(tag, "DEBUG", msg);
    } else {
        try internalAssertSilent();
    }
}

fn internalVwrite(level: c_int, tag: [*c]const u8, fmt: [*c]const u8, ...) callconv(.c) void {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    c.priv_ra8_esp_hosted_log_vwrite(
        level,
        tag,
        fmt,
        vaArgFor(@TypeOf(c.priv_ra8_esp_hosted_log_vwrite), 3, &ap),
    );
}

// Must run first so it observes the load-time default threshold.
test "log level default and clamping" {
    try std.testing.expectEqual(@as(c_int, c.ESP_LOG_INFO), c.priv_ra8_esp_hosted_log_level_get());

    c.ra8_esp_hosted_log_level_set("rpc_core", @as(c_int, c.ESP_LOG_WARN));
    try std.testing.expectEqual(@as(c_int, c.ESP_LOG_WARN), c.priv_ra8_esp_hosted_log_level_get());

    c.ra8_esp_hosted_log_level_set(null, k_t_log_level_below_min);
    try std.testing.expectEqual(@as(c_int, c.ESP_LOG_NONE), c.priv_ra8_esp_hosted_log_level_get());

    c.ra8_esp_hosted_log_level_set(null, k_t_log_level_above_max);
    try std.testing.expectEqual(@as(c_int, c.ESP_LOG_VERBOSE), c.priv_ra8_esp_hosted_log_level_get());

    // Both bounds are inclusive: setting exact extremes is not clamping.
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_NONE));
    try std.testing.expectEqual(@as(c_int, c.ESP_LOG_NONE), c.priv_ra8_esp_hosted_log_level_get());
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));
    try std.testing.expectEqual(@as(c_int, c.ESP_LOG_VERBOSE), c.priv_ra8_esp_hosted_log_level_get());
}

test "log accepts threshold" {
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_INFO));
    try std.testing.expect(c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_INFO)));
    try std.testing.expect(!c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_NONE)));
    try std.testing.expect(!c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_DEBUG)));
    try std.testing.expect(!c.priv_ra8_esp_hosted_log_accepts(-1));

    try std.testing.expect(c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_ERROR)));
    try std.testing.expect(c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_WARN)));

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));
    try std.testing.expect(c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_DEBUG)));
    try std.testing.expect(c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_VERBOSE)));

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_NONE));
    try std.testing.expect(!c.priv_ra8_esp_hosted_log_accepts(@as(c_int, c.ESP_LOG_ERROR)));

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));
}

test "log level mapping" {
    internalSinkInit();
    defer internalSinkDeinit();
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));

    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_ERROR), "H_t", "code %d", @as(c_int, -3));
    try internalAssertLine("H_t", "ERROR", "code -3");

    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_WARN), "H_t", "retry %u", k_t_log_retry_arg);
    try internalAssertLine("H_t", "WARN", "retry 7");

    internalSinkReset();
    c.ra8_esp_hosted_log_write(
        @as(c_int, c.ESP_LOG_INFO),
        "H_t",
        "link %s",
        @as([*c]const u8, "up"),
    );
    try internalAssertInfoLine("H_t", "link up");

    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_DEBUG), "H_t", "edge %x", k_t_log_edge_arg);
    try internalAssertDebugLine("H_t", "edge ab");

    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_VERBOSE), "H_t", "frame %u", @as(u32, 1));
    try internalAssertDebugLine("H_t", "frame 1");
}

test "log write guards" {
    internalSinkInit();
    defer internalSinkDeinit();
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_ERROR));

    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_ERROR), "H_t", "kept");
    try internalAssertLine("H_t", "ERROR", "kept");

    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_WARN), "H_t", "dropped");
    try internalAssertSilent();

    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_ERROR), "H_t", null);
    try internalAssertSilent();

    // Null tag falls back to the bridge tag ("C6LINK").
    internalSinkReset();
    c.ra8_esp_hosted_log_write(@as(c_int, c.ESP_LOG_ERROR), null, "anon");
    try internalAssertLine("C6LINK", "ERROR", "anon");

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));
}

test "log vwrite direct" {
    internalSinkInit();
    defer internalSinkDeinit();
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_WARN));

    internalSinkReset();
    internalVwrite(
        @as(c_int, c.ESP_LOG_WARN),
        "H_v",
        "n=%d s=%s",
        k_t_log_vwrite_int,
        @as([*c]const u8, "ok"),
    );
    try internalAssertLine("H_v", "WARN", "n=5 s=ok");

    internalSinkReset();
    internalVwrite(@as(c_int, c.ESP_LOG_INFO), "H_v", "filtered");
    try internalAssertSilent();

    internalSinkReset();
    internalVwrite(@as(c_int, c.ESP_LOG_WARN), "H_v", null);
    try internalAssertSilent();

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));
}

test "log hexdump" {
    internalSinkInit();
    defer internalSinkDeinit();
    const bytes = [_]u8{ 0x00, 0x0F, 0xA5 };
    var wide: [k_t_log_dump_over]u8 = @splat(0);

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));

    internalSinkReset();
    c.ra8_esp_hosted_log_hexdump(@as(c_int, c.ESP_LOG_ERROR), "H_d", &bytes, bytes.len);
    try internalAssertLine("H_d", "ERROR", "00 0f a5 ");

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_NONE));
    internalSinkReset();
    c.ra8_esp_hosted_log_hexdump(@as(c_int, c.ESP_LOG_ERROR), "H_d", &bytes, bytes.len);
    try internalAssertSilent();

    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));

    internalSinkReset();
    c.ra8_esp_hosted_log_hexdump(@as(c_int, c.ESP_LOG_ERROR), "H_d", null, bytes.len);
    try internalAssertSilent();

    internalSinkReset();
    c.ra8_esp_hosted_log_hexdump(@as(c_int, c.ESP_LOG_ERROR), "H_d", &bytes, 0);
    try internalAssertSilent();

    for (0..k_t_log_dump_over) |i| {
        wide[i] = @intCast(i);
    }
    internalSinkReset();
    c.ra8_esp_hosted_log_hexdump(@as(c_int, c.ESP_LOG_ERROR), "H_d", &wide, k_t_log_dump_over);
    const framing = "[H_d] ERROR: ".len + "\r\n".len;
    const payload = k_t_log_dump_shown * k_t_log_dump_per_byte;
    try std.testing.expectEqual(@as(u32, @intCast(framing + payload)), s_sink_len);

    internalSinkReset();
    c.ra8_esp_hosted_log_hexdump(@as(c_int, c.ESP_LOG_ERROR), null, &bytes, bytes.len);
    try internalAssertLine("C6LINK", "ERROR", "00 0f a5 ");
}

test "log mem dump" {
    internalSinkInit();
    defer internalSinkDeinit();
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));

    if (comptime c.RA8_LOG_LEVEL >= c.RA8_LOG_LEVEL_INFO) {
        internalSinkReset();
        c.ra8_esp_hosted_mem_dump("probe");
        const captured = s_sink_buf[0..s_sink_len];
        try std.testing.expect(std.mem.indexOf(u8, captured, "[C6LINK] INFO: probe: pool free ") != null);
        try std.testing.expect(std.mem.indexOf(u8, captured, " fragments\r\n") != null);

        internalSinkReset();
        c.ra8_esp_hosted_mem_dump(null);
        const unnamed = s_sink_buf[0..s_sink_len];
        try std.testing.expect(std.mem.indexOf(u8, unnamed, "(unnamed): pool free ") != null);
    } else {
        internalSinkReset();
        c.ra8_esp_hosted_mem_dump("probe");
        try internalAssertSilent();
        c.ra8_esp_hosted_mem_dump(null);
        try internalAssertSilent();
    }
}

test "log alloc failed" {
    internalSinkInit();
    defer internalSinkDeinit();
    c.ra8_esp_hosted_log_level_set(null, @as(c_int, c.ESP_LOG_VERBOSE));

    internalSinkReset();
    c.ra8_esp_hosted_alloc_failed("internal_h_malloc", k_t_log_alloc_size);
    try internalAssertLine("C6LINK", "ERROR", "internal_h_malloc: pool cannot serve 1600 bytes");

    internalSinkReset();
    c.ra8_esp_hosted_alloc_failed(null, 0);
    try internalAssertLine("C6LINK", "ERROR", "(unnamed): pool cannot serve 0 bytes");
}
