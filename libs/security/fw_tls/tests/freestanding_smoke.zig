//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 compilation gate: forces semantic analysis & codegen
//! of every major subsystem (RSIP hybrid crypto, KeyVault, X.509 verifier,
//! TLS 1.3 Client) under `thumb-freestanding-eabihf` with zero heap/OS usage.

const tls = @import("fw_tls");

// Freestanding Cortex-M85 `addObject` codegen root (not linked into firmware).
export fn fw_tls_freestanding_probe(
    tr: *tls.client.Ra8TlsCTransport,
    store: *const tls.x509_verify.TrustStore,
    now_unix: i64,
    out_buf: [*]u8,
    out_len: usize,
) i32 {
    var rng = tls.crypto.DeterministicRng.init(@splat(0x42));
    var prov = tls.rsip_backend.RsipHybridProvider.init(.{}, &rng, .{ .allow_software_fallback = true });

    var vault: tls.rsip_backend.KeyVault = .{};
    defer vault.zeroizeAll();
    const aes_key: [16]u8 = @splat(0x11);
    const kh = vault.importKey(.aes_128, tls.rsip_backend.KeyVault.Usage.encrypt, &aes_key) catch return -1;
    var ct: [4]u8 = undefined;
    var tag: [16]u8 = undefined;
    vault.aeadEncrypt(&prov, kh, @splat(0), "", "ra8!", &ct, &tag) catch return -2;

    var client: tls.client.TlsClient(tls.rsip_backend.RsipHybridProvider, .{}) = undefined;
    client.initInPlace(&prov, .{
        .server_name = "ota.example.com",
        .verify_mode = .required,
        .trust_store = store,
        .now_unix = now_unix,
    });
    defer client.deinit();

    client.handshake(tr.asTransport()) catch return -3;
    _ = client.send(tr.asTransport(), "PING") catch return -4;
    const n = client.recv(tr.asTransport(), out_buf[0..out_len]) catch return -5;
    client.close(tr.asTransport()) catch {};
    return @intCast(n);
}
