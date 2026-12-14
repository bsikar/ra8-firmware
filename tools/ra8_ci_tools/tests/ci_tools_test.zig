//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ci_tools = @import("ra8_ci_tools");

test "dfu_enc_key builds and verifies 64-byte R8DK OTP record and ihex" {
    const alloc = std.testing.allocator;
    var scalar: [32]u8 = @splat(0x22);
    scalar[0] = 0x10;
    var pubkey: [65]u8 = @splat(0x44);
    pubkey[0] = 0x04;

    const rec = try ci_tools.dfu_enc_key.buildOtpRecord(&scalar, &pubkey, 9, false);
    const info = try ci_tools.dfu_enc_key.verifyOtpRecord(&rec, &pubkey);
    try std.testing.expectEqual(@as(u32, 9), info.key_id);
    try std.testing.expectEqual(@as(u32, ci_tools.dfu_enc_key.flag_ecies_p256), info.flags);

    var bad_rec = rec;
    bad_rec[60] ^= 0xff;
    try std.testing.expectError(error.CrcMismatch, ci_tools.dfu_enc_key.verifyOtpRecord(&bad_rec, null));

    const hex = try ci_tools.dfu_enc_key.renderIhex(alloc, &rec, ci_tools.dfu_enc_key.extra_mram_addr);
    defer alloc.free(hex);
    try std.testing.expect(std.mem.startsWith(u8, hex, ":0200000402E018\n"));
    try std.testing.expect(std.mem.endsWith(u8, hex, ":00000001FF\n"));
}

test "wifi_provision frames RA8NET1 packet and parses env lines" {
    const alloc = std.testing.allocator;
    const pkt = try ci_tools.wifi_provision.makePacket(alloc, "bench", "correct-horse", "");
    defer alloc.free(pkt);
    try std.testing.expectEqualStrings("RA8NET1:62656e6368:636f72726563742d686f727365::\n", pkt);

    const parsed = ci_tools.wifi_provision.parseEnvText("RA8_C6_WIFI_SSID=\"lab wifi\"\nRA8_C6_WIFI_PSK=secret\n");
    try std.testing.expectEqualStrings("lab wifi", parsed.ssid);
    try std.testing.expectEqualStrings("secret", parsed.psk);
}

test "rot_keystore patches s_rot_root_pubkey safely" {
    const alloc = std.testing.allocator;
    const hdr = "static const uint8_t s_rot_root_pubkey[32] = { 0xaa, 0xbb };\n";
    const src = "int x;\nstatic const uint8_t s_rot_root_pubkey[32] = { 0x00 };\nint y;\n";
    const out = try ci_tools.rot_keystore.patchPubkeyInText(alloc, src, hdr);
    defer alloc.free(out);
    try std.testing.expect(std.mem.indexOf(u8, out, "0xaa, 0xbb") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "int y;") != null);
}

test "ci_config computes collision-free artifact_key and validates paths" {
    const alloc = std.testing.allocator;
    const key = try ci_tools.ci_config.artifactKeyForCase(alloc, "examples/ek_ra8d2/hw_validated/hil/acmphs_compare");
    defer alloc.free(key);
    try std.testing.expectEqualStrings("examples--ek_ra8d2--hw_validated--hil--acmphs_compare-922c1593b650", key);
    try std.testing.expectError(error.InvalidCaseId, ci_tools.ci_config.validateCanonicalCaseId("blink"));
    try std.testing.expectError(error.InvalidCaseId, ci_tools.ci_config.validateCanonicalCaseId("../escape/a"));
}

test "dep_graph parses app.zon fields and lists cleanly" {
    const alloc = std.testing.allocator;
    const sample =
        \\.{
        \\    .name = "demo_app",
        \\    .board = "fpb_ra8e1",
        \\    .libs = .{ "ra8_box", "ra8_io" },
        \\}
    ;
    try std.testing.expectEqualStrings("demo_app", ci_tools.dep_graph.parseZonStringField(sample, "name").?);
    try std.testing.expectEqualStrings("fpb_ra8e1", ci_tools.dep_graph.parseZonStringField(sample, "board").?);
    const libs = try ci_tools.dep_graph.parseZonStringList(alloc, sample, "libs");
    defer alloc.free(libs);
    try std.testing.expectEqual(@as(usize, 2), libs.len);
    try std.testing.expectEqualStrings("ra8_box", libs[0]);
    try std.testing.expectEqualStrings("ra8_io", libs[1]);
}
