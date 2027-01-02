//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMOD relocatable module header reader for `.fwapp` packing (`RA8FW-1621`).
//! Reads the 48-byte `RMOD` header produced by `module_pack` (`fw_rtos`).

const std = @import("std");

/// RMOD magic ID, ASCII "RMOD".
pub const id: u32 = 0x444F4D52; // little-endian "RMOD"

pub const Header = struct {
    pub const bytes: usize = 48;
    pub const off_magic: usize = 0;
    pub const off_code_size: usize = 8;
    pub const off_data_size: usize = 12;
    pub const off_bss_size: usize = 16;
    pub const off_entry_offset: usize = 20;
    pub const off_stack_size: usize = 24;
    pub const off_reloc_count: usize = 28;
};

/// Why a binary was not taken as a RMOD module.
pub const Error = error{
    ShortImage,
    NotAModule,
    SizeMismatch,
    BadEntry,
};

pub const Module = struct {
    entry_offset: u32,
    stack_size: u32,
    code_size: u32,
    ram_data_size: u32,
};

fn readU32(bytes: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, bytes[off..][0..4], .little);
}

/// Read and validate the 48-byte RMOD header at the head of `bytes`.
pub fn read(bytes: []const u8) Error!Module {
    if (bytes.len < Header.bytes) return Error.ShortImage;
    if (readU32(bytes, Header.off_magic) != id) return Error.NotAModule;

    const code_size = readU32(bytes, Header.off_code_size);
    const data_size = readU32(bytes, Header.off_data_size);
    const bss_size = readU32(bytes, Header.off_bss_size);
    const entry = readU32(bytes, Header.off_entry_offset);
    const stack_size = readU32(bytes, Header.off_stack_size);
    const reloc_count = readU32(bytes, Header.off_reloc_count);

    if (code_size == 0) return Error.SizeMismatch;
    const reloc_bytes: u64 = @as(u64, reloc_count) * 4;
    const expected_len: u64 = Header.bytes + reloc_bytes + code_size + data_size;
    if (expected_len != bytes.len) return Error.SizeMismatch;
    if (entry >= code_size) return Error.BadEntry;

    return .{
        .entry_offset = entry,
        .stack_size = stack_size,
        .code_size = @intCast(bytes.len),
        .ram_data_size = data_size +| bss_size,
    };
}

test "RMOD header reports entry, stack, total code size, and RAM size" {
    const bytes = module();
    const parsed = try preamble.read(&bytes);
    try std.testing.expectEqual(@as(u32, 0x20), parsed.entry_offset);
    try std.testing.expectEqual(@as(u32, 0x400), parsed.stack_size);
    try std.testing.expectEqual(@as(u32, image_len), parsed.code_size);
    try std.testing.expectEqual(@as(u32, test_data_size + test_bss_size), parsed.ram_data_size);
}

const preamble = @This();
const test_reloc_count: usize = 2;
const test_code_size: usize = 128;
const test_data_size: usize = 32;
const test_bss_size: usize = 64;
const image_len: usize = preamble.Header.bytes + test_reloc_count * 4 + test_code_size + test_data_size;

fn module() [image_len]u8 {
    var bytes: [image_len]u8 = @splat(0);
    std.mem.writeInt(u32, bytes[preamble.Header.off_magic..][0..4], preamble.id, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_code_size..][0..4], test_code_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_data_size..][0..4], test_data_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_bss_size..][0..4], test_bss_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_entry_offset..][0..4], 0x20, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_stack_size..][0..4], 0x400, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_reloc_count..][0..4], test_reloc_count, .little);
    return bytes;
}

fn put(bytes: []u8, offset: usize, value: u32) void {
    std.mem.writeInt(u32, bytes[offset..][0..4], value, .little);
}

test "an image without the RMOD magic is not a module" {
    var bytes = module();
    put(&bytes, preamble.Header.off_magic, 0x4D4F4455);
    try std.testing.expectError(preamble.Error.NotAModule, preamble.read(&bytes));
}

test "an image shorter than the RMOD header is refused" {
    const bytes = module();
    try std.testing.expectError(preamble.Error.ShortImage, preamble.read(bytes[0 .. preamble.Header.bytes - 1]));
}

test "a size mismatch is refused" {
    var bytes = module();
    put(&bytes, preamble.Header.off_code_size, test_code_size - 4);
    try std.testing.expectError(preamble.Error.SizeMismatch, preamble.read(&bytes));
}

test "an entry past the code is refused" {
    var bytes = module();
    put(&bytes, preamble.Header.off_entry_offset, test_code_size);
    try std.testing.expectError(preamble.Error.BadEntry, preamble.read(&bytes));
    put(&bytes, preamble.Header.off_entry_offset, 0xFFFF_FFFF);
    try std.testing.expectError(preamble.Error.BadEntry, preamble.read(&bytes));
}
