//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding runtime ABI exports for target firmware images (no libc).
//!
//! Compiler-required builtins (`memset`, `memcpy`, `memmove`, `memcmp`,
//! `strlen`, and on ARM targets `__errno` plus all `__aeabi_*` helpers) are
//! ALWAYS exported (LLVM lowers `std.mem.span` and byte scans to `strlen`).
//!
//! Extra C stdlib exports (`memchr`, `strnlen`, `strcmp`, `strncmp`,
//! `strchr`, `strrchr`, `strstr`, `strcpy`, `strncpy`, `abs`, `srand`, `rand`)
//! have zero firmware callers and are pruned from freestanding target builds;
//! they are emitted ONLY when `-Dabi-prefix` is non-empty (e.g. `ra8_`) for
//! the legacy host suites `tests/core/tests/ra8_freestanding.zig` and
//! `tests/core/tests/ra8_rand_stub.zig` until final integration.

const builtin = @import("builtin");
const options = @import("build_options");
const math = @import("freestanding_math");
const mem = @import("freestanding_mem");
const rng = @import("freestanding_rand");
const str = @import("freestanding_str");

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

// -- COMPAT(@fw-final-integrator): host-prefixed test-only C stdlib exports -

pub fn memchr(s: ?*const anyopaque, c: c_int, n: usize) callconv(.c) ?*anyopaque {
    const bytes: [*]const u8 = @ptrCast(s orelse return null);
    const target: u8 = @truncate(@as(c_uint, @bitCast(c)));
    const found = mem.indexOf(bytes[0..n], target) orelse return null;
    return @ptrCast(@constCast(bytes + found));
}

pub fn strlen(s: [*:0]const u8) callconv(.c) usize {
    return str.length(s);
}

pub fn strnlen(s: [*]const u8, maxlen: usize) callconv(.c) usize {
    return str.lengthBounded(s, maxlen);
}

pub fn strcmp(a: [*:0]const u8, b: [*:0]const u8) callconv(.c) c_int {
    return str.compare(a, b);
}

