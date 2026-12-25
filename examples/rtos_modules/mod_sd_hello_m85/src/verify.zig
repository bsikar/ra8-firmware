//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The signature half of mod_sd_hello_m85 (RA8FW-830): admit an .fwapp
//! through fw_app's admission gate (appimg_verify.verify: container, grant,
//! then signature) with the production Ed25519 backend (RA8FW-291): the same
//! `ra8_appimg_ed25519_verify` export silicon will run, built into this
//! example instead of an inline copy of the crypto. The pinned key is the one
//! the `.ra8_nsc_appimg_pubkey` Secure-flash section carries
//! (ra8_nsc_appimg_pubkey, RA8FW-291), whose shipped default derives from
//! libs/os/fw_app/tools/test_key.zig's seed, so only images
//! `zig build mod-hello-m33` signs pass.
const std = @import("std");

const root = @import("root");
const appimg_verify = @import("appimg_verify");
const production = @import("ed25519_backend");

const pinned_pubkey = @import("ra8_nsc_appimg_pubkey");

/// The pinned Ed25519 public key: the `.ra8_nsc_appimg_pubkey` Secure-flash
/// section, read secure-side (RA8FW-291). Provisioning replaces the key by
/// rewriting that section.
pub const public_key = pinned_pubkey.pinned();
/// Capability bits this host grants: none; mod_hello_m33 asks for none.
pub const granted: u32 = 0;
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

/// True when the root module targets a TrustZone Non-Secure image linking
/// the Secure Gateway import veneer (`ra8_nsc_appimg_ed25519_verify`).
pub const trustzone_nsc_active: bool =
    @hasDecl(root, "trustzone_nsc_active") and root.trustzone_nsc_active;

/// C ABI entry signature shared by `ra8_appimg_ed25519_verify` (single-image)
/// and `ra8_nsc_appimg_ed25519_verify` (Non-Secure Callable SG veneer).
pub const VerifyEntry = *const fn (
    ?*anyopaque,
    ?*const production.WireMsg,
    ?[*]const u8,
    ?[*]const u8,
) callconv(.c) u16;

extern fn ra8_nsc_appimg_ed25519_verify(
    ctx: ?*anyopaque,
    msg: ?*const production.WireMsg,
    signature: ?[*]const u8,
    key: ?[*]const u8,
) callconv(.c) u16;

/// Selected verification gateway: crosses the Secure Gateway NSC veneer when
/// `trustzone_nsc_active` is enabled, or calls `ra8_appimg_ed25519_verify`
/// directly in single-image builds.
pub const active_entry: VerifyEntry = if (trustzone_nsc_active)
    &ra8_nsc_appimg_ed25519_verify
else
    &production.ra8_appimg_ed25519_verify;

/// Invoke `entry` with the WireMsg mirror of `ra8_appimg_msg_t` and translate
/// its `ra8_err_t` return code to an admission gate verdict.
pub fn callEntry(
    entry: VerifyEntry,
    msg: appimg_verify.Message,
    signature: *const [64]u8, // Ed25519 raw R||S, appimg.Width.signature
    key: *const [appimg_verify.pubkey_bytes]u8,
) appimg_verify.Verdict {
    const wire = production.WireMsg{
        .head = msg.head.ptr,
        .tail = msg.tail.ptr,
        .head_len = @intCast(msg.head.len),
        .tail_len = @intCast(msg.tail.len),
    };
    return switch (entry(null, &wire, signature, key)) {
        @backingInt(production.Code.ok) => .good,
        @backingInt(production.Code.not_supported) => .unsupported,
        else => .bad,
    };
}

/// Admission runs the active backend (`ra8_nsc_appimg_ed25519_verify` when
/// TrustZone NSC is active, else `ra8_appimg_ed25519_verify`), and only `ok`
/// admits. `not_supported` passes through verbatim; every other code is `.bad`.
fn ed25519(
    ctx: ?*anyopaque,
    msg: appimg_verify.Message,
    signature: *const [64]u8,
    key: *const [appimg_verify.pubkey_bytes]u8,
) appimg_verify.Verdict {
    _ = ctx;
    return callEntry(active_entry, msg, signature, key);
}

/// Fail-closed accessor for the active Ed25519 verification key.
/// Returns `null` in production builds unless a non-test key is configured.
pub fn configuredPublicKey() ?*const [appimg_verify.pubkey_bytes]u8 {
    return pinned_pubkey.activeKey();
}

fn activeBackend() ?appimg_verify.Backend {
    const key = configuredPublicKey() orelse return null;
    return .{ .verify = &ed25519, .public_key = key, .granted = granted };
}

/// True when `bytes` is an .fwapp signed by a configured non-blank key whose
/// capabilities fit `granted`. Fails closed when no key is configured.
pub fn admitted(bytes: []const u8) bool {
    const backend = activeBackend() orelse return false;
    _ = appimg_verify.verify(backend, bytes) catch return false;
    return true;
}

/// True when the gate refuses `bytes` with an all-zero (unsigned) signature
/// before invoking the crypto backend. The signature field is restored before
/// returning, so an admitted image stays admitted (RA8FW-291).
pub fn refusesUnsigned(bytes: []u8) bool {
    const backend = activeBackend() orelse return false;
    const header = appimg_verify.image.parse(bytes) catch return false;
    const sig_off = header.signatureOffset();
    const sig_len = appimg_verify.image.Width.signature;
    if (bytes.len < sig_off + sig_len) return false;
    var saved: [sig_len]u8 = undefined;
    @memcpy(&saved, bytes[sig_off..][0..sig_len]);
    defer @memcpy(bytes[sig_off..][0..sig_len], &saved);
    @memset(bytes[sig_off..][0..sig_len], 0);
    _ = appimg_verify.verify(backend, bytes) catch |err| {
        return err == appimg_verify.image.Error.Validation;
    };
    return false;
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
