//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const dfu = @import("dfu_tool");

test "ECIES golden vector matches canonical R8EN interop vector bit-for-bit" {
    const d_dev = try dfu.dfu_encrypt.parseHex(32, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
    const pub_dev = try dfu.dfu_encrypt.parseHex(
        65,
        "04b7296ad526c6b562b52d18430f3933bc7670958e34746decfcb223593f60aa" ++
            "136210bfbe6acf2de95fccb212a6c7b21c4a907214b8bae640ada13c57eda7108c",
    );
    const d_ephem = try dfu.dfu_encrypt.parseHex(32, "c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721");
    const k_img = try dfu.dfu_encrypt.parseHex(16, "00112233445566778899aabbccddeeff");
    const nonce12 = try dfu.dfu_encrypt.parseHex(12, "a0a1a2a3a4a5a6a7a8a9aaab");
    const pt = try dfu.dfu_encrypt.parseHex(
        64,
        "05101b26313c47525d68737e89949faab5c0cbd6e1ecf7020d18232e39444f5a" ++
            "65707b86919ca7b2bdc8d3dee9f4ff0a15202b36414c57626d78838e99a4afba",
    );
    const want_ct = try dfu.dfu_encrypt.parseHex(
        64,
        "9df8ea74231a7f6e3c3a6258a0012502f7ce43571593a842eb71789501689724" ++
            "667cfe711ef37062b6a41bc17e97c9b4c41361c74fb80453325ea7b13718b234",
    );
    const want_env = try dfu.dfu_encrypt.parseHex(
        148,
        "4e453852010000000100000040000000" ++
            "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f" ++
            "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299" ++
            "000000" ++
            "a0a1a2a3a4a5a6a7a8a9aaab00000000" ++
            "a6208134896b18293178fe3b635df400" ++
            "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8",
    );

    const io = std.testing.io;
    const res = try dfu.dfu_encrypt.encryptBody(
        std.testing.allocator,
        &pt,
        pub_dev,
        null,
        .{ .k_img = k_img, .nonce12 = nonce12, .ephem_scalar = d_ephem },
        io,
    );
    defer std.testing.allocator.free(res.ciphertext);

    try std.testing.expectEqualSlices(u8, &want_ct, res.ciphertext);
    try std.testing.expectEqualSlices(u8, &want_env, &res.envelope);

    const dec = try dfu.dfu_encrypt.decryptBody(std.testing.allocator, res.ciphertext, &res.envelope, d_dev);
    defer std.testing.allocator.free(dec);
    try std.testing.expectEqualSlices(u8, &pt, dec);
}

test "ROT1 sign -> encryptSignedImage -> decryptSignedImage -> verify round-trip and PEM codec" {
    const scalar = try dfu.dfu_encrypt.parseHex(32, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
    const pub65 = try dfu.dfu_encrypt.parseHex(
        65,
        "04b7296ad526c6b562b52d18430f3933bc7670958e34746decfcb223593f60aa" ++
            "136210bfbe6acf2de95fccb212a6c7b21c4a907214b8bae640ada13c57eda7108c",
    );
    try std.testing.expectEqualSlices(u8, &pub65, &(try dfu.pem.derivePubkey65(scalar)));

    const spki_pem = try dfu.pem.encodeSpkiPem(std.testing.allocator, &pub65);
    defer std.testing.allocator.free(spki_pem);
    try std.testing.expectEqualSlices(u8, &pub65, &(try dfu.pem.decodePubkey65(std.testing.allocator, spki_pem)));

    const sec1_pem = try dfu.pem.encodeSec1Pem(std.testing.allocator, &scalar);
    defer std.testing.allocator.free(sec1_pem);
    try std.testing.expectEqualSlices(u8, &scalar, &(try dfu.pem.decodePrivScalar32(std.testing.allocator, sec1_pem)));

    // Reject private key PEM passed where public key is expected.
    try std.testing.expectError(error.PrivateKeyPassedAsPubkey, dfu.pem.decodePubkey65(std.testing.allocator, sec1_pem));

    // Pubkey Zig and C snippet formatting parity.
    const zig_snip = try dfu.pem.formatPubkeyZigSnippet(std.testing.allocator, &pub65);
    defer std.testing.allocator.free(zig_snip);
    try std.testing.expect(std.mem.indexOf(u8, zig_snip, "const root_public_key = [rot.Size.pubkey_bytes]u8{") != null);
    try std.testing.expect(std.mem.indexOf(u8, zig_snip, "0x04, 0xB7, 0x29") != null);

    const c_snip = try dfu.pem.formatPubkeyCHeader(std.testing.allocator, &pub65);
    defer std.testing.allocator.free(c_snip);
    try std.testing.expect(std.mem.indexOf(u8, c_snip, "static const uint8_t s_rot_root_pubkey[k_ra8_rot_pubkey_bytes] = {") != null);
    try std.testing.expect(std.mem.indexOf(u8, c_snip, "0x04U, 0xB7U, 0x29U") != null);

    const body = "RA8D2 firmware slot body padded to 64 bytes for ROT1+R8EN test!!";
    const signed = try dfu.rot_sign.buildSignedImage(std.testing.allocator, scalar, body, 9, std.testing.io);
    defer std.testing.allocator.free(signed);

    const vinfo = try dfu.rot_sign.verifySignedImage(pub65, signed);
    try std.testing.expectEqual(@as(u32, 9), vinfo.img_version);
    try std.testing.expectEqual(@as(u32, body.len), vinfo.body_len);

    // Forged img_version MUST invalidate ECDSA signature (version-bound material).
    const forged_ver = try std.testing.allocator.dupe(u8, signed);
    defer std.testing.allocator.free(forged_ver);
    std.mem.writeInt(u32, forged_ver[body.len + 8 ..][0..4], 99, .little);
    try std.testing.expectError(error.SignatureVerificationFailed, dfu.rot_sign.verifySignedImage(pub65, forged_ver));

    // Tampered body MUST fail digest check.
    const tampered_body = try std.testing.allocator.dupe(u8, signed);
    defer std.testing.allocator.free(tampered_body);
    tampered_body[0] ^= 0x01;
    try std.testing.expectError(error.DigestMismatch, dfu.rot_sign.verifySignedImage(pub65, tampered_body));

    // Deterministic --enc-seed signed encrypt + decryptSignedImage round-trip.
    const seed = try dfu.dfu_encrypt.parseSeedHex(std.testing.allocator, "0x00112233445566778899aabbccddeeff");
    defer std.testing.allocator.free(seed);
    const enc1 = try dfu.dfu_encrypt.encryptSignedImage(std.testing.allocator, signed, pub65, seed, std.testing.io);
    defer std.testing.allocator.free(enc1);
    const enc2 = try dfu.dfu_encrypt.encryptSignedImage(std.testing.allocator, signed, pub65, seed, std.testing.io);
    defer std.testing.allocator.free(enc2);
    try std.testing.expectEqualSlices(u8, enc1, enc2);

    const dec = try dfu.dfu_encrypt.decryptSignedImage(std.testing.allocator, enc1, scalar, pub65);
    defer std.testing.allocator.free(dec);
    try std.testing.expectEqualSlices(u8, signed, dec);

    // Tampered ciphertext MUST fail ROT1 verification during decryptSignedImage.
    const tampered_ct = try std.testing.allocator.dupe(u8, enc1);
    defer std.testing.allocator.free(tampered_ct);
    tampered_ct[4] ^= 0x80;
    try std.testing.expectError(error.DigestMismatch, dfu.dfu_encrypt.decryptSignedImage(std.testing.allocator, tampered_ct, scalar, pub65));

    const hex = try dfu.slot_stage.stageSlotHex(std.testing.allocator, signed, .a, 5, true, pub65, seed, std.testing.io);
    defer std.testing.allocator.free(hex);
    try std.testing.expect(std.mem.indexOf(u8, hex, ":020000040202F6") != null);
    try std.testing.expect(std.mem.indexOf(u8, hex, ":00000001FF") != null);
}

test "decryptBody rejects unsupported flags, non-zero reserved/counter, bad MAC, and wrong key" {
    const d_dev = try dfu.dfu_encrypt.parseHex(32, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
    const pub_dev = try dfu.dfu_encrypt.parseHex(
        65,
        "04b7296ad526c6b562b52d18430f3933bc7670958e34746decfcb223593f60aa" ++
            "136210bfbe6acf2de95fccb212a6c7b21c4a907214b8bae640ada13c57eda7108c",
    );
    const pt = "0123456789abcdef";
    const enc = try dfu.dfu_encrypt.encryptBody(std.testing.allocator, pt, pub_dev, null, .{}, std.testing.io);
    defer std.testing.allocator.free(enc.ciphertext);

    var bad_flags = enc.envelope;
    std.mem.writeInt(u32, bad_flags[8..12], 0x99, .little);
    try std.testing.expectError(
        error.UnsupportedFlags,
        dfu.dfu_encrypt.decryptBody(std.testing.allocator, enc.ciphertext, &bad_flags, d_dev),
    );

    var bad_reserved = enc.envelope;
    bad_reserved[81] = 0x01;
    try std.testing.expectError(
        error.NonZeroReserved,
        dfu.dfu_encrypt.decryptBody(std.testing.allocator, enc.ciphertext, &bad_reserved, d_dev),
    );

    var bad_counter = enc.envelope;
    bad_counter[99] = 0x01;
    try std.testing.expectError(
        error.NonZeroCounter,
        dfu.dfu_encrypt.decryptBody(std.testing.allocator, enc.ciphertext, &bad_counter, d_dev),
    );

    var bad_mac = enc.envelope;
    bad_mac[147] ^= 0x01;
    try std.testing.expectError(
        error.MacMismatch,
        dfu.dfu_encrypt.decryptBody(std.testing.allocator, enc.ciphertext, &bad_mac, d_dev),
    );

    var wrong_key = d_dev;
    wrong_key[31] ^= 0x01;
    try std.testing.expectError(
        error.MacMismatch,
        dfu.dfu_encrypt.decryptBody(std.testing.allocator, enc.ciphertext, &enc.envelope, wrong_key),
    );

    var hex_out: std.ArrayList(u8) = .empty;
    defer hex_out.deinit(std.testing.allocator);
    try std.testing.expectError(
        error.AddressOverflow,
        dfu.ihex.appendDataBlock(std.testing.allocator, &hex_out, "abcd", 0xFFFF_FFFE),
    );

    try std.testing.expectError(
        error.EmptyPayload,
        dfu.slot_stage.stageSlotHex(std.testing.allocator, "", .a, 1, false, null, null, std.testing.io),
    );
}

test "readNsRotBodyLen parses NSR1 at offset 0x40 and rejects bad magic" {
    var img: [0x50]u8 = @splat(0);
    std.mem.writeInt(u32, img[0x40..0x44], dfu.slot_stage.ns_rot_header_magic, .little);
    std.mem.writeInt(u32, img[0x44..0x48], 0x00074000, .little);
    try std.testing.expectEqual(@as(u32, 0x00074000), try dfu.slot_stage.readNsRotBodyLen(&img));

    std.mem.writeInt(u32, img[0x40..0x44], 0xDEADBEEF, .little);
    try std.testing.expectError(error.MissingNsRotHeader, dfu.slot_stage.readNsRotBodyLen(&img));
}