pub fn strncmp(a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int {
    if (n == 0) return 0;
    return str.compareBounded(a, b, n);
}

pub fn strchr(s: [*:0]const u8, c: c_int) callconv(.c) ?[*]u8 {
    const target: u8 = @truncate(@as(c_uint, @bitCast(c)));
    const found = str.indexOfChar(s, target) orelse return null;
    return @constCast(s + found);
}

pub fn strrchr(s: [*:0]const u8, c: c_int) callconv(.c) ?[*]u8 {
    const target: u8 = @truncate(@as(c_uint, @bitCast(c)));
    const found = str.lastIndexOfChar(s, target) orelse return null;
    return @constCast(s + found);
}

pub fn strstr(haystack: [*:0]const u8, needle: [*:0]const u8) callconv(.c) ?[*]u8 {
    const found = str.indexOfString(haystack, needle) orelse return null;
    return @constCast(haystack + found);
}

pub fn strcpy(noalias dst: [*]u8, noalias src: [*:0]const u8) callconv(.c) [*]u8 {
    str.copy(dst, src);
    return dst;
}

pub fn strncpy(noalias dst: [*]u8, noalias src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    str.copyBounded(dst, src, n);
    return dst;
}

pub fn abs(j: c_int) callconv(.c) c_int {
    return math.absolute(j);
}

pub fn srand(value: c_uint) callconv(.c) void {
    rng.seed(@intCast(value));
}

pub fn rand() callconv(.c) c_int {
    return @intCast(rng.next());
}

fn errnoLocation() callconv(.c) *i32 {
    return &math.errno_slot;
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

/// Compiler-required memory builtins exported on every build.
const compiler_required_surface = .{
    .{ "memset", &memset },
    .{ "memcpy", &memcpy },
    .{ "memmove", &memmove },
    .{ "memcmp", &memcmp },
    .{ "strlen", &strlen },
};

/// COMPAT(@fw-final-integrator): extra C stdlib exports pruned on freestanding
/// images and emitted only for prefixed host test builds (`-Dabi-prefix=ra8_`)
/// consumed by `tests/core/tests/ra8_freestanding.zig` and `ra8_rand_stub.zig`.
const host_test_compat_surface = .{
    .{ "memchr", &memchr },
    .{ "strnlen", &strnlen },
    .{ "strcmp", &strcmp },
    .{ "strncmp", &strncmp },
    .{ "strchr", &strchr },
    .{ "strrchr", &strrchr },
    .{ "strstr", &strstr },
    .{ "strcpy", &strcpy },
    .{ "strncpy", &strncpy },
    .{ "abs", &abs },
    .{ "srand", &srand },
    .{ "rand", &rand },
};

comptime {
    // Emit compiler-rt memory/EABI builtins strictly on freestanding targets.
    if (builtin.target.os.tag == .freestanding) {
        for (compiler_required_surface) |entry| {
            @export(entry[1], .{ .name = options.abi_prefix ++ entry[0], .linkage = .strong });
        }
        if (builtin.target.cpu.arch.isArm() or builtin.target.cpu.arch.isThumb()) {
            @export(&errnoLocation, .{ .name = options.abi_prefix ++ "__errno", .linkage = .strong });
            for (aeabi_surface) |entry| {
                @export(entry[1], .{ .name = options.abi_prefix ++ entry[0], .linkage = .strong });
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
    // 'z' - 'a' is 25, and memcmp must still answer 1.
    try testing.expectEqual(@as(i32, 1), mem.compare("z", "a"));
    try testing.expectEqual(@as(i32, 0), mem.compare("", ""));
}

test "indexOf finds the first match, including a zero byte" {
    try testing.expectEqual(@as(?usize, 2), mem.indexOf("abcabc", 'c'));
    try testing.expectEqual(@as(?usize, null), mem.indexOf("abc", 'z'));
    try testing.expectEqual(@as(?usize, 1), mem.indexOf(&[_]u8{ 'a', 0, 'b' }, 0));
    try testing.expectEqual(@as(?usize, null), mem.indexOf("", 'a'));
}

test "length stops at the terminator" {
    try testing.expectEqual(@as(usize, 0), str.length(""));
    try testing.expectEqual(@as(usize, 5), str.length("hello"));
}

test "lengthBounded never reads past max" {
    try testing.expectEqual(@as(usize, 3), str.lengthBounded("abc", 10));
    try testing.expectEqual(@as(usize, 2), str.lengthBounded("abc", 2));
    try testing.expectEqual(@as(usize, 0), str.lengthBounded("abc", 0));
}

test "compare returns the byte difference, unlike memcmp" {
    try testing.expectEqual(@as(i32, 0), str.compare("abc", "abc"));
    try testing.expectEqual(@as(i32, 25), str.compare("z", "a"));
    try testing.expectEqual(@as(i32, -25), str.compare("a", "z"));
    // A shorter prefix loses by the whole value of the next byte.
    try testing.expectEqual(@as(i32, -'c'), str.compare("ab", "abc"));
}

test "compare treats bytes as unsigned" {
    // 0x80 as a signed char would be negative and invert the comparison.
    const high = [_:0]u8{0x80};
    const low = [_:0]u8{0x01};
    try testing.expect(str.compare(&high, &low) > 0);
}

test "compareBounded stops at n or at a shared terminator" {
    try testing.expectEqual(@as(i32, 0), str.compareBounded("abc", "abd", 2));
    try testing.expectEqual(@as(i32, -1), str.compareBounded("abc", "abd", 3));
    try testing.expectEqual(@as(i32, 0), str.compareBounded("ab", "ab", 100));
}

test "indexOfChar finds the terminator when asked for it" {
    try testing.expectEqual(@as(?usize, 1), str.indexOfChar("abc", 'b'));
    try testing.expectEqual(@as(?usize, null), str.indexOfChar("abc", 'z'));
    try testing.expectEqual(@as(?usize, 3), str.indexOfChar("abc", 0));
    try testing.expectEqual(@as(?usize, 0), str.indexOfChar("", 0));
}

test "lastIndexOfChar finds the final match" {
    try testing.expectEqual(@as(?usize, 3), str.lastIndexOfChar("abab", 'b'));
    try testing.expectEqual(@as(?usize, null), str.lastIndexOfChar("abab", 'z'));
    try testing.expectEqual(@as(?usize, 4), str.lastIndexOfChar("abab", 0));
}

test "indexOfString matches an empty needle at the start" {
    try testing.expectEqual(@as(?usize, 0), str.indexOfString("abc", ""));
    try testing.expectEqual(@as(?usize, 0), str.indexOfString("", ""));
    try testing.expectEqual(@as(?usize, null), str.indexOfString("", "a"));
    try testing.expectEqual(@as(?usize, 2), str.indexOfString("abcd", "cd"));
    try testing.expectEqual(@as(?usize, null), str.indexOfString("abcd", "cde"));
    try testing.expectEqual(@as(?usize, 3), str.indexOfString("aaab", "b"));
}

test "indexOfString does not run off the end on a partial tail match" {
    try testing.expectEqual(@as(?usize, null), str.indexOfString("abc", "abcd"));
}

test "copy writes the terminator" {
    var dst: [8]u8 = @splat(0xFF);
    str.copy(&dst, "abc");
    try testing.expectEqualSlices(u8, &[_]u8{ 'a', 'b', 'c', 0, 0xFF, 0xFF, 0xFF, 0xFF }, &dst);
}

test "copyBounded pads short sources and truncates long ones" {
    var dst: [6]u8 = @splat(0xFF);
    str.copyBounded(&dst, "ab", 6);
    try testing.expectEqualSlices(u8, &[_]u8{ 'a', 'b', 0, 0, 0, 0 }, &dst);

    var tight: [3]u8 = @splat(0xFF);
    str.copyBounded(&tight, "abcdef", 3);
    // No terminator: exactly what strncpy does when it runs out of room.
    try testing.expectEqualSlices(u8, &[_]u8{ 'a', 'b', 'c' }, &tight);
}

test "copyBounded with n of zero writes nothing" {
    var dst: [2]u8 = @splat(0xFF);
    str.copyBounded(&dst, "abc", 0);
    try testing.expectEqualSlices(u8, &[_]u8{ 0xFF, 0xFF }, &dst);
}

test "absolute folds negatives and leaves the minimum alone" {
    try testing.expectEqual(@as(i32, 5), math.absolute(5));
    try testing.expectEqual(@as(i32, 5), math.absolute(-5));
    try testing.expectEqual(@as(i32, 0), math.absolute(0));
    // No representable answer; the C wrapped and so does this.
    try testing.expectEqual(std.math.minInt(i32), math.absolute(std.math.minInt(i32)));
}

test "the errno slot is one stable location" {
    const first = &math.errno_slot;
    math.errno_slot = 7;
    try testing.expectEqual(@as(i32, 7), first.*);
    math.errno_slot = 0;
}

test "a zero seed is remapped so the generator still advances" {
    rng.seed(0);
    try testing.expect(rng.next() != 0);
}

test "the same seed replays the same sequence" {
    rng.seed(42);
    const first = rng.next();
    rng.seed(42);
    try testing.expectEqual(first, rng.next());
}

test "different seeds diverge" {
    rng.seed(1);
    const one = rng.next();
    rng.seed(2);
    try testing.expect(one != rng.next());
}

test "each draw advances the state" {
    rng.seed(1);
    const a = rng.next();
    const b = rng.next();
    const c = rng.next();
    try testing.expect(a != b or b != c);
}

test "every draw stays inside RAND_MAX" {
    rng.seed(7);
    for (0..64) |_| {
        try testing.expect(rng.next() <= rng.rand_max);
    }
}

const std = @import("std");
const testing = std.testing;
