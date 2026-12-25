//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const dfu = @import("dfu_tool");

test "ECIES golden vector matches test_dfu_image_encrypt.py bit-for-bit" {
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

test "ROT1 sign -> encrypt -> decrypt -> verify round-trip and PEM codec" {
    const scalar = try dfu.dfu_encrypt.parseHex(32, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
    const pub65 = try dfu.dfu_encrypt.parseHex(
        65,
        "04b7296ad526c6b562b52d18430f3933bc7670958e34746decfcb223593f60aa" ++
            "136210bfbe6acf2de95fccb212a6c7b21c4a907214b8bae640ada13c57eda7108c",
    );
    const spki_pem = try dfu.pem.encodeSpkiPem(std.testing.allocator, &pub65);
    defer std.testing.allocator.free(spki_pem);
    try std.testing.expectEqualSlices(u8, &pub65, &(try dfu.pem.decodePubkey65(std.testing.allocator, spki_pem)));

    const sec1_pem = try dfu.pem.encodeSec1Pem(std.testing.allocator, &scalar);
    defer std.testing.allocator.free(sec1_pem);
    try std.testing.expectEqualSlices(u8, &scalar, &(try dfu.pem.decodePrivScalar32(std.testing.allocator, sec1_pem)));

    const body = "RA8D2 firmware slot body padded to 64 bytes for ROT1+R8EN test!!";
    const signed = try dfu.rot_sign.buildSignedImage(std.testing.allocator, scalar, body, 9, std.testing.io);
    defer std.testing.allocator.free(signed);
    try dfu.rot_sign.verifySignedImage(pub65, signed);

    const hex = try dfu.slot_stage.stageSlotHex(std.testing.allocator, signed, .a, 5, true, pub65, "00112233445566778899aabbccddeeff", std.testing.io);
    defer std.testing.allocator.free(hex);
    try std.testing.expect(std.mem.indexOf(u8, hex, ":020000040202F6") != null);
    try std.testing.expect(std.mem.indexOf(u8, hex, ":00000001FF") != null);
}

test "decryptBody rejects unsupported flags, ihex rejects address overflow, and stageSlotHex rejects empty payload" {
    const d_dev = try dfu.dfu_encrypt.parseHex(32, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
    const pub_dev = try dfu.dfu_encrypt.parseHex(
        65,
        "04b7296ad526c6b562b52d18430f3933bc7670958e34746decfcb223593f60aa" ++
            "136210bfbe6acf2de95fccb212a6c7b21c4a907214b8bae640ada13c57eda7108c",
    );
    const pt = "0123456789abcdef";
    const enc = try dfu.dfu_encrypt.encryptBody(std.testing.allocator, pt, pub_dev, null, .{}, std.testing.io);
    defer std.testing.allocator.free(enc.ciphertext);

    var bad_env = enc.envelope;
    std.mem.writeInt(u32, bad_env[8..12], 0x99, .little);
    try std.testing.expectError(
        error.UnsupportedFlags,
        dfu.dfu_encrypt.decryptBody(std.testing.allocator, enc.ciphertext, &bad_env, d_dev),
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
