// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_app_ereader_shelf_comic.c`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");
const fix = @import("sh_comic_fixture");

const k_tsc_fb_w: u32 = 160;
const k_tsc_fb_h: u32 = 120;
const k_tsc_probe_bg: u32 = 0x202028;
const k_tsc_page_cap: usize = 8;
const k_tsc_name_cap: usize = 256;
const k_tsc_pagebuf: usize = 16 * 1024;
const k_tsc_arena: usize = 64 * 1024;
const k_tsc_fnv_offset: u32 = 2166136261;
const k_tsc_fnv_prime: u32 = 16777619;
const k_tsc_golden_crc: u32 = 0x733D076C;
const k_tsc_golden_w: i32 = 160;
const k_tsc_golden_h: i32 = 106;
const k_tsc_golden_page: u32 = 2;

var s_fb: [@as(usize, k_tsc_fb_h) * @as(usize, k_tsc_fb_w)]u16 = @splat(0);
var s_page_index: [k_tsc_page_cap]c.comic_page_t = @splat(std.mem.zeroes(c.comic_page_t));
var s_names: [k_tsc_name_cap]u8 = @splat(0);
var s_pagebuf: [k_tsc_pagebuf]u8 = @splat(0);
var s_decode_arena: [k_tsc_arena]u8 = @splat(0);

const TscSrc = struct {
    d: [*]const u8,
    n: usize,
};

fn tscRead(ctx: ?*anyopaque, off: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    const s: *const TscSrc = @ptrCast(@alignCast(ctx.?));
    if (off >= @as(u64, s.n)) {
        return 0;
    }
    const avail: u64 = @as(u64, s.n) - off;
    const k: usize = if (len > avail) @intCast(avail) else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    const start: usize = @intCast(off);
    @memcpy(dst[0..k], s.d[start..][0..k]);
    return k;
}

fn tscFnv() u32 {
    const p: [*]const u8 = @ptrCast(&s_fb);
    const fb_bytes: usize = @sizeOf(@TypeOf(s_fb));
    var h: u32 = k_tsc_fnv_offset;
    for (p[0..fb_bytes]) |byte| {
        h = (h ^ @as(u32, byte)) *% k_tsc_fnv_prime;
    }
    return h;
}

const ProbeResult = struct {
    pages: u32,
    w: i32,
    h: i32,
    crc: u32,
};

fn tscProbe(data: []const u8) !ProbeResult {
    var comic: c.comic_t = .{};
    var src: TscSrc = .{ .d = data.ptr, .n = data.len };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(
            &comic,
            tscRead,
            &src,
            @intCast(data.len),
            &s_page_index,
            k_tsc_page_cap,
            &s_names,
            k_tsc_name_cap,
        ),
    );
    const pages = c.comic_page_count(&comic);
    var got: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_page_read(&comic, 0, &s_pagebuf, s_pagebuf.len, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb, @intCast(k_tsc_fb_w), @intCast(k_tsc_fb_h), c.k_ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_tsc_probe_bg));
    var arena: c.ra8_img_arena_t = .{
        .base = &s_decode_arena,
        .cap = s_decode_arena.len,
        .offset = 0,
        .live = 0,
    };
    var w: i32 = 0;
    var h: i32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_decode_blit(
            &arena,
            &s_pagebuf,
            got,
            0,
            0,
            @intCast(k_tsc_fb_w),
            @intCast(k_tsc_fb_h),
            &w,
            &h,
        ),
    );
    const crc = tscFnv();
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
    return .{ .pages = pages, .w = w, .h = h, .crc = crc };
}

test "ereader_shelf comic: CBZ+CBR page-0 decode == 733D076C golden" {
    const z = try tscProbe(fix.k_comic_cbz[0..fix.k_comic_cbz_len]);
    try std.testing.expectEqual(k_tsc_golden_page, z.pages);
    try std.testing.expectEqual(k_tsc_golden_w, z.w);
    try std.testing.expectEqual(k_tsc_golden_h, z.h);
    try std.testing.expectEqual(k_tsc_golden_crc, z.crc);

    const r = try tscProbe(fix.k_comic_cbr[0..fix.k_comic_cbr_len]);
    try std.testing.expectEqual(k_tsc_golden_page, r.pages);
    try std.testing.expectEqual(k_tsc_golden_crc, r.crc);
    try std.testing.expectEqual(z.crc, r.crc); // CBZ and CBR share the page bytes
}

// ---- Mirrored comic-screen decision logic (hermetic; mirrors sh_comic.c) ---

