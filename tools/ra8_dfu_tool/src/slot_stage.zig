//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DFU bootloader slot stager matching stage_slot_image.py (RA8FW-1492).

const std = @import("std");
const rot_sign = @import("rot_sign.zig");
const enc = @import("dfu_encrypt.zig");
const ihex = @import("ihex.zig");

pub const slot_a_base: u32 = 0x02020000;
pub const slot_b_base: u32 = 0x0208F000;
pub const hdr_offset: u32 = 0x0006EFE0;
pub const hdr_magic: u32 = 0x52413844;
pub const run_base: u32 = 0x22020000;
pub const page_bytes: usize = 0x20;
pub const ns_rot_header_offset: usize = 0x40;
pub const ns_rot_header_magic: u32 = 0x3152534E; // "NSR1" little-endian

pub const Slot = enum { a, b };

pub fn stageSlotHex(
    allocator: std.mem.Allocator,
    payload: []const u8,
    slot: Slot,
    seq: u32,
    signed: bool,
    encrypt_pubkey65: ?[65]u8,
    enc_seed: ?[]const u8,
    io: std.Io,
) ![]u8 {
    var owned_slot: []u8 = &.{};
    var img_len: usize = 0;

    if (!signed) {
        if (payload.len == 0) return error.EmptyPayload;
        if (payload.len > hdr_offset) return error.SlotOverflow;
        const padded_len = ((payload.len + page_bytes - 1) / page_bytes) * page_bytes;
        const padded = try allocator.alloc(u8, padded_len);
        defer allocator.free(padded);
        @memcpy(padded[0..payload.len], payload);
        @memset(padded[payload.len..], 0xFF);
        img_len = padded_len;
        if (encrypt_pubkey65) |pk| {
            const e = try enc.encryptBody(allocator, padded, pk, enc_seed, .{}, io);
            defer allocator.free(e.ciphertext);
            owned_slot = try allocator.alloc(u8, e.ciphertext.len + enc.envelope_bytes);
            @memcpy(owned_slot[0..e.ciphertext.len], e.ciphertext);
            @memcpy(owned_slot[e.ciphertext.len..], &e.envelope);
        } else {
            owned_slot = try allocator.dupe(u8, padded);
        }
    } else {
        if (payload.len <= rot_sign.trailer_bytes) return error.SignedImageTooSmall;
        img_len = payload.len - rot_sign.trailer_bytes;
        if (img_len % page_bytes != 0) return error.SignedBodyNotPageAligned;
        if (encrypt_pubkey65) |pk| {
            owned_slot = try enc.encryptSignedImage(allocator, payload, pk, enc_seed, io);
        } else {
            owned_slot = try allocator.dupe(u8, payload);
        }
    }
    defer allocator.free(owned_slot);

    if (owned_slot.len > hdr_offset) return error.SlotOverflow;

    const crc = std.hash.Crc32.hash(owned_slot[0..img_len]);
    var hdr: [32]u8 = @splat(0);
    std.mem.writeInt(u32, hdr[0..4], hdr_magic, .little);
    std.mem.writeInt(u32, hdr[4..8], seq, .little);
    std.mem.writeInt(u32, hdr[8..12], @intCast(img_len), .little);
    std.mem.writeInt(u32, hdr[12..16], crc, .little);
    std.mem.writeInt(u32, hdr[16..20], run_base, .little);

    const base: u32 = if (slot == .a) slot_a_base else slot_b_base;
    var hex: std.ArrayList(u8) = .empty;
    errdefer hex.deinit(allocator);
    try ihex.appendDataBlock(allocator, &hex, owned_slot, base);
    try ihex.appendDataBlock(allocator, &hex, &hdr, base + hdr_offset);
    try ihex.appendEof(allocator, &hex);
    return hex.toOwnedSlice(allocator);
}

pub fn readNsRotBodyLen(raw_ns_bin: []const u8) !u32 {
    if (raw_ns_bin.len < ns_rot_header_offset + 8) return error.MissingNsRotHeader;
    if (std.mem.readInt(u32, raw_ns_bin[ns_rot_header_offset..][0..4], .little) != ns_rot_header_magic) {
        return error.MissingNsRotHeader;
    }
    return std.mem.readInt(u32, raw_ns_bin[ns_rot_header_offset + 4 ..][0..4], .little);
}
