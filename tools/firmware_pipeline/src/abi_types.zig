//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-layout binary contract types and constants for `firmware_pipeline`.

pub const Status = enum(i32) {
    ok = 0,
    invalid_argument = 1,
    invalid_size = 2,
    empty_image = 3,
};

pub const abi_version: u32 = 0x5A495001;

pub const Config = extern struct {
    abi_version: u32 = 0,
    reserved0: u32 = 0,
};

pub const Result = extern struct {
    byte_count: u64 = 0,
    zero_count: u64 = 0,
    erased_count: u64 = 0,
    fnv1a64: u64 = 0,
    zig_xor8: u8 = 0,
    zig_stage_marker: u8 = 0,
    reserved: [6]u8 = @splat(0),
};

comptime {
    if (@sizeOf(Status) != 4) @compileError("pipeline status ABI size");
    if (@sizeOf(Config) != 8) @compileError("pipeline config ABI size");
    if (@sizeOf(Result) != 40) @compileError("pipeline result ABI size");
    if (@alignOf(Result) != 8) @compileError("pipeline result ABI alignment");
    if (@offsetOf(Result, "zig_xor8") != 32) @compileError("Zig XOR offset");
}
