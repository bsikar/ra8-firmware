//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-side `.fwapp` v3 packer and Ed25519 signer (RA8FW-474). Always emits
//! canonical 224-byte format v3 containers (`format_version = 3`) with a
//! SHA-256 payload digest and RFC 8032 deterministic Ed25519 signature over
//! `header[0..160] || payload`.

const std = @import("std");
pub const gate = @import("appimg_verify.zig");

const appimg = gate.image;
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const Header = appimg.Header;

pub const Error = appimg.Error || std.mem.Allocator.Error || error{
    /// `app_id` or `display_name` does not leave room for a NUL terminator.
    NameTooLong,
    /// The Ed25519 key pair was rejected by the signer.
    KeyRejected,
};

/// Everything the header records that cannot be read off the raw segment lengths.
pub const Manifest = struct {
    entry_offset: u32 = 0,
    stack_size: u32 = appimg.Format.stack_min,
    bss_size: u32 = 0,
    abi_major: u16 = appimg.Format.api_version_current,
    abi_minor: u16 = appimg.Format.api_minor_current,
    app_version_major: u16 = 1,
    app_version_minor: u16 = 0,
    app_version_patch: u16 = 0,
    flags: u16 = appimg.Flags.pic_code,
    capabilities: u32 = appimg.Capability.none,
    app_id: []const u8,
    display_name: []const u8,
    /// Optional 64-byte 2-bit grayscale 16x16 icon payload.
    icon: ?[]const u8 = null,
};

fn field(comptime width: usize, text: []const u8) Error![width]u8 {
    if (text.len >= width) return Error.NameTooLong;
    var out: [width]u8 = @splat(0);
    @memcpy(out[0..text.len], text);
    return out;
}

/// The unsigned v3 header for a payload of `code_len` + `data_len` bytes.
/// `payload_sha256` is zeroed here and populated by `assemble` once payload bytes are laid out.
pub fn header(manifest: Manifest, code_len: usize, data_len: usize) Error!Header {
    const limit = std.math.maxInt(u32);
    if (code_len > limit or data_len > limit) return appimg.Error.OutOfRange;

    var icon_offset: u32 = 0;
    var icon_length: u32 = 0;

    if (manifest.icon) |icon_data| {
        if (icon_data.len != appimg.Format.icon_bytes) return appimg.Error.OutOfRange;
        const payload_sum = std.math.add(usize, code_len, data_len) catch return appimg.Error.OutOfRange;
        if (payload_sum > limit) return appimg.Error.OutOfRange;
        icon_offset = @intCast(payload_sum);
        icon_length = @intCast(icon_data.len);
    }

    const code_u32: u32 = @intCast(code_len);
    const data_u32: u32 = @intCast(data_len);
    const ram_cap = std.math.add(u32, std.math.add(u32, data_u32, manifest.bss_size) catch return appimg.Error.OutOfRange, manifest.stack_size) catch return appimg.Error.OutOfRange;
    const code_data_cap = std.math.add(u32, code_u32, data_u32) catch return appimg.Error.OutOfRange;
    const flash_cap = std.math.add(u32, code_data_cap, icon_length) catch return appimg.Error.OutOfRange;

    return .{
        .magic = appimg.Format.magic,
        .format_version = appimg.Format.version,
        .abi_major = manifest.abi_major,
        .abi_minor = manifest.abi_minor,
        .app_version_major = manifest.app_version_major,
        .app_version_minor = manifest.app_version_minor,
        .app_version_patch = manifest.app_version_patch,
        .flags = manifest.flags,
        .entry_offset = manifest.entry_offset,
        .code_size = code_u32,
        .data_size = data_u32,
        .bss_size = manifest.bss_size,
        .stack_size = manifest.stack_size,
        .ram_cap_bytes = ram_cap,
        .flash_cap_bytes = flash_cap,
        .capabilities = @as(u64, manifest.capabilities),
        .app_id = try field(appimg.Width.app_id, manifest.app_id),
        .display_name = try field(appimg.Width.display_name, manifest.display_name),
        .icon_offset = icon_offset,
        .icon_length = icon_length,
        .payload_sha256 = @splat(0),
        .signature = @splat(0),
    };
}

/// Lay out `header_v3 || code || data [|| icon]` with computed SHA-256 digest
/// and an all-zero (unsigned) signature. The caller owns the returned bytes.
pub fn assemble(
    allocator: std.mem.Allocator,
    manifest: Manifest,
    code: []const u8,
    data: []const u8,
) Error![]u8 {
    var head = try header(manifest, code.len, data.len);
    const bytes = try allocator.alloc(u8, head.imageLen());
    errdefer allocator.free(bytes);

    const payload_base = head.headerSize();
    @memcpy(bytes[payload_base..][0..code.len], code);
    @memcpy(bytes[payload_base + code.len ..][0..data.len], data);
    if (manifest.icon) |icon_data| {
        @memcpy(bytes[payload_base + head.icon_offset ..][0..icon_data.len], icon_data);
    }

    Sha256.hash(bytes[payload_base..], &head.payload_sha256, .{});
    @memcpy(bytes[0..payload_base], std.mem.asBytes(&head));

    _ = try appimg.parse(bytes);
    return bytes;
}

