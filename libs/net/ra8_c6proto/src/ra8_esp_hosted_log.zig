//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Runtime-filtered log bridge from esp-hosted onto `fw_core` `ra8_log`.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");
const fmt_core = @import("esp_hosted_fmt_core.zig");

const line_max: usize = 160;
const dump_bytes_max: u32 = 32;
const dump_cost: usize = 3;
const digits_max: usize = abi.k_ra8_esp_hosted_fmt_digits_max;
const default_tag: [:0]const u8 = "C6LINK";

var log_level: i32 = abi.ESP_LOG_INFO;

fn emitLine(level: i32, tag: [*:0]const u8, line: [*:0]const u8) void {
    if (level <= abi.ESP_LOG_ERROR) {
        if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_ERROR) {
            abi.ra8_log_emit_error(tag, line);
        }
    } else if (level == abi.ESP_LOG_WARN) {
        if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_WARN) {
            abi.ra8_log_emit_warn(tag, line);
        }
    } else if (level == abi.ESP_LOG_INFO) {
        if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_INFO) {
            abi.ra8_log_emit_info(tag, line);
        }
    } else {
        if (comptime abi.RA8_LOG_LEVEL >= abi.RA8_LOG_LEVEL_DEBUG) {
            abi.ra8_log_emit_debug(tag, line);
        }
    }
}

pub fn logAccepts(level: i32) callconv(.c) bool {
    return (level > abi.ESP_LOG_NONE) and (level <= log_level);
}

pub fn logVwrite(
    level: i32,
    tag: ?[*:0]const u8,
    fmt_opt: ?[*:0]const u8,
    ap_in: abi.va.CValistParam,
) callconv(.c) void {
    if (!logAccepts(level)) return;
    const fmt = fmt_opt orelse return;

    var line: [line_max]u8 = @splat(0);
    _ = fmt_core.vformat(&line, std.mem.sliceTo(fmt, 0), ap_in);
    emitLine(level, tag orelse default_tag.ptr, @ptrCast(&line));
}

pub fn ra8_esp_hosted_log_write(
    level: i32,
    tag: ?[*:0]const u8,
    fmt: ?[*:0]const u8,
    ...,
) callconv(.c) void {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    logVwrite(level, tag, fmt, abi.va.fromLocal(&ap));
}

pub fn ra8_esp_hosted_log_hexdump(
    level: i32,
    tag: ?[*:0]const u8,
    buf_opt: ?*const anyopaque,
    len: u32,
) callconv(.c) void {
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
            abi.k_ra8_esp_hosted_log_dump_radix,
            false,
        );
        if (digits < abi.k_ra8_esp_hosted_log_dump_nibbles) {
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
    emitLine(level, tag orelse default_tag.ptr, @ptrCast(&line));
}

pub fn ra8_esp_hosted_log_level_set(tag: ?[*:0]const u8, level: i32) callconv(.c) void {
    _ = tag;
    log_level = @max(abi.ESP_LOG_NONE, @min(abi.ESP_LOG_VERBOSE, level));
}

pub fn logLevelGet() callconv(.c) i32 {
    return log_level;
}

pub fn ra8_esp_hosted_mem_dump(label: ?[*:0]const u8) callconv(.c) void {
    var available: u32 = 0;
    var fragments: u32 = 0;
    abi.rtosPoolStats(&available, &fragments);
    ra8_esp_hosted_log_write(
        abi.ESP_LOG_INFO,
        default_tag.ptr,
        "%s: pool free %u bytes in %u fragments",
        label orelse "(unnamed)",
        @as(u32, available),
        @as(u32, fragments),
    );
}

pub fn ra8_esp_hosted_alloc_failed(func: ?[*:0]const u8, bytes: usize) callconv(.c) void {
    ra8_esp_hosted_log_write(
        abi.ESP_LOG_ERROR,
        default_tag.ptr,
        "%s: pool cannot serve %zu bytes",
        func orelse "(unnamed)",
        bytes,
    );
}

// Compatibility aliases for untouched `tests/support/zig/misc_esp_api.zig`:
pub const priv_ra8_esp_hosted_log_accepts = logAccepts;
pub const priv_ra8_esp_hosted_log_level_get = logLevelGet;
pub const priv_ra8_esp_hosted_log_vwrite = logVwrite;
