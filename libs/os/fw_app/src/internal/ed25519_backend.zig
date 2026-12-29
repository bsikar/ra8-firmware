//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The production Ed25519 verify backend (RA8FW-291): the platform's real
//! supply of the `ra8_appimg_verify_fn` seam. The admission gate
//! (`appimg_verify.zig`) stays primitive-free on purpose, calling whatever
//! the verifier's `verify` member points at, and this file is what
//! production points that member at.
//!
//! Verify is the software Ed25519 in Zig's standard library, the same
//! primitive the packer signs with, so an image the signer produces is an
//! image the loader accepts. The pinned public key arrives with the verifier
//! from secure storage; the backend never reads anything but the signed runs
//! the gate passes it.

const std = @import("std");

const Ed25519 = std.crypto.sign.Ed25519;

/// The signed material as the implementation declares it (`ra8_appimg_msg_t`): the two
/// pointers, then the two lengths. The layout mirrors the unchanged C
/// header, held in pointer-width multiples the way the exported API asserts
/// its caller-owned structs.
pub const WireMsg = extern struct {
    head: ?[*]const u8 = null,
    tail: ?[*]const u8 = null,
    head_len: u32 = 0,
    tail_len: u32 = 0,
};

comptime {
    const word = @sizeOf(usize);
    std.debug.assert(@offsetOf(WireMsg, "tail") == word);
    std.debug.assert(@offsetOf(WireMsg, "head_len") == 2 * word);
    std.debug.assert(@offsetOf(WireMsg, "tail_len") == 2 * word + 4);
}

/// The `ra8_err_t` subset this backend answers with. Only `ok` is an
/// admission; the gate maps every other code to a refusal and keeps only
/// `not_supported` distinct, and a backend with a working primitive never
/// has that one.
pub const Code = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    not_supported = 0x107,
    validation_failed = 0x501,
    null_ptr = 0x504,
};

fn code(err: Code) u16 {
    return @backingInt(err);
}

/// The backend as the implementation links it: a `ra8_appimg_verify_fn` whose ctx,
/// two-run message, signature and pinned public key arrive as raw C
/// pointers.
///
/// Only `k_ra8_ok` admits. A signature that fails to verify is
/// `k_ra8_err_validation_failed`, and a key or signature whose encoding the
/// primitive rejects is `k_ra8_err_invalid_arg`; both are refusals to the
/// gate. A NULL argument is refused the same way.
pub fn verify(
    ctx: ?*anyopaque,
    msg: ?*const WireMsg,
    signature: ?[*]const u8,
    public_key: ?[*]const u8,
) u16 {
    _ = ctx;
    const wire = msg orelse return code(.null_ptr);
    const signature_bytes = signature orelse return code(.null_ptr);
    const key_bytes = public_key orelse return code(.null_ptr);
    const head = wire.head orelse return code(.null_ptr);
    const tail = wire.tail orelse return code(.null_ptr);

    const key = Ed25519.PublicKey.fromBytes(key_bytes[0..Ed25519.PublicKey.encoded_length].*) catch
        return code(.invalid_arg);
    var verifier = Ed25519.Signature.fromBytes(
        signature_bytes[0..Ed25519.Signature.encoded_length].*,
    ).verifier(key) catch return code(.invalid_arg);
    verifier.update(head[0..wire.head_len]);
    verifier.update(tail[0..wire.tail_len]);
    verifier.verify() catch return code(.validation_failed);
    return code(.ok);
}

/// Permanent `.fwapp`/`.rmod` Ed25519 verify C-ABI callback (`ra8_appimg_verify_fn`),
/// matching the TrustZone NSC veneer `ra8_nsc_appimg_ed25519_verify`.
pub fn ra8_appimg_ed25519_verify(
    ctx: ?*anyopaque,
    msg: ?*const WireMsg,
    signature: ?[*]const u8,
    public_key: ?[*]const u8,
) callconv(.c) u16 {
    return verify(ctx, msg, signature, public_key);
}

test "a packed image is admitted with the production backend, gate and C ABI alike" {
    if (@import("root") != @This()) return;
    const key_pair = try keyPair(0x24); // the bench seed
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    const public_key = key_pair.public_key.toBytes();
    const header = try gate.verify(productionBackend(&public_key, appimg.Capability.known), bytes);
    try std.testing.expectEqualStrings("com.ra8.verify", std.mem.sliceTo(&header.app_id, 0));

    const w = try makeWire(bytes);
    const c_verdict = backend_lib.ra8_appimg_ed25519_verify(null, &w.msg, w.sig, &public_key);
    try std.testing.expectEqual(@as(u16, 0), c_verdict);
}

const pack = @import("appimg_pack");
const backend_lib = @This();
const gate = pack.gate;
const appimg = gate.image;
const header_bytes = @sizeOf(appimg.Header);
const signature_len = appimg.Width.signature;

