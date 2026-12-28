// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_check_return_guards`.

const std = @import("std");
const c = @import("misc_part1_api");

const guard_capture_cap: usize = 192;
const guard_tail_unreached: u32 = 0;
const guard_tail_reached: u32 = 0xA5A5A5A5;

comptime {
    if (c.k_ra8_err_timeout != 0x108) {
        @compileError("timeout code pins the log fixtures");
    }
    if (c.k_ra8_ok != 0) {
        @compileError("success must be the zero value");
    }
}

var err_evals: u32 = 0;
var void_tail: u32 = guard_tail_unreached;
var factory_obj: u8 = 0;
var log: [guard_capture_cap]u8 = @splat(0);
var log_len: u32 = 0;
var log_lines: u32 = 0;
var log_overflow: bool = false;

fn errorSource(err: c.Ra8Err) c.Ra8Err {
    err_evals += 1;
    return err;
}

fn logByteSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    if (byte == '\n') {
        log_lines += 1;
    }
    if (log_len >= (guard_capture_cap - 1)) {
        log_overflow = true;
        return;
    }
    log[log_len] = byte;
    log_len += 1;
    log[log_len] = 0;
}

fn reset() void {
    log[0] = 0;
    log_len = 0;
    log_lines = 0;
    log_overflow = false;
    err_evals = 0;
    void_tail = guard_tail_unreached;
}

fn voidHelper(err: c.Ra8Err) void {
    const err_rc = errorSource(err);
    if (c.ra8_err_is_error(err_rc)) {
        c.ra8_log_emit_error("VOIDG", "bind failed");
        c.ra8_log_emit_error_val("VOIDG", "Error", @as(u32, err_rc));
        return;
    }
    void_tail = guard_tail_reached;
}

fn factory(err: c.Ra8Err) ?*anyopaque {
    const err_rc = errorSource(err);
    if (c.ra8_err_is_error(err_rc)) {
        c.ra8_log_emit_error("NULLG", "no slot free");
        c.ra8_log_emit_error_val("NULLG", "Error", @as(u32, err_rc));
        return null;
    }
    return &factory_obj;
}

fn validateAlias(ptr: ?*const anyopaque) c.Ra8Err {
    if (ptr == null) {
        c.ra8_log_emit_error("ALIASG", "handle must not be nullptr");
        return c.k_ra8_err_null_ptr;
    }
    return c.k_ra8_ok;
}

fn validateReference(ptr: ?*const anyopaque) c.Ra8Err {
    if (ptr == null) {
        c.ra8_log_emit_error("ALIASG", "handle must not be nullptr");
        return c.k_ra8_err_null_ptr;
    }
    return c.k_ra8_ok;
}

test "void guard returns early and logs message plus value" {
    c.ra8_log_set_byte_sink(logByteSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    reset();
    voidHelper(c.k_ra8_ok);
    try std.testing.expectEqual(guard_tail_reached, void_tail);
    try std.testing.expectEqual(@as(u32, 1), err_evals);
    try std.testing.expectEqual(@as(u32, 0), log_len);
    try std.testing.expectEqual(@as(u32, 0), log_lines);

    reset();
    voidHelper(c.k_ra8_err_timeout);
    try std.testing.expectEqual(guard_tail_unreached, void_tail);
    try std.testing.expectEqual(@as(u32, 1), err_evals);
    try std.testing.expect(!log_overflow);
    try std.testing.expectEqual(@as(u32, 2), log_lines);
    try std.testing.expectEqualStrings(
        "[VOIDG] ERROR: bind failed\r\n[VOIDG] ERROR: Error=264\r\n",
        log[0..log_len],
    );
}

test "pointer guard yields nullptr only on the error arm" {
    c.ra8_log_set_byte_sink(logByteSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    reset();
    try std.testing.expectEqual(@as(?*anyopaque, &factory_obj), factory(c.k_ra8_ok));
    try std.testing.expectEqual(@as(u32, 1), err_evals);
    try std.testing.expectEqual(@as(u32, 0), log_len);
    try std.testing.expectEqual(@as(u32, 0), log_lines);

    reset();
    try std.testing.expectEqual(@as(?*anyopaque, null), factory(c.k_ra8_err_timeout));
    try std.testing.expectEqual(@as(u32, 1), err_evals);
    try std.testing.expect(!log_overflow);
    try std.testing.expectEqual(@as(u32, 2), log_lines);
    try std.testing.expectEqualStrings(
        "[NULLG] ERROR: no slot free\r\n[NULLG] ERROR: Error=264\r\n",
        log[0..log_len],
    );
}

test "validate-ptr alias matches the null-ptr guard byte for byte" {
    var alias_line: [guard_capture_cap]u8 = @splat(0);
    var alias_len: usize = 0;
    var object: u8 = 0;
    c.ra8_log_set_byte_sink(logByteSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    reset();
    try std.testing.expectEqual(c.k_ra8_ok, validateAlias(&object));
    try std.testing.expectEqual(@as(u32, 0), log_len);
    try std.testing.expectEqual(@as(u32, 0), log_lines);

    reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, validateAlias(null));
    try std.testing.expectEqual(@as(u32, 1), log_lines);
    try std.testing.expect(!log_overflow);
    alias_len = log_len;
    @memcpy(alias_line[0..alias_len], log[0..alias_len]);

    reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, validateReference(null));
    try std.testing.expectEqual(@as(u32, 1), log_lines);
    try std.testing.expectEqualStrings(alias_line[0..alias_len], log[0..log_len]);
    try std.testing.expectEqualStrings(
        "[ALIASG] ERROR: handle must not be nullptr\r\n",
        log[0..log_len],
    );
}

test "static assert wrapper holds at block scope" {
    comptime {
        if (@sizeOf(c.Ra8Err) < 2) {
            @compileError("ra8_err_t holds the 0x5xx codes");
        }
        if (c.k_ra8_err_null_ptr == c.k_ra8_ok) {
            @compileError("null-ptr code is an error");
        }
    }

    try std.testing.expect(@sizeOf(c.Ra8Err) >= 2);
    try std.testing.expect(c.ra8_err_is_error(c.k_ra8_err_null_ptr));
    try std.testing.expect(!c.ra8_err_is_error(c.k_ra8_ok));
}
