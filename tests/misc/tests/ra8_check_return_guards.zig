// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_check_return_guards`.

const std = @import("std");
const fw_core = @import("fw_core");
const err_mod = fw_core.err;

const guard_capture_cap: usize = 192;
const guard_tail_unreached: u32 = 0;
const guard_tail_reached: u32 = 0xA5A5A5A5;

comptime {
    if (err_mod.timeout != 0x108) {
        @compileError("timeout code pins the log fixtures");
    }
    if (err_mod.ok != 0) {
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

fn errorSource(err: err_mod.Err) err_mod.Err {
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

fn voidHelper(err: err_mod.Err) void {
    const err_rc = errorSource(err);
    if ((err_rc != err_mod.ok)) {
        fw_core.log.emitError("VOIDG", "bind failed");
        fw_core.log.emitErrorVal("VOIDG", "Error", @as(u32, err_rc));
        return;
    }
    void_tail = guard_tail_reached;
}

fn factory(err: err_mod.Err) ?*anyopaque {
    const err_rc = errorSource(err);
    if ((err_rc != err_mod.ok)) {
        fw_core.log.emitError("NULLG", "no slot free");
        fw_core.log.emitErrorVal("NULLG", "Error", @as(u32, err_rc));
        return null;
    }
    return &factory_obj;
}

fn validateAlias(ptr: ?*const anyopaque) err_mod.Err {
    if (ptr == null) {
        fw_core.log.emitError("ALIASG", "handle must not be nullptr");
        return err_mod.null_ptr;
    }
    return err_mod.ok;
}

fn validateReference(ptr: ?*const anyopaque) err_mod.Err {
    if (ptr == null) {
        fw_core.log.emitError("ALIASG", "handle must not be nullptr");
        return err_mod.null_ptr;
    }
    return err_mod.ok;
}

test "void guard returns early and logs message plus value" {
    fw_core.log.setByteSink(logByteSink, null);
    defer fw_core.log.setByteSink(null, null);

    reset();
    voidHelper(err_mod.ok);
    try std.testing.expectEqual(guard_tail_reached, void_tail);
    try std.testing.expectEqual(@as(u32, 1), err_evals);
    try std.testing.expectEqual(@as(u32, 0), log_len);
    try std.testing.expectEqual(@as(u32, 0), log_lines);

    reset();
    voidHelper(err_mod.timeout);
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
    fw_core.log.setByteSink(logByteSink, null);
    defer fw_core.log.setByteSink(null, null);

    reset();
    try std.testing.expectEqual(@as(?*anyopaque, &factory_obj), factory(err_mod.ok));
    try std.testing.expectEqual(@as(u32, 1), err_evals);
    try std.testing.expectEqual(@as(u32, 0), log_len);
    try std.testing.expectEqual(@as(u32, 0), log_lines);

    reset();
    try std.testing.expectEqual(@as(?*anyopaque, null), factory(err_mod.timeout));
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
    fw_core.log.setByteSink(logByteSink, null);
    defer fw_core.log.setByteSink(null, null);

    reset();
    try std.testing.expectEqual(err_mod.ok, validateAlias(&object));
    try std.testing.expectEqual(@as(u32, 0), log_len);
    try std.testing.expectEqual(@as(u32, 0), log_lines);

    reset();
    try std.testing.expectEqual(err_mod.null_ptr, validateAlias(null));
    try std.testing.expectEqual(@as(u32, 1), log_lines);
    try std.testing.expect(!log_overflow);
    alias_len = log_len;
    @memcpy(alias_line[0..alias_len], log[0..alias_len]);

    reset();
    try std.testing.expectEqual(err_mod.null_ptr, validateReference(null));
    try std.testing.expectEqual(@as(u32, 1), log_lines);
    try std.testing.expectEqualStrings(alias_line[0..alias_len], log[0..log_len]);
    try std.testing.expectEqualStrings(
        "[ALIASG] ERROR: handle must not be nullptr\r\n",
        log[0..log_len],
    );
}

test "static assert wrapper holds at block scope" {
    comptime {
        if (@sizeOf(err_mod.Err) < 2) {
            @compileError("ra8_err_t holds the 0x5xx codes");
        }
        if (err_mod.null_ptr == err_mod.ok) {
            @compileError("null-ptr code is an error");
        }
    }

    try std.testing.expect(@sizeOf(err_mod.Err) >= 2);
    try std.testing.expect((err_mod.null_ptr != err_mod.ok));
    try std.testing.expect(!(err_mod.ok != err_mod.ok));
}