/// Sign an assembled v3 image in place over `header[0..160] || payload`.
pub fn sign(allocator: std.mem.Allocator, bytes: []u8, key_pair: Ed25519.KeyPair) Error!void {
    const head = try appimg.parse(bytes);
    const msg = try gate.signedMessage(head, bytes);
    const joined = try std.mem.concat(allocator, u8, &.{ msg.head, msg.tail });
    defer allocator.free(joined);
    const signature = key_pair.sign(joined, null) catch return Error.KeyRejected;
    const sig_offset = head.signatureOffset();
    @memcpy(bytes[sig_offset..][0..appimg.Width.signature], &signature.toBytes());
}

/// Assemble and sign in one step. The caller owns the returned bytes.
pub fn pack(
    allocator: std.mem.Allocator,
    manifest: Manifest,
    code: []const u8,
    data: []const u8,
    key_pair: Ed25519.KeyPair,
) Error![]u8 {
    const bytes = try assemble(allocator, manifest, code, data);
    errdefer allocator.free(bytes);
    try sign(allocator, bytes, key_pair);
    return bytes;
}

/// The host's Ed25519 verify, in the gate's backend shape.
pub fn verifyStd(
    ctx: ?*anyopaque,
    msg: gate.Message,
    signature: *const [appimg.Width.signature]u8,
    public_key: *const [gate.pubkey_bytes]u8,
) gate.Verdict {
    _ = ctx;
    const key = Ed25519.PublicKey.fromBytes(public_key.*) catch return .bad;
    var verifier = Ed25519.Signature.fromBytes(signature.*).verifier(key) catch return .bad;
    verifier.update(msg.head);
    verifier.update(msg.tail);
    verifier.verify() catch return .bad;
    return .good;
}

/// A gate backend that checks signatures with `verifyStd`.
pub fn hostBackend(public_key: *const [gate.pubkey_bytes]u8, granted: u32) gate.Backend {
    return .{ .verify = verifyStd, .public_key = public_key, .granted = granted };
}

test "a packed image is admitted under its own key with the test_manifest intact" {
    const key_pair = try keyPair(0x42);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    try std.testing.expectEqualSlices(u8, "FWAP", bytes[0..4]);

    const head = try admit(bytes, key_pair);
    try std.testing.expectEqual(@as(usize, header_bytes + test_code.len + test_data.len), bytes.len);
    try std.testing.expectEqual(@as(u32, 3), head.format_version);
    try std.testing.expectEqual(appimg.Format.abi_major, head.abi_major);
    try std.testing.expectEqual(@as(u32, 4), head.entry_offset);
    try std.testing.expectEqual(@as(u32, test_code.len), head.code_size);
    try std.testing.expectEqual(@as(u32, test_data.len), head.data_size);
    try std.testing.expectEqual(@as(u32, 0), head.icon_offset);
    try std.testing.expectEqual(@as(u32, 0), head.icon_length);
    try std.testing.expectEqual(appimg.Capability.display, head.capabilities);
    try std.testing.expectEqualStrings("com.ra8.hello", std.mem.sliceTo(&head.app_id, 0));
    try std.testing.expectEqualSlices(u8, &test_code, bytes[header_bytes..][0..test_code.len]);
    try std.testing.expectEqualSlices(u8, &test_data, bytes[header_bytes + test_code.len ..]);
}

const pack_mod = @This();
const header_bytes = @sizeOf(appimg.Header);

const test_code = [_]u8{ 0x00, 0xBF, 0x70, 0x47, 0x01, 0x02, 0x03, 0x04 };
const test_data = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD };

const test_manifest: pack_mod.Manifest = .{
    .entry_offset = 4,
    .stack_size = 0x800,
    .capabilities = appimg.Capability.display,
    .app_id = "com.ra8.hello",
    .display_name = "Hello",
};

fn keyPair(fill: u8) !Ed25519.KeyPair {
    return Ed25519.KeyPair.generateDeterministic(@as([Ed25519.KeyPair.seed_length]u8, @splat(fill)));
}

fn signedImage(key_pair: Ed25519.KeyPair) ![]u8 {
    return pack_mod.pack(std.testing.allocator, test_manifest, &test_code, &test_data, key_pair);
}

fn admit(bytes: []const u8, key_pair: Ed25519.KeyPair) gate.Error!appimg.Header {
    const public_key = key_pair.public_key.toBytes();
    return gate.verify(pack_mod.hostBackend(&public_key, appimg.Capability.known), bytes);
}

