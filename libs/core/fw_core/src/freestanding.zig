//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal compiler-required freestanding runtime ABI exports for target
//! firmware images (no libc): `memset`, `memcpy`, `memmove`, `memcmp`, and
//! ARM EABI `__aeabi_memcpy*`/`__aeabi_memmove*`/`__aeabi_memset*`/`__aeabi_memclr*`
//! plus EHABI non-unwinding personality stubs.

const builtin = @import("builtin");
const mem = @import("freestanding_mem");

// -- compiler-required memory builtins -------------------------------------

pub fn memset(dst: ?*anyopaque, value: c_int, n: usize) callconv(.c) ?*anyopaque {
    const bytes: [*]u8 = @ptrCast(dst orelse return dst);
    mem.set(bytes[0..n], @truncate(@as(c_uint, @bitCast(value))));
    return dst;
}

pub fn memcpy(noalias dst: ?*anyopaque, noalias src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque {
    if (n != 0) {
        const out: [*]u8 = @ptrCast(dst orelse return dst);
        const in: [*]const u8 = @ptrCast(src orelse return dst);
        mem.copy(out[0..n], in[0..n]);
    }
    return dst;
}

pub fn memmove(dst: ?*anyopaque, src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque {
    if (n != 0) {
        const out: [*]u8 = @ptrCast(dst orelse return dst);
        const in: [*]const u8 = @ptrCast(src orelse return dst);
        mem.move(out[0..n], in[0..n]);
    }
    return dst;
}

pub fn memcmp(a: ?*const anyopaque, b: ?*const anyopaque, n: usize) callconv(.c) c_int {
    if (n == 0) return 0;
    const left: [*]const u8 = @ptrCast(a orelse return if (b == null) 0 else -1);
    const right: [*]const u8 = @ptrCast(b orelse return 1);
    return mem.compare(left[0..n], right[0..n]);
}

// -- ARM EABI memory and unwind helpers (strictly preserved) ---------------

fn aeabiMemcpy(noalias dst: ?*anyopaque, noalias src: ?*const anyopaque, n: usize) callconv(.c) void {
    _ = memcpy(dst, src, n);
}

fn aeabiMemmove(dst: ?*anyopaque, src: ?*const anyopaque, n: usize) callconv(.c) void {
    _ = memmove(dst, src, n);
}

/// The EABI order is (dest, n, c), not memset's (dest, c, n).
fn aeabiMemset(dst: ?*anyopaque, n: usize, value: c_int) callconv(.c) void {
    _ = memset(dst, value, n);
}

fn aeabiMemclr(dst: ?*anyopaque, n: usize) callconv(.c) void {
    _ = memset(dst, 0, n);
}

/// ARM EHABI _URC_FAILURE: unwinding cannot proceed.
const urc_failure: c_int = 9;

/// Stub EHABI personality routines for `.ARM.exidx` entries on freestanding
/// Cortex-M images that never unwind.
fn aeabiUnwindPersonality() callconv(.c) c_int {
    return urc_failure;
}

const aeabi_surface = .{
    .{ "__aeabi_memcpy", &aeabiMemcpy },
    .{ "__aeabi_memcpy4", &aeabiMemcpy },
    .{ "__aeabi_memcpy8", &aeabiMemcpy },
    .{ "__aeabi_memmove", &aeabiMemmove },
    .{ "__aeabi_memmove4", &aeabiMemmove },
    .{ "__aeabi_memmove8", &aeabiMemmove },
    .{ "__aeabi_memset", &aeabiMemset },
    .{ "__aeabi_memset4", &aeabiMemset },
    .{ "__aeabi_memset8", &aeabiMemset },
    .{ "__aeabi_memclr", &aeabiMemclr },
    .{ "__aeabi_memclr4", &aeabiMemclr },
    .{ "__aeabi_memclr8", &aeabiMemclr },
    .{ "__aeabi_unwind_cpp_pr0", &aeabiUnwindPersonality },
    .{ "__aeabi_unwind_cpp_pr1", &aeabiUnwindPersonality },
    .{ "__aeabi_unwind_cpp_pr2", &aeabiUnwindPersonality },
};

// -- exported surfaces -----------------------------------------------------

/// Compiler-required memory builtins exported on freestanding builds.
const compiler_required_surface = .{
    .{ "memset", &memset },
    .{ "memcpy", &memcpy },
    .{ "memmove", &memmove },
    .{ "memcmp", &memcmp },
};

comptime {
    if (builtin.target.os.tag == .freestanding) {
        for (compiler_required_surface) |entry| {
            @export(entry[1], .{ .name = entry[0], .linkage = .strong });
        }
        if (builtin.target.cpu.arch.isArm() or builtin.target.cpu.arch.isThumb()) {
            for (aeabi_surface) |entry| {
                @export(entry[1], .{ .name = entry[0], .linkage = .strong });
            }
        }
    }
}

test "set fills the whole span and nothing past it" {
    var buffer = [_]u8{ 1, 2, 3, 4, 5, 6 };
    mem.set(buffer[1..4], 0xAB);
    try testing.expectEqualSlices(u8, &[_]u8{ 1, 0xAB, 0xAB, 0xAB, 5, 6 }, &buffer);
}

test "set of an empty span touches nothing" {
    var buffer = [_]u8{ 7, 7 };
    mem.set(buffer[0..0], 0);
    try testing.expectEqualSlices(u8, &[_]u8{ 7, 7 }, &buffer);
}

test "copy moves every byte" {
    var dst: [5]u8 = @splat(0);
    mem.copy(&dst, "hello");
    try testing.expectEqualSlices(u8, "hello", &dst);
}

test "move handles a forward overlap" {
    var buffer = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    mem.move(buffer[0..5], buffer[3..8]);
    try testing.expectEqualSlices(u8, &[_]u8{ 4, 5, 6, 7, 8, 6, 7, 8 }, &buffer);
}

test "move handles a backward overlap" {
    var buffer = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    mem.move(buffer[3..8], buffer[0..5]);
    try testing.expectEqualSlices(u8, &[_]u8{ 1, 2, 3, 1, 2, 3, 4, 5 }, &buffer);
}

test "move onto itself is a no-op" {
    var buffer = [_]u8{ 9, 8, 7 };
    mem.move(&buffer, &buffer);
    try testing.expectEqualSlices(u8, &[_]u8{ 9, 8, 7 }, &buffer);
}

test "compare returns the sign only, never the byte difference" {
    try testing.expectEqual(@as(i32, 0), mem.compare("abc", "abc"));
    try testing.expectEqual(@as(i32, -1), mem.compare("abc", "abd"));
    try testing.expectEqual(@as(i32, 1), mem.compare("abd", "abc"));
    try testing.expectEqual(@as(i32, 1), mem.compare("z", "a"));
    try testing.expectEqual(@as(i32, 0), mem.compare("", ""));
}

const std = @import("std");
const testing = std.testing;