fn mEdgeDir(x: i32, fb_w: i32, rtl: bool) i32 {
    const third = @divTrunc(fb_w, 3);
    var base: i32 = 0;
    if (x < third) {
        base = -1;
    } else if (x >= (fb_w - third)) {
        base = 1;
    }
    return if (rtl) -base else base;
}

fn mTurn(page: *u32, count: u32, dir: i32) bool {
    if (count == 0) {
        return false;
    }
    if (dir > 0 and (page.* + 1) < count) {
        page.* += 1;
        return true;
    }
    if (dir < 0 and page.* > 0) {
        page.* -= 1;
        return true;
    }
    return false;
}

fn mTapEdge(page: *u32, count: u32, x: i32, fb_w: i32, rtl: bool) bool {
    const d = mEdgeDir(x, fb_w, rtl);
    return d != 0 and mTurn(page, count, d);
}

fn mHasExt(name: []const u8, ext: []const u8) bool {
    return name.len > 4 and std.mem.eql(u8, name[name.len - 4 ..], ext);
}

test "sh_comic_edge_dir: RTL-mirrored edge zones + neutral centre" {
    const w: i32 = @as(i32, @intCast(k_tsc_fb_w)) * 8; // any width; third = w/3
    try std.testing.expectEqual(@as(i32, -1), mEdgeDir(0, w, false));
    try std.testing.expectEqual(@as(i32, 1), mEdgeDir(w - 1, w, false));
    try std.testing.expectEqual(@as(i32, 0), mEdgeDir(@divTrunc(w, 2), w, false));
    try std.testing.expectEqual(@as(i32, 1), mEdgeDir(0, w, true));
    try std.testing.expectEqual(@as(i32, -1), mEdgeDir(w - 1, w, true));
    try std.testing.expectEqual(@as(i32, 0), mEdgeDir(@divTrunc(w, 2), w, true)); // centre is neutral either way
}

test "sh_comic_turn: clamped one-page step, both decisions MC/DC" {
    var page: u32 = 0;
    try std.testing.expect(mTurn(&page, 2, 1)); // D1 true
    try std.testing.expectEqual(@as(u32, 1), page);
    page = 0;
    try std.testing.expect(!mTurn(&page, 2, 0)); // D1 dir false
    try std.testing.expectEqual(@as(u32, 0), page);
    page = 1;
    try std.testing.expect(!mTurn(&page, 2, 1)); // D1 bound false (last page)
    try std.testing.expectEqual(@as(u32, 1), page);

    page = 1;
    try std.testing.expect(mTurn(&page, 2, -1)); // D2 true
    try std.testing.expectEqual(@as(u32, 0), page);
    page = 1;
    try std.testing.expect(!mTurn(&page, 2, 0)); // D2 dir false
    try std.testing.expectEqual(@as(u32, 1), page);
    page = 0;
    try std.testing.expect(!mTurn(&page, 2, -1)); // D2 bound false (first page)
    try std.testing.expectEqual(@as(u32, 0), page);

    page = 0;
    try std.testing.expect(!mTurn(&page, 0, 1)); // empty archive: no-op
}

test "sh_comic_tap: edge tap turns iff it maps to a real move" {
    const w: i32 = @as(i32, @intCast(k_tsc_fb_w)) * 8;
    var page: u32 = 0;
    try std.testing.expect(mTapEdge(&page, 2, w - 1, w, false)); // both true
    try std.testing.expectEqual(@as(u32, 1), page);
    page = 0;
    try std.testing.expect(!mTapEdge(&page, 2, @divTrunc(w, 2), w, false)); // d==0 short-circuit
    try std.testing.expectEqual(@as(u32, 0), page);
    page = 1;
    try std.testing.expect(!mTapEdge(&page, 2, w - 1, w, false)); // turn false at end
    try std.testing.expectEqual(@as(u32, 1), page);
}

test "sh_sd classify: .CBZ/.CBR are comics, others are not" {
    try std.testing.expect(mHasExt("MANGA01.CBZ", ".CBZ")); // both true
    try std.testing.expect(!mHasExt(".CBZ", ".CBZ")); // n>4 false
    try std.testing.expect(!mHasExt("MANGA01.EPB", ".CBZ")); // tail false
    try std.testing.expect(mHasExt("VOL1.CBR", ".CBR"));
    try std.testing.expect(!mHasExt("BOOK01.RBK", ".CBZ"));
    try std.testing.expect(!mHasExt("BOOK01.RBK", ".CBR"));
}