const test_code = [_]u8{ 0x00, 0xBF, 0x70, 0x47, 0x01, 0x02, 0x03, 0x04 };
const data = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD };

const manifest: pack.Manifest = .{
    .entry_offset = 4,
    .stack_size = 0x800,
    .capabilities = appimg.Capability.display,
    .app_id = "com.ra8.verify",
    .display_name = "Verify",
};

fn keyPair(fill: u8) !Ed25519.KeyPair {
    return Ed25519.KeyPair.generateDeterministic(@as([Ed25519.KeyPair.seed_length]u8, @splat(fill)));
}

fn signedImage(key_pair: Ed25519.KeyPair) ![]u8 {
    return pack.pack(std.testing.allocator, manifest, &test_code, &data, key_pair);
}

/// The production export behind the gate's fn pointer, the wiring a C caller
/// builds (`ra8_appimg_verifier_t.verify` -> `ra8_appimg_ed25519_verify`).
fn productionBackend(public_key: *const [gate.pubkey_bytes]u8, granted: u32) gate.Backend {
    return .{ .verify = &cVerdict, .public_key = public_key, .granted = granted };
}

fn cVerdict(
    ctx: ?*anyopaque,
    msg: gate.Message,
    signature: *const [signature_len]u8,
    public_key: *const [gate.pubkey_bytes]u8,
) gate.Verdict {
    const runs = backend_lib.WireMsg{
        .head = msg.head.ptr,
        .tail = msg.tail.ptr,
        .head_len = @intCast(msg.head.len),
        .tail_len = @intCast(msg.tail.len),
    };
    const verdict = backend_lib.ra8_appimg_ed25519_verify(ctx, &runs, signature, public_key);
    return switch (verdict) {
        0 => .good,
        else => .bad,
    };
}

/// The wire view of an already-parsed image, ready for a direct C ABI call.
fn makeWire(image: []const u8) !struct { msg: backend_lib.WireMsg, sig: [*]const u8 } {
    const header = try appimg.parse(image);
    const msg = try gate.signedMessage(header, image);
    const signature = image[appimg.Header.signature_offset..][0..signature_len];
    return .{
        .msg = .{
            .head = msg.head.ptr,
            .tail = msg.tail.ptr,
            .head_len = @intCast(msg.head.len),
            .tail_len = @intCast(msg.tail.len),
        },
        .sig = signature.ptr,
    };
}

test "a flipped payload byte is refused as a failed verify" {
    if (@import("root") != @This()) return;
    const key_pair = try keyPair(0x24);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    const last = bytes.len - 1;
    bytes[last] ^= 0x01;
    defer bytes[last] ^= 0x01;

    const public_key = key_pair.public_key.toBytes();
    try std.testing.expectError(
        error.BadSignature,
        gate.verify(productionBackend(&public_key, appimg.Capability.known), bytes),
    );

    const w = try makeWire(bytes);
    const c_verdict = backend_lib.ra8_appimg_ed25519_verify(null, &w.msg, w.sig, &public_key);
    try std.testing.expectEqual(@as(u16, 0x501), c_verdict);
}

test "an unsigned image is refused by the backend" {
    if (@import("root") != @This()) return;
    const key_pair = try keyPair(0x24);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);

    @memset(bytes[appimg.Header.signature_offset..][0..signature_len], 0);
    const public_key = key_pair.public_key.toBytes();

    const w = try makeWire(bytes);
    const c_verdict = backend_lib.ra8_appimg_ed25519_verify(null, &w.msg, w.sig, &public_key);
    try std.testing.expectEqual(@as(u16, 0x501), c_verdict);
}

test "a different pinned key refuses the same image" {
    if (@import("root") != @This()) return;
    const signer = try keyPair(0x24);
    const bytes = try signedImage(signer);
    defer std.testing.allocator.free(bytes);

    const stranger = try keyPair(0x42);
    const wrong_key = stranger.public_key.toBytes();

    const w = try makeWire(bytes);
    const c_verdict = backend_lib.ra8_appimg_ed25519_verify(null, &w.msg, w.sig, &wrong_key);
    try std.testing.expectEqual(@as(u16, 0x501), c_verdict);
}

test "NULL arguments are refused with null_ptr" {
    if (@import("root") != @This()) return;
    const key_pair = try keyPair(0x24);
    const bytes = try signedImage(key_pair);
    defer std.testing.allocator.free(bytes);
    const public_key = key_pair.public_key.toBytes();
    const signature = bytes[appimg.Header.signature_offset..][0..signature_len];

    const c_verdict = backend_lib.ra8_appimg_ed25519_verify(null, null, signature.ptr, &public_key);
    try std.testing.expectEqual(@as(u16, 0x504), c_verdict);
}
