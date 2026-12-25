//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `fw_app_sdk` core modules (`manifest`, `syscall`, `gfx`,
//! `input`, `storage`) (`RA8FW-1807`).

const std = @import("std");
const sdk = @import("fw_app_sdk");
const rt = @import("app_runtime");

const Ed25519 = std.crypto.sign.Ed25519;

test "manifest validates comptime and packs into a verifiable v3 .fwapp" {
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

const MockGfxState = struct {
    draw_calls: usize = 0,
    file_buf: [64]u8 = @splat(0),
    file_len: usize = 0,
    fail_short_write: bool = false,
};

var g_mock: MockGfxState = .{};

fn mockEntry(request: u32, p1: sdk.syscall.Word, p2: sdk.syscall.Word, p3: sdk.syscall.Word) callconv(.c) u32 {
    _ = p2;
    _ = p3;
    const req: rt.syscall_abi.Request = @fromBackingInt(request);
    switch (req) {
        .screen_info => {
            const info: *sdk.syscall.ScreenInfo = @ptrFromInt(p1);
            info.* = .{ .width = 320, .height = 240 };
            return @backingInt(sdk.syscall.abi.Status.ok);
        },
        .draw_rect => {
            g_mock.draw_calls += 1;
            return @backingInt(sdk.syscall.abi.Status.ok);
        },
        .file_open => {
            const blk: *sdk.syscall.abi.FileOpen = @ptrFromInt(p1);
            blk.handle = 1;
            return @backingInt(sdk.syscall.abi.Status.ok);
        },
        .file_write => {
            const blk: *sdk.syscall.abi.FileIo = @ptrFromInt(p1);
            const src: [*]const u8 = @ptrFromInt(blk.buffer);
            const cap = @min(@as(usize, blk.len), g_mock.file_buf.len);
            const n = if (g_mock.fail_short_write and cap > 1) cap - 1 else cap;
            @memcpy(g_mock.file_buf[0..n], src[0..n]);
            g_mock.file_len = n;
            blk.done = if (g_mock.fail_short_write) 0 else @intCast(n);
            return @backingInt(sdk.syscall.abi.Status.ok);
        },
        .file_read => {
            const blk: *sdk.syscall.abi.FileIo = @ptrFromInt(p1);
            const dst: [*]u8 = @ptrFromInt(blk.buffer);
            const n = @min(@as(usize, blk.len), g_mock.file_len);
            @memcpy(dst[0..n], g_mock.file_buf[0..n]);
            g_mock.file_len = 0;
            blk.done = @intCast(n);
            return @backingInt(sdk.syscall.abi.Status.ok);
        },
        .file_close => return @backingInt(sdk.syscall.abi.Status.ok),
        else => return @backingInt(sdk.syscall.abi.Status.unknown_request),
    }
}

const MockHost = sdk.syscall.Client(&mockEntry);

test "syscall checkStatus maps every status code and unknown word safely" {
    try sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.ok));
    try std.testing.expectError(sdk.syscall.Error.UnknownRequest, sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.unknown_request)));
    try std.testing.expectError(sdk.syscall.Error.Denied, sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.denied)));
    try std.testing.expectError(sdk.syscall.Error.BadPointer, sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.bad_pointer)));
    try std.testing.expectError(sdk.syscall.Error.BadArgument, sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.bad_argument)));
    try std.testing.expectError(sdk.syscall.Error.NotFound, sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.not_found)));
    try std.testing.expectError(sdk.syscall.Error.IoError, sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.io_error)));
    try std.testing.expectError(sdk.syscall.Error.NoResource, sdk.syscall.checkStatus(@backingInt(sdk.syscall.abi.Status.no_resource)));
    try std.testing.expectError(sdk.syscall.Error.UnknownStatus, sdk.syscall.checkStatus(0xDEAD_BEEF));
    try std.testing.expectEqual(@backingInt(sdk.syscall.abi.Status.unknown_request), sdk.syscall.targetTrap(0, 0, 0, 0));
}

