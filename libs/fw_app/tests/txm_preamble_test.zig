//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the ZMOD module header reader (`txm_preamble.zig`, `RA8FW-1621`).

const std = @import("std");
const module_pack = @import("module_pack");
const preamble = module_pack.preamble;

comptime {
    _ = @import("app_api_fake.zig");
}

const reloc_count: usize = 2;
const code_size: usize = 128;
const data_size: usize = 32;
const bss_size: usize = 64;
const image_len: usize = preamble.Header.bytes + reloc_count * 4 + code_size + data_size;

fn module() [image_len]u8 {
    var bytes: [image_len]u8 = @splat(0);
    std.mem.writeInt(u32, bytes[preamble.Header.off_magic..][0..4], preamble.id, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_code_size..][0..4], code_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_data_size..][0..4], data_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_bss_size..][0..4], bss_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_entry_offset..][0..4], 0x20, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_stack_size..][0..4], 0x400, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_reloc_count..][0..4], reloc_count, .little);
    return bytes;
}

fn put(bytes: []u8, offset: usize, value: u32) void {
    std.mem.writeInt(u32, bytes[offset..][0..4], value, .little);
}

test "ZMOD header reports entry, stack, total code size, and RAM size" {
    const bytes = module();
    const read = try preamble.read(&bytes);
    try std.testing.expectEqual(@as(u32, 0x20), read.entry_offset);
    try std.testing.expectEqual(@as(u32, 0x400), read.stack_size);
    try std.testing.expectEqual(@as(u32, image_len), read.code_size);
    try std.testing.expectEqual(@as(u32, data_size + bss_size), read.ram_data_size);
}

test "an image without the ZMOD magic is not a module" {
    var bytes = module();
    put(&bytes, preamble.Header.off_magic, 0x4D4F4455);
    try std.testing.expectError(preamble.Error.NotAModule, preamble.read(&bytes));
}

test "an image shorter than the ZMOD header is refused" {
    const bytes = module();
    try std.testing.expectError(preamble.Error.ShortImage, preamble.read(bytes[0 .. preamble.Header.bytes - 1]));
}

test "a size mismatch is refused" {
    var bytes = module();
    put(&bytes, preamble.Header.off_code_size, code_size - 4);
    try std.testing.expectError(preamble.Error.SizeMismatch, preamble.read(&bytes));
}

test "an entry past the code is refused" {
    var bytes = module();
    put(&bytes, preamble.Header.off_entry_offset, code_size);
    try std.testing.expectError(preamble.Error.BadEntry, preamble.read(&bytes));
    put(&bytes, preamble.Header.off_entry_offset, 0xFFFF_FFFF);
    try std.testing.expectError(preamble.Error.BadEntry, preamble.read(&bytes));
}
