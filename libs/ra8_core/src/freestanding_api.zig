//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig facade over the freestanding runtime primitives archive (`ra8_core`
//! built with `-Dabi-prefix=ra8_` on host or empty prefix on freestanding ARM).

const options = @import("build_options");
const prefix = options.abi_prefix;

pub const rand_max: c_int = 0x7FFF_FFFF;

pub const memset = @extern(
    *const fn (dst: ?*anyopaque, value: c_int, n: usize) callconv(.c) ?*anyopaque,
    .{ .name = prefix ++ "memset" },
);
pub const memcpy = @extern(
    *const fn (noalias dst: ?*anyopaque, noalias src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque,
    .{ .name = prefix ++ "memcpy" },
);
pub const memmove = @extern(
    *const fn (dst: ?*anyopaque, src: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque,
    .{ .name = prefix ++ "memmove" },
);
pub const memcmp = @extern(
    *const fn (a: ?*const anyopaque, b: ?*const anyopaque, n: usize) callconv(.c) c_int,
    .{ .name = prefix ++ "memcmp" },
);
pub const memchr = @extern(
    *const fn (s: ?*const anyopaque, c: c_int, n: usize) callconv(.c) ?*anyopaque,
    .{ .name = prefix ++ "memchr" },
);
pub const strlen = @extern(
    *const fn (s: [*:0]const u8) callconv(.c) usize,
    .{ .name = prefix ++ "strlen" },
);
pub const strnlen = @extern(
    *const fn (s: [*]const u8, maxlen: usize) callconv(.c) usize,
    .{ .name = prefix ++ "strnlen" },
);
pub const strcmp = @extern(
    *const fn (a: [*:0]const u8, b: [*:0]const u8) callconv(.c) c_int,
    .{ .name = prefix ++ "strcmp" },
);
pub const strncmp = @extern(
    *const fn (a: [*]const u8, b: [*]const u8, n: usize) callconv(.c) c_int,
    .{ .name = prefix ++ "strncmp" },
);
pub const strchr = @extern(
    *const fn (s: [*:0]const u8, c: c_int) callconv(.c) ?[*]u8,
    .{ .name = prefix ++ "strchr" },
);
pub const strrchr = @extern(
    *const fn (s: [*:0]const u8, c: c_int) callconv(.c) ?[*]u8,
    .{ .name = prefix ++ "strrchr" },
);
pub const strstr = @extern(
    *const fn (haystack: [*:0]const u8, needle: [*:0]const u8) callconv(.c) ?[*]u8,
    .{ .name = prefix ++ "strstr" },
);
pub const strcpy = @extern(
    *const fn (noalias dst: [*]u8, noalias src: [*:0]const u8) callconv(.c) [*]u8,
    .{ .name = prefix ++ "strcpy" },
);
pub const strncpy = @extern(
    *const fn (noalias dst: [*]u8, noalias src: [*]const u8, n: usize) callconv(.c) [*]u8,
    .{ .name = prefix ++ "strncpy" },
);
pub const abs = @extern(
    *const fn (j: c_int) callconv(.c) c_int,
    .{ .name = prefix ++ "abs" },
);
pub const srand = @extern(
    *const fn (value: c_uint) callconv(.c) void,
    .{ .name = prefix ++ "srand" },
);
pub const rand = @extern(
    *const fn () callconv(.c) c_int,
    .{ .name = prefix ++ "rand" },
);
