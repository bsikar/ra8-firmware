//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The signature half of mod_sd_tour_m85 (RA8FW-1023): admit the .fwapp
//! through fw_app's admission gate (appimg_verify.verify: container, grant,
//! then signature) with a software Ed25519 backend and the pinned test
//! public key, then read its manifest so the resident image knows whose
//! calls it is serving. The key is the one libs/os/fw_app/tools/test_key.zig's
//! seed derives, so only images `zig build mod-tour-m33` signs pass.

const std = @import("std");
const appimg_verify = @import("app_resident").verify;
const pinned_pubkey = @import("ra8_nsc_appimg_pubkey");

const Ed25519 = std.crypto.sign.Ed25519;

/// Policy-gated Ed25519 verification key (fails closed in prod unless configured).
pub const public_key = pinned_pubkey.pinned();
/// Capability bits this host grants: display and storage, the ones the tour
/// module's manifest asks for (appimg.zig: display 0x1, storage 0x2).
pub const granted: u32 = 0x1 | 0x2;
/// sizeof(appimg.Header): the module payload starts here.
pub const header_bytes = 168;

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

/// True when `bytes` is an .fwapp signed by a configured non-blank key whose
/// capabilities fit `granted`. Fails closed when no key is configured.
pub fn admitted(bytes: []const u8) bool {
    const key = configuredPublicKey() orelse return false;
    const backend = appimg_verify.Backend{ .verify = &ed25519, .public_key = key, .granted = granted };
    _ = appimg_verify.verify(backend, bytes) catch return false;
    return true;
}

/// True when the gate refuses `bytes` with its last payload byte flipped.
/// The byte is restored before returning, so an admitted image stays
/// admitted (RA8FW-831).
pub fn refusesTamper(bytes: []u8) bool {
    const hdr_len = headerBytes(bytes);
    if (bytes.len <= hdr_len) return false;
    const last = bytes.len - 1;
    bytes[last] ^= 0x01;
    defer bytes[last] ^= 0x01;
    return !admitted(bytes);
}

/// What the app needs from the manifest: the app id and the capabilities
/// the header declares.
pub const Manifest = struct {
    app_id: []const u8,
    capabilities: u32,
};

/// Reads the manifest out of the admitted image's fixed-width header
/// (appimg.Header: eight u32 words, then app_id 32, display_name 32,
/// signature 64).
pub fn manifest(bytes: []const u8) ?Manifest {
    const hdr_len = headerBytes(bytes);
    if (bytes.len < hdr_len) return null;
    const capabilities = std.mem.readInt(u32, bytes[7 * @sizeOf(u32) ..][0..4], .little);
    const field = bytes[8 * @sizeOf(u32) ..][0..32];
    const end = std.mem.indexOfScalar(u8, field, 0) orelse field.len;
    if (end == 0) return null;
    return .{ .app_id = field[0..end], .capabilities = capabilities };
}
