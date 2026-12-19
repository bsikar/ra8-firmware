//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `fw_app_sdk` core modules (`manifest`, `syscall`, `gfx`,
//! `input`, `storage`) (`RA8FW-1807`).

const std = @import("std");
const sdk = @import("fw_app_sdk");
const rt = @import("app_runtime");

const Ed25519 = std.crypto.sign.Ed25519;

test "manifest validates comptime and packs into a verifiable v3 .ra8app" {
    const m = sdk.apps.calculator.manifest;
    const seed: [32]u8 = @splat(0x71);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();

    const code: [64]u8 = @splat(0x47);
    var buf: [512]u8 = undefined;
    const img = try rt.package_v3.packInto(&buf, m.toPackSpec(0, 256), &code, &.{}, null, kp);

    const parsed = try rt.package_v3.verify(.{
        .public_key = &pubkey,
        .granted_caps = rt.package_v3.CapMask.display,
    }, img);
    try std.testing.expectEqualStrings("com.ra8.sdk.calculator", parsed.appIdSlice());
    try std.testing.expectEqualStrings("Calculator", parsed.displayNameSlice());
}

test "gesture detector distinguishes taps from cardinal swipes and hitTest bounds" {
    var det: sdk.input.GestureDetector = .{ .swipe_threshold_px = 20 };

    // Tap (short movement)
    try std.testing.expectEqual(@as(?sdk.input.Gesture, null), det.feed(.{ .kind = .press, .x = 50, .y = 60 }));
    try std.testing.expectEqual(@as(?sdk.input.Gesture, null), det.feed(.{ .kind = .move, .x = 54, .y = 62 }));
    const tap = det.feed(.{ .kind = .release, .x = 55, .y = 63 }).?;
    try std.testing.expectEqual(@as(u16, 55), tap.tap.x);
    try std.testing.expectEqual(@as(u16, 63), tap.tap.y);

    // Horizontal swipe right
    _ = det.feed(.{ .kind = .press, .x = 10, .y = 50 });
    const sr = det.feed(.{ .kind = .release, .x = 80, .y = 55 }).?;
    try std.testing.expectEqual(sdk.input.Direction.right, sr.swipe);

    // Vertical swipe up
    _ = det.feed(.{ .kind = .press, .x = 100, .y = 120 });
    const su = det.feed(.{ .kind = .release, .x = 95, .y = 60 }).?;
    try std.testing.expectEqual(sdk.input.Direction.up, su.swipe);

    // Hit test
    const r: sdk.syscall.Rect = .{ .x = 10, .y = 20, .w = 30, .h = 40 };
    try std.testing.expect(sdk.input.hitTest(r, 10, 20));
    try std.testing.expect(sdk.input.hitTest(r, 39, 59));
    try std.testing.expect(!sdk.input.hitTest(r, 40, 20));
    try std.testing.expect(!sdk.input.hitTest(r, 10, 60));
}
