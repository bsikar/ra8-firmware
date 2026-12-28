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

fn memset(dst: ?*anyopaque, value: c_int, n: usize) callconv(.c) ?*anyopaque {
    const bytes: [*]u8 = @ptrCast(dst orelse return dst);
    mem.set(bytes[0..n], @truncate(@as(c_uint, @bitCast(value))));
    return dst;
}

fn memcpy(noalias dst: ?*anyopaque, noalias src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque {
    if (n != 0) {
        const out: [*]u8 = @ptrCast(dst orelse return dst);
        const in: [*]const u8 = @ptrCast(src orelse return dst);
        mem.copy(out[0..n], in[0..n]);
    }
    return dst;
}

fn memmove(dst: ?*anyopaque, src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque {
    if (n != 0) {
        const out: [*]u8 = @ptrCast(dst orelse return dst);
        const in: [*]const u8 = @ptrCast(src orelse return dst);
        mem.move(out[0..n], in[0..n]);
    }
    return dst;
}

fn memcmp(a: ?*const anyopaque, b: ?*const anyopaque, n: usize) callconv(.c) c_int {
    if (n == 0) return 0;
    const left: [*]const u8 = @ptrCast(a orelse return if (b == null) 0 else -1);
    const right: [*]const u8 = @ptrCast(b orelse return 1);
    return mem.compare(left[0..n], right[0..n]);
}

// -- COMPAT(@fw-final-integrator): host-prefixed test-only C stdlib exports -

fn memchr(s: ?*const anyopaque, c: c_int, n: usize) callconv(.c) ?*anyopaque {
    const bytes: [*]const u8 = @ptrCast(s orelse return null);
    const target: u8 = @truncate(@as(c_uint, @bitCast(c)));
    const found = mem.indexOf(bytes[0..n], target) orelse return null;
    return @ptrCast(@constCast(bytes + found));
}

fn strlen(s: [*:0]const u8) callconv(.c) usize {
    return str.length(s);
}

fn strnlen(s: [*]const u8, maxlen: usize) callconv(.c) usize {
    return str.lengthBounded(s, maxlen);
}

fn strcmp(a: [*:0]const u8, b: [*:0]const u8) callconv(.c) c_int {
    return str.compare(a, b);
}

fn strncmp(a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int {
    if (n == 0) return 0;
    return str.compareBounded(a, b, n);
}

fn strchr(s: [*:0]const u8, c: c_int) callconv(.c) ?[*]u8 {
    const target: u8 = @truncate(@as(c_uint, @bitCast(c)));
    const found = str.indexOfChar(s, target) orelse return null;
    return @constCast(s + found);
}

fn strrchr(s: [*:0]const u8, c: c_int) callconv(.c) ?[*]u8 {
    const target: u8 = @truncate(@as(c_uint, @bitCast(c)));
    const found = str.lastIndexOfChar(s, target) orelse return null;
    return @constCast(s + found);
}

fn strstr(haystack: [*:0]const u8, needle: [*:0]const u8) callconv(.c) ?[*]u8 {
    const found = str.indexOfString(haystack, needle) orelse return null;
    return @constCast(haystack + found);
}

fn strcpy(noalias dst: [*]u8, noalias src: [*:0]const u8) callconv(.c) [*]u8 {
    str.copy(dst, src);
    return dst;
}

fn strncpy(noalias dst: [*]u8, noalias src: [*]const u8, n: usize) callconv(.c) [*]u8 {
    str.copyBounded(dst, src, n);
    return dst;
}

fn abs(j: c_int) callconv(.c) c_int {
    return math.absolute(j);
}

fn srand(value: c_uint) callconv(.c) void {
    rng.seed(@intCast(value));
}

fn rand() callconv(.c) c_int {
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
    for (compiler_required_surface) |entry| {
        @export(entry[1], .{ .name = options.abi_prefix ++ entry[0], .linkage = .strong });
    }
    if (options.abi_prefix.len > 0) {
        for (host_test_compat_surface) |entry| {
            @export(entry[1], .{ .name = options.abi_prefix ++ entry[0], .linkage = .strong });
        }
    }
    // Only the ARM EABI's libm asks for __errno, and only an ARM image links it.
    if (builtin.target.cpu.arch.isArm() or builtin.target.cpu.arch.isThumb()) {
        @export(&errnoLocation, .{ .name = options.abi_prefix ++ "__errno", .linkage = .strong });
        for (aeabi_surface) |entry| {
            @export(entry[1], .{ .name = options.abi_prefix ++ entry[0], .linkage = .strong });
        }
    }
}