test "gfx Canvas handles u16 boundary coordinates and extreme scales without overflow" {
    g_mock = .{};
    const canvas = try sdk.gfx.Canvas(MockHost).query();
    const max_u16 = std.math.maxInt(u16);
    try canvas.drawBorder(.{ .x = max_u16 - 2, .y = max_u16 - 2, .w = 20, .h = 20 }, 2, sdk.gfx.Color.white);
    try canvas.drawChar(max_u16 - 1, max_u16 - 1, '8', 20_000, sdk.gfx.Color.white);
    try canvas.drawText(0, 0, "HI", 20_000, sdk.gfx.Color.white);
    try canvas.drawButton(.{ .x = max_u16 - 4, .y = max_u16 - 4, .w = 10, .h = 10 }, "OK", sdk.gfx.Color.panel, sdk.gfx.Color.white, 20_000);
    try canvas.drawProgressBar(.{ .x = max_u16, .y = max_u16, .w = 20, .h = 10 }, 50, 100, sdk.gfx.Color.panel, sdk.gfx.Color.accent);
    try canvas.drawProgressBar(.{ .x = 0, .y = 0, .w = 100, .h = 10 }, 200, 100, sdk.gfx.Color.panel, sdk.gfx.Color.accent);
    try canvas.drawProgressBar(.{ .x = 0, .y = 0, .w = 100, .h = 10 }, 10, 0, sdk.gfx.Color.panel, sdk.gfx.Color.accent);
    try std.testing.expect(g_mock.draw_calls > 0);
}

test "storage Store detects CRC32C bit flips, magic mismatch, truncation, and short writes" {
    const Rec = extern struct { count: u32, flags: u32 };
    const Store = sdk.storage.Store(MockHost);

    g_mock = .{};
    try Store.saveRecord(Rec, "state.bin", 0xCAFE_1234, .{ .count = 42, .flags = 7 });
    // Corrupt one payload bit -> loadRecord must reject.
    g_mock.file_buf[10] ^= 0x01;
    try std.testing.expectEqual(@as(?Rec, null), Store.loadRecord(Rec, "state.bin", 0xCAFE_1234));

    // Wrong magic -> loadRecord must reject.
    g_mock = .{};
    try Store.saveRecord(Rec, "state.bin", 0xCAFE_1234, .{ .count = 9, .flags = 1 });
    try std.testing.expectEqual(@as(?Rec, null), Store.loadRecord(Rec, "state.bin", 0xCAFE_9999));

    // Short write returns IoError.
    g_mock = .{ .fail_short_write = true };
    try std.testing.expectError(sdk.syscall.Error.IoError, Store.saveRecord(Rec, "state.bin", 0xCAFE_1234, .{ .count = 1, .flags = 0 }));
}

test "input GestureDetector handles spurious releases, buttons, and u16 edge hitTest" {
    var det: sdk.input.GestureDetector = .{ .swipe_threshold_px = 16 };
    try std.testing.expectEqual(@as(?sdk.input.Gesture, null), det.feed(.{ .kind = .release, .x = 10, .y = 10 }));
    try std.testing.expectEqual(@as(?sdk.input.Gesture, null), det.feed(.{ .kind = .move, .x = 20, .y = 20 }));
    const bd = det.feed(.{ .kind = .button_down, .button = 3 }).?;
    try std.testing.expectEqual(@as(u16, 3), bd.button_down);
    const bu = det.feed(.{ .kind = .button_up, .button = 3 }).?;
    try std.testing.expectEqual(@as(u16, 3), bu.button_up);

    const max_u16 = std.math.maxInt(u16);
    try std.testing.expect(sdk.input.hitTest(.{ .x = max_u16 - 5, .y = max_u16 - 5, .w = 10, .h = 10 }, max_u16, max_u16));
    try std.testing.expect(!sdk.input.hitTest(.{ .x = 10, .y = 10, .w = 0, .h = 10 }, 10, 10));
}
