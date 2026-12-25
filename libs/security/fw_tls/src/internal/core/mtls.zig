//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1721: Freestanding TLS 1.3 mutual authentication (mTLS) client identity
//! and PSA / RSIP key-binding signer abstraction. Zero heap allocation.

const c = @import("crypto.zig");
const hs = @import("handshake.zig");
const rsip = @import("rsip_backend.zig");
const x509 = @import("x509.zig");

/// Opaque hardware/PSA key-binding callback used to sign RFC 8446 §4.4.3
/// CertificateVerify payloads without exporting raw private key material.
pub const PsaRsipSignFn = *const fn (
    ctx: ?*anyopaque,
    key_id: u32,
    scheme: hs.SignatureScheme,
    msg: []const u8,
    out_sig: []u8,
) c.CryptoError!usize;

pub const PsaRsipKeyBinding = struct {
    ctx: ?*anyopaque = null,
    key_id: u32,
    scheme: hs.SignatureScheme,
    sign_fn: PsaRsipSignFn,
};

pub const KeyVaultBinding = struct {
    vault: *const rsip.KeyVault,
    handle: u8,
    scheme: hs.SignatureScheme,
};

/// Client CertificateVerify signer supporting raw software keys, bounded static
/// `KeyVault` handles, and external PSA / RSIP-E50D wrapped key callbacks.
pub const ClientSigner = union(enum) {
    ed25519: [32]u8,
    ecdsa_p256: [32]u8,
    key_vault: KeyVaultBinding,
    psa_rsip: PsaRsipKeyBinding,

    pub fn scheme(self: ClientSigner) hs.SignatureScheme {
        return switch (self) {
            .ed25519 => .ed25519,
            .ecdsa_p256 => .ecdsa_secp256r1_sha256,
            .key_vault => |kv| kv.scheme,
            .psa_rsip => |pb| pb.scheme,
        };
    }

    pub fn sign(self: ClientSigner, provider: anytype, msg: []const u8, out_buf: *[72]u8) c.CryptoError![]u8 {
        switch (self) {
            .ed25519 => |seed| {
                var sig: [64]u8 = undefined;
                try provider.ed25519Sign(seed, msg, &sig);
                @memcpy(out_buf[0..64], &sig);
                return out_buf[0..64];
            },
            .ecdsa_p256 => |sk| return provider.ecdsaP256SignDer(sk, msg, out_buf),
            .key_vault => |kv| switch (kv.scheme) {
                .ed25519 => {
                    var sig: [64]u8 = undefined;
                    try kv.vault.signMessageEd25519(provider, kv.handle, msg, &sig);
                    @memcpy(out_buf[0..64], &sig);
                    return out_buf[0..64];
                },
                .ecdsa_secp256r1_sha256 => return kv.vault.signMessageP256Der(provider, kv.handle, msg, out_buf),
                else => return c.CryptoError.NotSupported,
            },
            .psa_rsip => |pb| {
                const n = try pb.sign_fn(pb.ctx, pb.key_id, pb.scheme, msg, out_buf);
                if (n == 0 or n > out_buf.len) return c.CryptoError.InvalidSignature;
                return out_buf[0..n];
            },
        }
    }
};

/// Client certificate chain + key-bound signer for TLS 1.3 mTLS.
pub const ClientIdentity = struct {
    cert_chain_ders: []const []const u8,
    signer: ClientSigner,
};

/// Verifies an RFC 8446 §4.4.3 CertificateVerify signature against a peer's X.509 public key.
pub fn verifyPeerCertVerify(
    provider: anytype,
    pubkey: x509.PublicKey,
    cv: hs.ParsedCertificateVerify,
    input: []const u8,
) bool {
    switch (cv.scheme) {
        .ed25519 => {
            const ed_pk = switch (pubkey) {
                .ed25519 => |k| k,
                else => return false,
            };
            if (cv.signature.len != 64) return false;
            provider.ed25519Verify(ed_pk, input, cv.signature[0..64].*) catch return false;
            return true;
        },
        .ecdsa_secp256r1_sha256 => {
            const p256_pk = switch (pubkey) {
                .ecdsa_p256 => |k| k,
                else => return false,
            };
            provider.ecdsaP256VerifyDer(&p256_pk, input, cv.signature) catch return false;
            return true;
        },
        else => return false,
    }
}