test "a packed image with icon is admitted and icon matches" {
    const icon_data: [64]u8 = @splat(0x55);
    var icon_manifest = test_manifest;
    icon_manifest.icon = &icon_data;

    const key_pair = try keyPair(0x42);
    const bytes = try pack_mod.pack(std.testing.allocator, icon_manifest, &test_code, &test_data, key_pair);
    defer std.testing.allocator.free(bytes);

    const head = try admit(bytes, key_pair);
    try std.testing.expectEqual(@as(u32, 3), head.format_version);
    try std.testing.expectEqual(@as(u32, test_code.len + test_data.len), head.icon_offset);
    try std.testing.expectEqual(@as(u32, 64), head.icon_length);
    try std.testing.expectEqual(@as(usize, header_bytes + test_code.len + test_data.len + 64), bytes.len);

    const icon = (try appimg.iconSlice(head, bytes)).?;
    try std.testing.expectEqualSlices(u8, &icon_data, icon);
}

test "a flipped icon byte in payload is refused as a bad signature" {
    const icon_data: [64]u8 = @splat(0xAA);
    var icon_manifest = test_manifest;
    icon_manifest.icon = &icon_data;

    const key_pair = try keyPair(0x42);
    const bytes = try pack_mod.pack(std.testing.allocator, icon_manifest, &test_code, &test_data, key_pair);
    defer std.testing.allocator.free(bytes);

    // Flip a byte in the icon payload
    bytes[bytes.len - 1] ^= 0x01;
    try std.testing.expectError(gate.Error.BadSignature, admit(bytes, key_pair));
}

test "a flipped payload byte is refused as a bad signature" {
    const key_pair = try keyPair(0x42);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    bytes[header_bytes + 1] ^= 0x01;
    try std.testing.expectError(gate.Error.BadSignature, admit(bytes, key_pair));
}

test "a flipped signed header byte is refused as a bad signature" {
    const key_pair = try keyPair(0x42);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    bytes[@offsetOf(appimg.Header, "display_name")] ^= 0x20;
    try std.testing.expectError(gate.Error.BadSignature, admit(bytes, key_pair));
}

test "an image signed by another key is refused" {
    const bytes = try signedImage(try keyPair(0x42));
    defer std.testing.allocator.free(bytes);

    try std.testing.expectError(gate.Error.BadSignature, admit(bytes, try keyPair(0x43)));
}

test "a corrupted signature is refused" {
    const key_pair = try keyPair(0x42);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    bytes[appimg.Header.signature_offset + 3] ^= 0x80;
    try std.testing.expectError(gate.Error.BadSignature, admit(bytes, key_pair));
}

test "an assembled but unsigned image is refused before any verify" {
    const key_pair = try keyPair(0x42);
    const bytes = try pack_mod.assemble(std.testing.allocator, test_manifest, &test_code, &test_data);
    defer std.testing.allocator.free(bytes);

    try std.testing.expectError(appimg.Error.Validation, admit(bytes, key_pair));
}

test "packing the same input twice gives the same bytes" {
    const key_pair = try keyPair(0x42);
    const first = try signedImage(key_pair);
    defer std.testing.allocator.free(first);
    const second = try signedImage(key_pair);
    defer std.testing.allocator.free(second);

    try std.testing.expectEqualSlices(u8, first, second);
}

test "a name that fills its whole field is refused" {
    var long = test_manifest;
    long.app_id = &@as([appimg.Width.app_id:0]u8, @splat('a'));
    try std.testing.expectError(
        pack_mod.Error.NameTooLong,
        pack_mod.assemble(std.testing.allocator, long, &test_code, &test_data),
    );
}

test "a test_manifest the parser would refuse is never assembled" {
    var bad = test_manifest;
    bad.entry_offset = test_code.len;
    try std.testing.expectError(
        appimg.Error.OutOfRange,
        pack_mod.assemble(std.testing.allocator, bad, &test_code, &test_data),
    );
    bad = test_manifest;
    bad.stack_size = appimg.Format.stack_min - 4;
    try std.testing.expectError(
        appimg.Error.OutOfRange,
        pack_mod.assemble(std.testing.allocator, bad, &test_code, &test_data),
    );
}

test "packed v3 image carries valid payload_sha256 and 224-byte header" {
    const key_pair = try keyPair(0x42);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    const head = try admit(bytes, key_pair);
    try std.testing.expectEqual(@as(u32, 3), head.format_version);
    try std.testing.expectEqual(@as(usize, 224 + test_code.len + test_data.len), bytes.len);

    var expected_sha: [32]u8 = undefined;
    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    hasher.update(&test_code);
    hasher.update(&test_data);
    hasher.final(&expected_sha);
    try std.testing.expectEqualSlices(u8, &expected_sha, &head.payload_sha256);
}

test "header rejects code_len + data_len u32 overflow when icon is present" {
    var icon: [appimg.Format.icon_bytes]u8 = @splat(0x5A);
    var bad = test_manifest;
    bad.icon = &icon;
    try std.testing.expectError(
        appimg.Error.OutOfRange,
        pack_mod.header(bad, 0x8000_0001, 0x8000_0001),
    );
}
