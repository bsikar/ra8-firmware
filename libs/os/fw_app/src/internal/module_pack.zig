//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pack a module binary into a signed `.fwapp`: the preamble supplies the
//! entry and the stack, the caller supplies the identity, and the whole binary
//! is the code segment. The data segment is empty because a module's data is
//! built in RAM at load, not carried in the file. This is the path the
//! `fwapp_pack` tool runs.

const std = @import("std");
const pack = @import("appimg_pack.zig");

/// The module preamble reader, re-exported for the tool and its tests.
pub const preamble = @import("txm_preamble.zig");
/// The packer, re-exported so a caller reaches the gate through one import.
pub const packer = pack;

/// What the caller says about the module that its binary does not.
pub const Identity = struct {
    app_id: []const u8,
    display_name: []const u8,
    capabilities: u32 = pack.gate.image.Capability.none,
    icon: ?[]const u8 = null,
};

pub const Error = preamble.Error || pack.Error;

/// Pack and sign `module`. The caller owns the returned bytes.
pub fn packModule(
    allocator: std.mem.Allocator,
    module: []const u8,
    identity: Identity,
    key_pair: std.crypto.sign.Ed25519.KeyPair,
) Error![]u8 {
    const described = try preamble.read(module);
    const manifest: pack.Manifest = .{
        .entry_offset = described.entry_offset,
        .stack_size = described.stack_size,
        .capabilities = identity.capabilities,
        .app_id = identity.app_id,
        .display_name = identity.display_name,
        .icon = identity.icon,
    };
    return pack.pack(allocator, manifest, module, &.{}, key_pair);
}

test "a packed module is admitted with its RMOD entry and stack" {
    const key_pair = try keyPair();
    const bin = testModule();
    const image = try module_pack.packModule(std.testing.allocator, &bin, test_identity, key_pair);
    defer std.testing.allocator.free(image);

    const head = try admit(image, key_pair);
    try std.testing.expectEqual(@as(u32, 0x20), head.entry_offset);
    try std.testing.expectEqual(@as(u32, 0x400), head.stack_size);
    try std.testing.expectEqual(@as(u32, image_len), head.code_size);
    try std.testing.expectEqual(@as(u32, 0), head.data_size);
    try std.testing.expectEqualSlices(u8, &bin, image[header_bytes..]);
}

const module_pack = @This();
const gate = pack.gate;
const appimg = gate.image;

const Ed25519 = std.crypto.sign.Ed25519;
const code_size: usize = 128;
const data_size: usize = 32;
const image_len: usize = preamble.Header.bytes + code_size + data_size;
const header_bytes = @sizeOf(appimg.Header);

const test_identity: module_pack.Identity = .{
    .app_id = "com.ra8.txm_hello_m33",
    .display_name = "Hello M33",
};

fn testModule() [image_len]u8 {
    var bytes: [image_len]u8 = @splat(0x5A);
    std.mem.writeInt(u32, bytes[preamble.Header.off_magic..][0..4], preamble.id, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_code_size..][0..4], code_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_data_size..][0..4], data_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_bss_size..][0..4], 64, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_entry_offset..][0..4], 0x20, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_stack_size..][0..4], 0x400, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_reloc_count..][0..4], 0, .little);
    return bytes;
}

fn keyPair() !Ed25519.KeyPair {
    return Ed25519.KeyPair.generateDeterministic(@as([Ed25519.KeyPair.seed_length]u8, @splat(0x24)));
}

fn admit(bytes: []const u8, key_pair: Ed25519.KeyPair) gate.Error!appimg.Header {
    const public_key = key_pair.public_key.toBytes();
    return gate.verify(pack.hostBackend(&public_key, appimg.Capability.known), bytes);
}

test "a packed module with a changed code byte is refused" {
    const key_pair = try keyPair();
    const bin = testModule();
    const image = try module_pack.packModule(std.testing.allocator, &bin, test_identity, key_pair);
    defer std.testing.allocator.free(image);

    image[header_bytes + 0x20] ^= 0x01;
    try std.testing.expectError(gate.Error.BadSignature, admit(image, key_pair));
}

test "a truncated packed module is refused" {
    const key_pair = try keyPair();
    const bin = testModule();
    const image = try module_pack.packModule(std.testing.allocator, &bin, test_identity, key_pair);
    defer std.testing.allocator.free(image);

    try std.testing.expectError(appimg.Error.ShortImage, admit(image[0 .. image.len - 1], key_pair));
}
