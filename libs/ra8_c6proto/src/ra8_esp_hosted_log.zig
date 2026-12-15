//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP-IDF logging compatibility bridge onto `ra8_log` and `ra8_esp_hosted_fmt`.

const builtin = @import("builtin");
const c = @import("c");
const va = @import("va_compat.zig");

const is_freestanding = builtin.os.tag == .freestanding;
const line_max: usize = 160;
const dump_bytes_max: u32 = 32;
const dump_cost: usize = 3;
const digits_max: usize = c.k_ra8_esp_hosted_fmt_digits_max;
const default_tag: [*:0]const u8 = "C6LINK";

var log_level: c_int = @intCast(c.ESP_LOG_INFO);

extern fn priv_ra8_esp_hosted_fmt_vformat(
    out: ?[*]u8,
    cap: u32,
    fmt: ?[*:0]const u8,
    ap: va.CValistParam,
) callconv(.c) u32;

fn emitLine(level: c_int, tag: [*:0]const u8, line: [*:0]const u8) void {
    if (level <= @as(c_int, @intCast(c.ESP_LOG_ERROR))) {
        if (comptime c.RA8_LOG_LEVEL >= c.RA8_LOG_LEVEL_ERROR) {
            c.ra8_log_emit_error(tag, line);
        }
    } else if (level == @as(c_int, @intCast(c.ESP_LOG_WARN))) {
        if (comptime c.RA8_LOG_LEVEL >= c.RA8_LOG_LEVEL_WARN) {
            c.ra8_log_emit_warn(tag, line);
        }
    } else if (level == @as(c_int, @intCast(c.ESP_LOG_INFO))) {
        if (comptime c.RA8_LOG_LEVEL >= c.RA8_LOG_LEVEL_INFO) {
            c.ra8_log_emit_info(tag, line);
        }
    } else {
        if (comptime c.RA8_LOG_LEVEL >= c.RA8_LOG_LEVEL_DEBUG) {
            c.ra8_log_emit_debug(tag, line);
        }
    }
}

pub export fn priv_ra8_esp_hosted_log_accepts(level: c_int) callconv(.c) bool {
    return (level > @as(c_int, @intCast(c.ESP_LOG_NONE))) and (level <= log_level);
}

pub export fn priv_ra8_esp_hosted_log_vwrite(
    level: c_int,
    tag: ?[*:0]const u8,
    fmt_opt: ?[*:0]const u8,
    ap_in: va.CValistParam,
) callconv(.c) void {
    if (!priv_ra8_esp_hosted_log_accepts(level)) return;
    const fmt = fmt_opt orelse return;

    var line: [line_max]u8 = @splat(0);
    _ = priv_ra8_esp_hosted_fmt_vformat(&line, @intCast(line.len), fmt, ap_in);
    emitLine(level, tag orelse default_tag, @ptrCast(&line));
}

pub export fn ra8_esp_hosted_log_write(
    level: c_int,
    tag: ?[*:0]const u8,
    fmt: ?[*:0]const u8,
    ...,
) callconv(.c) void {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    priv_ra8_esp_hosted_log_vwrite(level, tag, fmt, va.fromLocal(&ap));
}

pub export fn ra8_esp_hosted_log_hexdump(
    level: c_int,
    tag: ?[*:0]const u8,
    buf_opt: ?*const anyopaque,
    len: u32,
) callconv(.c) void {
    if (!priv_ra8_esp_hosted_log_accepts(level) or len == 0) return;
    const buf = buf_opt orelse return;
    const bytes: [*]const u8 = @ptrCast(buf);
    const shown = @min(len, dump_bytes_max);

    var line: [line_max]u8 = @splat(0);
    var pos: usize = 0;
    for (0..shown) |i| {
        if (pos + dump_cost >= line.len) break;
        var nibbles: [digits_max + 2]u8 = @splat(0);
        const digits = c.priv_ra8_esp_hosted_fmt_utoa(
            &nibbles,
            bytes[i],
            @intCast(c.k_ra8_esp_hosted_log_dump_radix),
            false,
        );
        if (digits < @as(u8, @intCast(c.k_ra8_esp_hosted_log_dump_nibbles))) {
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
    emitLine(level, tag orelse default_tag, @ptrCast(&line));
}

pub export fn ra8_esp_hosted_log_level_set(tag: ?[*:0]const u8, level: c_int) callconv(.c) void {
    _ = tag;
    const lo: c_int = @intCast(c.ESP_LOG_NONE);
    const hi: c_int = @intCast(c.ESP_LOG_VERBOSE);
    log_level = @max(lo, @min(hi, level));
}

pub export fn priv_ra8_esp_hosted_log_level_get() callconv(.c) c_int {
    return log_level;
}

pub export fn ra8_esp_hosted_log_fatal(
    tag: ?[*:0]const u8,
    expr: ?[*:0]const u8,
    code: c_int,
) callconv(.c) noreturn {
    ra8_esp_hosted_log_write(
        @intCast(c.ESP_LOG_ERROR),
        tag orelse default_tag,
        "fatal: %s -> %d",
        expr orelse "(expr)",
        code,
    );
    while (true) {
        if (is_freestanding) {
            asm volatile ("wfi");
        }
    }
}

pub export fn ra8_esp_hosted_mem_dump(label: ?[*:0]const u8) callconv(.c) void {
    var available: u32 = 0;
    var fragments: u32 = 0;
    c.priv_ra8_esp_hosted_rtos_pool_stats(&available, &fragments);
    ra8_esp_hosted_log_write(
        @intCast(c.ESP_LOG_INFO),
        default_tag,
        "%s: pool free %u bytes in %u fragments",
        label orelse "(unnamed)",
        @as(c_uint, available),
        @as(c_uint, fragments),
    );
}

pub export fn ra8_esp_hosted_alloc_failed(func: ?[*:0]const u8, bytes: usize) callconv(.c) void {
    ra8_esp_hosted_log_write(
        @intCast(c.ESP_LOG_ERROR),
        default_tag,
        "%s: pool cannot serve %zu bytes",
        func orelse "(unnamed)",
        bytes,
    );
}
