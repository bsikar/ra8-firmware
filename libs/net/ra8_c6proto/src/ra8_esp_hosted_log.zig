//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Runtime-filtered pure-Zig log bridge from esp-hosted onto `fw_core` `ra8_log`.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");
const fmt_core = @import("esp_hosted_fmt_core.zig");

const line_max: usize = 160;
const dump_bytes_max: u32 = 32;
const dump_cost: usize = 3;
const digits_max: usize = abi.ra8_esp_hosted_fmt_digits_max;
const default_tag: [:0]const u8 = "C6LINK";

var log_level: abi.EspLogLevel = .info;

fn emitLine(level: abi.EspLogLevel, tag: [*:0]const u8, line: [*:0]const u8) void {
    switch (level) {
        .none, .err => {
            if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_ERROR) {
                abi.ra8_log_emit_error(tag, line);
            }
        },
        .warn => {
            if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_WARN) {
                abi.ra8_log_emit_warn(tag, line);
            }
        },
        .info => {
            if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_INFO) {
                abi.ra8_log_emit_info(tag, line);
            }
        },
        .debug, .verbose => {
            if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_DEBUG) {
                abi.ra8_log_emit_debug(tag, line);
            }
        },
    }
}

pub fn logAccepts(level: i32) bool {
    return (level > abi.ESP_LOG_NONE) and (level <= @backingInt(log_level));
}

pub fn logWritePlain(
    level: i32,
    tag: ?[*:0]const u8,
    msg_opt: ?[*:0]const u8,
) void {
    if (!logAccepts(level)) return;
    const msg = msg_opt orelse return;
    const src = std.mem.sliceTo(msg, 0);

    var line: [line_max]u8 = @splat(0);
    const n = @min(src.len, line.len - 1);
    @memcpy(line[0..n], src[0..n]);
    line[n] = 0;
    emitLine(abi.EspLogLevel.fromRaw(level), tag orelse default_tag.ptr, @ptrCast(&line));
}

pub fn ra8_esp_hosted_log_write(
    level: i32,
    tag: ?[*:0]const u8,
    comptime fmt_opt: ?[]const u8,
    args: anytype,
) void {
    if (!logAccepts(level)) return;
    const fmt = fmt_opt orelse return;

    var line: [line_max]u8 = @splat(0);
    _ = fmt_core.format(&line, fmt, args);
    emitLine(abi.EspLogLevel.fromRaw(level), tag orelse default_tag.ptr, @ptrCast(&line));
}

pub fn ra8_esp_hosted_log_hexdump(
    level: i32,
    tag: ?[*:0]const u8,
    buf_opt: ?*const anyopaque,
    len: u32,
) void {
    if (!logAccepts(level) or len == 0) return;
    const buf = buf_opt orelse return;
    const bytes: [*]const u8 = @ptrCast(buf);
    const shown = @min(len, dump_bytes_max);

    var line: [line_max]u8 = @splat(0);
    var pos: usize = 0;
    for (0..shown) |i| {
        if (dump_cost >= line.len - pos) break;
        var nibbles: [digits_max + 2]u8 = @splat(0);
        const digits = fmt_core.utoa(
            &nibbles,
            bytes[i],
            abi.ra8_esp_hosted_log_dump_radix,
            false,
        );
        if (digits < abi.ra8_esp_hosted_log_dump_nibbles) {
            line[pos] = '0';
            pos += 1;
        }
        for (0..digits) |d| {
            line[pos] = nibbles[d];
            pos += 1;
        }
        line[pos] = ' ';
        pos += 1;
    }
    line[pos] = 0;
    emitLine(abi.EspLogLevel.fromRaw(level), tag orelse default_tag.ptr, @ptrCast(&line));
}

pub fn ra8_esp_hosted_log_level_set(tag: ?[*:0]const u8, level: i32) void {
    _ = tag;
    log_level = abi.EspLogLevel.fromRaw(level);
}

pub fn logLevelGet() i32 {
    return @backingInt(log_level);
}

pub fn ra8_esp_hosted_mem_dump(label: ?[*:0]const u8) void {
    var available: u32 = 0;
    var fragments: u32 = 0;
    abi.rtosPoolStats(&available, &fragments);
    ra8_esp_hosted_log_write(
        abi.ESP_LOG_INFO,
        default_tag.ptr,
        "{s}: pool free {d} bytes in {d} fragments",
        .{ std.mem.sliceTo(label orelse "(unnamed)", 0), available, fragments },
    );
}

pub fn ra8_esp_hosted_alloc_failed(func: ?[*:0]const u8, bytes: usize) void {
    ra8_esp_hosted_log_write(
        abi.ESP_LOG_ERROR,
        default_tag.ptr,
        "{s}: pool cannot serve {d} bytes",
        .{ std.mem.sliceTo(func orelse "(unnamed)", 0), bytes },
    );
}
