//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Admission gate half of mod_touch_led_m85 (RA8FW-1262): verifies the
//! signed `.fwapp` against the pinned Ed25519 test key under `display | led`,
//! proves the gate refuses withholding `led`, and proves tamper refusal
//! before loading.

const std = @import("std");
const appimg_verify = @import("app_resident").verify;
const pinned_pubkey = @import("ra8_nsc_appimg_pubkey");

const Ed25519 = std.crypto.sign.Ed25519;

/// Policy-gated Ed25519 verification key (fails closed in prod unless configured).
pub const public_key = pinned_pubkey.pinned();

pub const cap_display: u32 = 0x1;
pub const cap_led: u32 = 0x8;
/// Host grant for this demo: display + LED access only (no storage/network).
pub const granted: u32 = cap_display | cap_led;
pub const header_bytes: usize = 168;

/// Dynamic header size based on format version: 160 for v1, 168 for v2.
pub fn headerBytes(bytes: []const u8) usize {
    if (bytes.len >= 8) {
        const version = std.mem.readInt(u32, bytes[4..8], .little);
        if (version == 1) return 160;
        if (version == 2) return 168;
    }
    return header_bytes;
}

fn ed25519(
    ctx: ?*anyopaque,
    msg: appimg_verify.Message,
    signature: *const [Ed25519.Signature.encoded_length]u8,
    key: *const [appimg_verify.pubkey_bytes]u8,
) appimg_verify.Verdict {
    _ = ctx;
    const sig = Ed25519.Signature.fromBytes(signature.*);
    const pk = Ed25519.PublicKey.fromBytes(key.*) catch return .bad;
    var v = sig.verifier(pk) catch return .bad;
    v.update(msg.head);
    v.update(msg.tail);
    v.verify() catch return .bad;
    return .good;
}

/// Fail-closed accessor for the active Ed25519 verification key.
pub fn configuredPublicKey() ?*const [appimg_verify.pubkey_bytes]u8 {
    return pinned_pubkey.activeKey();
}

/// True when `bytes` is an `.fwapp` signed by a configured non-blank key whose
/// capabilities fit `granted` (`display | led`). Fails closed when unconfigured.
pub fn admitted(bytes: []const u8) bool {
    const key = configuredPublicKey() orelse return false;
    const full_backend = appimg_verify.Backend{
        .verify = &ed25519,
        .public_key = key,
        .granted = granted,
    };
    _ = appimg_verify.verify(full_backend, bytes) catch return false;
    return true;
}

/// True when the admission gate refuses `bytes` if `led` is withheld.
pub fn refusesWithoutLed(bytes: []const u8) bool {
    const key = configuredPublicKey() orelse return false;
    const display_only_backend = appimg_verify.Backend{
        .verify = &ed25519,
        .public_key = key,
        .granted = cap_display,
    };
    _ = appimg_verify.verify(display_only_backend, bytes) catch |err| {
        return err == appimg_verify.Error.AccessDenied;
    };
    return false;
}

/// True when the gate refuses `bytes` with its last payload byte flipped.
pub fn refusesTamper(bytes: []u8) bool {
    const hdr_len = headerBytes(bytes);
    if (bytes.len <= hdr_len) return false;
    const last = bytes.len - 1;
    bytes[last] ^= 0x01;
    defer bytes[last] ^= 0x01;
    return !admitted(bytes);
}

pub const Manifest = struct {
    app_id: []const u8,
    capabilities: u32,
};

pub fn manifest(bytes: []const u8) ?Manifest {
    const hdr_len = headerBytes(bytes);
    if (bytes.len < hdr_len) return null;
    const capabilities = std.mem.readInt(u32, bytes[7 * @sizeOf(u32) ..][0..4], .little);
    const field = bytes[8 * @sizeOf(u32) ..][0..32];
    const end = std.mem.indexOfScalar(u8, field, 0) orelse field.len;
    if (end == 0) return null;
    return .{ .app_id = field[0..end], .capabilities = capabilities };
}
