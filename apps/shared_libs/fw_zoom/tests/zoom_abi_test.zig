// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host C-exported API tests for `src/zoom_exports.zig`.

const std = @import("std");
const abi_core = @import("abi");
const stubs = @import("zoom_stubs.zig");
const B = stubs.BookStubs(abi_core.book);
const D = stubs.DitherBlitStubs(abi_core.render);
const C = stubs.ChromeStubs(abi_core.zoom.Err);
const T = stubs.TileStubs(abi_core.tiles);
const TestSeams = struct {
    pub const bookSrcImage = B.bookSrcImage;
    pub const bookSrcImageRect = B.bookSrcImageRect;
    pub const tileCacheGet = T.tileCacheGet;
    pub const tileCachePut = T.tileCachePut;
    pub const tileCachePrefetchPan = T.tileCachePrefetchPan;
    pub const tileRectOfPixels = T.tileRectOfPixels;
    pub const ditherGray8ToGray4Tone = D.ditherGray8ToGray4Tone;
    pub const blitGray4Zoom = D.blitGray4Zoom;
    pub const gfxRect = C.gfxRect;
    pub const gfxTextOutFace = C.gfxTextOutFace;
};
const abi = abi_core.For(TestSeams);
const abi_ns = abi_core;

const Err = abi_ns.zoom.Err;
const View = abi_ns.zoom.View;
const Source = abi_ns.zoom.Source;
const Cfg = abi_ns.zoom.Cfg;
const Rect = abi_ns.zoom.Rect;
const Present = abi_ns.zoom.Present;
const Axis = abi_ns.zoom.Axis;

fn nullRead(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: [*]u8, out_stride: u32) callconv(.c) Err {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = out;
    _ = out_stride;
    return .ok;
}

test "abi exports carry the C guards" {
    var v = View{};
    try std.testing.expectEqual(Err.null_ptr, abi.viewOpen(null, null));
    var cfg = Cfg{ .src = .{ .read = nullRead, .width = 16, .height = 16 }, .dst = .{ .w = 8, .h = 8 } };
    var scratch: [16]u8 = undefined;
    cfg.scratch = .{ .row = scratch[0..].ptr, .strip = scratch[0..].ptr, .packed_buf = scratch[0..].ptr, .row_cap = 8, .strip_cap = 8, .packed_cap = 4 };
    try std.testing.expectEqual(Err.ok, abi.viewOpen(&v, &cfg));
    try std.testing.expect(abi.viewActive(&v));
    try std.testing.expectEqual(Err.ok, abi.viewClose(&v));
    try std.testing.expect(!abi.viewActive(&v));
    try std.testing.expectEqual(Err.null_ptr, abi.viewRebind(null, null, 0));
    try std.testing.expectEqual(Err.null_ptr, abi.viewInvalidate(null, 0));
    try std.testing.expectEqual(Err.null_ptr, abi.viewSetScale(null, 1, 0, 0, 0));
    try std.testing.expectEqual(Err.null_ptr, abi.viewPan(null, 0, 0, 0));
    try std.testing.expectEqual(Err.null_ptr, abi.viewPanDir(null, .none, 0));
    var win = Rect{};
    try std.testing.expectEqual(Err.null_ptr, abi.viewWindow(null, &win));
    try std.testing.expect(!abi.viewTick(null, 0));
    var pres = Present{};
    try std.testing.expectEqual(Err.null_ptr, abi.viewPresent(null, &pres));
}

test "priv_zoom_axis resolves one axis like the C did" {
    var ax = Axis{};
    abi.privAxis(0, 32, 4, 16, &ax);
    try std.testing.expectEqual(@as(i32, 0), ax.d0);
    try std.testing.expectEqual(@as(i32, 32), ax.d1);
    try std.testing.expectEqual(@as(u32, 0), ax.s0);
    try std.testing.expectEqual(@as(u32, 8), ax.count);
    abi.privAxis(100, 32, 2, 8, &ax);
    try std.testing.expectEqual(@as(i32, 0), ax.d0);
    try std.testing.expectEqual(@as(i32, 0), ax.d1);
    try std.testing.expectEqual(@as(u32, 0), ax.count);
}

test "zoom_mem and zoom_popup C ABI exports carry C guards and state" {
    const px = [_]u8{ 0x10, 0x20, 0x30, 0x40 };
    var ms = abi_ns.mem.MemSrc{};
    try std.testing.expectEqual(Err.ok, abi.memSrcInit(&ms, &px, 2, 2, 0));
    var src = Source{};
    try std.testing.expectEqual(Err.ok, abi.memSrcBind(&ms, &src));
    var out: [4]u8 = undefined;
    try std.testing.expectEqual(Err.ok, abi.memRead(&ms, 0, 0, 2, 2, &out, 2));
    try std.testing.expectEqual([4]u8{ 0x10, 0x20, 0x30, 0x40 }, out);

    var p = abi_ns.popup.Popup{};
    try std.testing.expect(!abi.popupActive(&p));
    try std.testing.expect(!abi.popupTick(&p, 0));
    try std.testing.expectEqual(abi_ns.popup.PopupZone.none, abi.popupZoneHit(&p, 0, 0));
    var scratch: [128]u8 = undefined;
    const cfg = abi_ns.popup.PopupCfg{
        .src = src,
        .scratch = .{ .row = &scratch, .row_cap = 64, .strip = &scratch, .strip_cap = 128, .packed_buf = &scratch, .packed_cap = 64 },
        .fb_w = 64,
        .fb_h = 64,
    };
    try std.testing.expectEqual(Err.ok, abi.popupOpen(&p, &cfg));
    try std.testing.expect(abi.popupActive(&p));
    var act: abi_ns.popup.PopupAction = .none;
    try std.testing.expectEqual(Err.ok, abi.popupTap(&p, 2, 2, 10, &act));
    try std.testing.expectEqual(abi_ns.popup.PopupAction.closed, act);
    try std.testing.expect(!abi.popupActive(&p));
}
