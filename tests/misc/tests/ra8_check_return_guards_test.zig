// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_check_return_guards.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_guard_capture_cap: usize = 192;
const k_guard_tail_unreached: u32 = 0;
const k_guard_tail_reached: u32 = 0xA5A5A5A5;

comptime {
    if (c.k_ra8_err_timeout != 0x108) {
        @compileError("timeout code pins the log fixtures");
    }
    if (c.k_ra8_ok != 0) {
        @compileError("success must be the zero value");
    }
}

var s_err_evals: u32 = 0;
var s_void_tail: u32 = k_guard_tail_unreached;
var s_factory_obj: u8 = 0;
var s_log: [k_guard_capture_cap]u8 = @splat(0);
var s_log_len: u32 = 0;
var s_log_lines: u32 = 0;
var s_log_overflow: u8 = 0;

fn internalErrorSource(err: c.ra8_err_t) c.ra8_err_t {
    s_err_evals += 1;
    return err;
}

fn internalLogByteSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    if (byte == '\n') {
        s_log_lines += 1;
    }
    if (s_log_len >= (k_guard_capture_cap - 1)) {
        s_log_overflow = 1;
        return;
    }
    s_log[s_log_len] = byte;
    s_log_len += 1;
    s_log[s_log_len] = 0;
}

fn internalReset() void {
    s_log[0] = 0;
    s_log_len = 0;
    s_log_lines = 0;
    s_log_overflow = 0;
    s_err_evals = 0;
    s_void_tail = k_guard_tail_unreached;
}

fn internalVoidHelper(err: c.ra8_err_t) void {
    const err_rc = internalErrorSource(err);
    if (c.ra8_err_is_error(err_rc)) {
        c.ra8_log_emit_error("VOIDG", "bind failed");
        c.ra8_log_emit_error_val("VOIDG", "Error", @as(u32, err_rc));
        return;
    }
    s_void_tail = k_guard_tail_reached;
}

fn internalFactory(err: c.ra8_err_t) ?*anyopaque {
    const err_rc = internalErrorSource(err);
    if (c.ra8_err_is_error(err_rc)) {
        c.ra8_log_emit_error("NULLG", "no slot free");
        c.ra8_log_emit_error_val("NULLG", "Error", @as(u32, err_rc));
        return null;
    }
    return &s_factory_obj;
}

fn internalValidateAlias(ptr: ?*const anyopaque) c.ra8_err_t {
    if (ptr == null) {
        c.ra8_log_emit_error("ALIASG", "handle must not be nullptr");
        return c.k_ra8_err_null_ptr;
    }
    return c.k_ra8_ok;
}

fn internalValidateReference(ptr: ?*const anyopaque) c.ra8_err_t {
    if (ptr == null) {
        c.ra8_log_emit_error("ALIASG", "handle must not be nullptr");
        return c.k_ra8_err_null_ptr;
    }
    return c.k_ra8_ok;
}

test "void guard returns early and logs message plus value" {
    c.ra8_log_set_byte_sink(internalLogByteSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    internalReset();
    internalVoidHelper(c.k_ra8_ok);
    try std.testing.expectEqual(k_guard_tail_reached, s_void_tail);
    try std.testing.expectEqual(@as(u32, 1), s_err_evals);
    try std.testing.expectEqual(@as(u32, 0), s_log_len);
    try std.testing.expectEqual(@as(u32, 0), s_log_lines);

    internalReset();
    internalVoidHelper(c.k_ra8_err_timeout);
    try std.testing.expectEqual(k_guard_tail_unreached, s_void_tail);
    try std.testing.expectEqual(@as(u32, 1), s_err_evals);
    try std.testing.expectEqual(@as(u8, 0), s_log_overflow);
    try std.testing.expectEqual(@as(u32, 2), s_log_lines);
    try std.testing.expectEqualStrings(
        "[VOIDG] ERROR: bind failed\r\n[VOIDG] ERROR: Error=264\r\n",
        s_log[0..s_log_len],
    );
}

test "pointer guard yields nullptr only on the error arm" {
    c.ra8_log_set_byte_sink(internalLogByteSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    internalReset();
    try std.testing.expectEqual(@as(?*anyopaque, &s_factory_obj), internalFactory(c.k_ra8_ok));
    try std.testing.expectEqual(@as(u32, 1), s_err_evals);
    try std.testing.expectEqual(@as(u32, 0), s_log_len);
    try std.testing.expectEqual(@as(u32, 0), s_log_lines);

    internalReset();
    try std.testing.expectEqual(@as(?*anyopaque, null), internalFactory(c.k_ra8_err_timeout));
    try std.testing.expectEqual(@as(u32, 1), s_err_evals);
    try std.testing.expectEqual(@as(u8, 0), s_log_overflow);
    try std.testing.expectEqual(@as(u32, 2), s_log_lines);
    try std.testing.expectEqualStrings(
        "[NULLG] ERROR: no slot free\r\n[NULLG] ERROR: Error=264\r\n",
        s_log[0..s_log_len],
    );
}

test "validate-ptr alias matches the null-ptr guard byte for byte" {
    var alias_line: [k_guard_capture_cap]u8 = @splat(0);
    var alias_len: usize = 0;
    var object: u8 = 0;
    c.ra8_log_set_byte_sink(internalLogByteSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    internalReset();
    try std.testing.expectEqual(c.k_ra8_ok, internalValidateAlias(&object));
    try std.testing.expectEqual(@as(u32, 0), s_log_len);
    try std.testing.expectEqual(@as(u32, 0), s_log_lines);

    internalReset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, internalValidateAlias(null));
    try std.testing.expectEqual(@as(u32, 1), s_log_lines);
    try std.testing.expectEqual(@as(u8, 0), s_log_overflow);
    alias_len = s_log_len;
    @memcpy(alias_line[0..alias_len], s_log[0..alias_len]);

    internalReset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, internalValidateReference(null));
    try std.testing.expectEqual(@as(u32, 1), s_log_lines);
    try std.testing.expectEqualStrings(alias_line[0..alias_len], s_log[0..s_log_len]);
    try std.testing.expectEqualStrings(
        "[ALIASG] ERROR: handle must not be nullptr\r\n",
        s_log[0..s_log_len],
    );
}

test "static assert wrapper holds at block scope" {
    comptime {
        if (@sizeOf(c.ra8_err_t) < 2) {
            @compileError("ra8_err_t holds the 0x5xx codes");
        }
        if (c.k_ra8_err_null_ptr == c.k_ra8_ok) {
            @compileError("null-ptr code is an error");
        }
    }

    try std.testing.expect(@sizeOf(c.ra8_err_t) >= 2);
    try std.testing.expect(c.ra8_err_is_error(c.k_ra8_err_null_ptr));
    try std.testing.expect(!c.ra8_err_is_error(c.k_ra8_ok));
}
