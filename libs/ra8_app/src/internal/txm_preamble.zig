//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ZMOD relocatable module header reader for `.ra8app` packing (`RA8FW-1621`).
//! Reads the 48-byte `ZMOD` header produced by `zmod_pack` (`ra8_zig_rtos`).

const std = @import("std");

/// ZMOD magic ID, ASCII "ZMOD".
pub const id: u32 = 0x444F4D5A; // little-endian "ZMOD"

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

/// Why a binary was not taken as a ZMOD module.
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

/// Read and validate the 48-byte ZMOD header at the head of `bytes`.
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
