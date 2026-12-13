// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! End-to-end: font stored on a FAT volume -> read via `ra8_fs` -> rendered
//! through the heap-free reflow pipeline (`test_ra8_fs_font_reflow.c` port).

const std = @import("std");
const c = @import("c");

const k_bpb_off_bytes_per_sec: u32 = 11;
const k_bpb_off_sec_per_clus: u32 = 13;
const k_bpb_off_rsvd_sec_cnt: u32 = 14;
const k_bpb_off_root_ent_cnt: u32 = 17;
const k_bpb_off_tot_sec16: u32 = 19;
const k_bpb_off_secperfat: u32 = 22;
const k_byte_mask: u16 = 0xFF;

const k_disk_block_size: u32 = 512;
const k_disk_blocks_fat16: u32 = 8 * 1024;
const k_bpb_sig_off_a: u32 = 510;
const k_bpb_sig_off_b: u32 = 511;
const k_bpb_sig_a: u8 = 0x55;
const k_bpb_sig_b: u8 = 0xAA;
const k_bg_argb: u32 = 0xFF000000;

const k_font_cap: usize = 2 * 1024 * 1024;
const k_fb_w: u16 = 384;
const k_fb_h: u16 = 256;
const k_font_px: u16 = 18;

const MemDisk = struct {
    bytes: [*]u8,
    block_count: u32,
    byte_count: usize,
};

var s_disk_bytes: [@as(usize, k_disk_blocks_fat16) * @as(usize, k_disk_block_size)]u8 = @splat(0);
var s_disk: MemDisk = .{
    .bytes = &s_disk_bytes,
    .block_count = k_disk_blocks_fat16,
    .byte_count = s_disk_bytes.len,
};

var s_src_font: [k_font_cap]u8 = @splat(0);
var s_card_font: [k_font_cap]u8 = @splat(0);
var s_font_len: u32 = 0;
var s_fb: [@as(usize, k_fb_w) * @as(usize, k_fb_h)]u32 = @splat(0);
var s_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if ((lba + count) > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const n: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..n], d.bytes[off .. off + n]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if ((lba + count) > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const n: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(d.bytes[off .. off + n], buf[0..n]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count[0] = d.block_count;
    block_size[0] = k_disk_block_size;
    return c.k_ra8_ok;
}

fn put16(p: [*]u8, off: u32, v: u16) void {
    p[off] = @intCast(v & k_byte_mask);
    p[off + 1] = @intCast((v >> 8) & k_byte_mask);
}

fn buildFat16Volume() void {
    @memset(s_disk_bytes[0..], 0);
    const bpb: [*]u8 = &s_disk_bytes;
    put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_disk_block_size));
    bpb[k_bpb_off_sec_per_clus] = 1;
    put16(bpb, k_bpb_off_rsvd_sec_cnt, 1);
    bpb[16] = 2;
    put16(bpb, k_bpb_off_root_ent_cnt, 16);
    put16(bpb, k_bpb_off_tot_sec16, @intCast(k_disk_blocks_fat16));
    put16(bpb, k_bpb_off_secperfat, 32);
    bpb[k_bpb_sig_off_a] = k_bpb_sig_a;
    bpb[k_bpb_sig_off_b] = k_bpb_sig_b;
}

fn loadSrcFont() bool {
    const result = c.internal_test_file_read(
        c.RA8_TEST_REPO_ROOT ++ "/libs/ra8_fonts/Literata-Regular.ttf",
        &s_src_font,
        k_font_cap,
        &s_card_font,
        k_font_cap,
    );
    if ((result.status != c.k_ra8_test_file_ok) or (result.transferred < 16)) {
        return false;
    }
    s_font_len = @intCast(result.transferred);
    return true;
}

fn fatReflowWriteReadFont() !void {
    var backend = std.mem.zeroes(c.ra8_fs_backend_t);
    backend.read_block = memRead;
    backend.write_block = memWrite;
    backend.get_capacity = memCapacity;
    backend.ctx = &s_disk;

    buildFat16Volume();
    var mnt: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &mnt));

    var wf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "FONT.OTF", c.k_ra8_fs_mode_write, &wf));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(wf, &s_src_font, s_font_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(wf));

    var rf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "FONT.OTF", c.k_ra8_fs_mode_read, &rf));
    var sz: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(rf, &sz));
    try std.testing.expectEqual(@as(u64, s_font_len), sz);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(rf, &s_card_font, @intCast(k_font_cap), &got));
    try std.testing.expectEqual(s_font_len, got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(rf));
    try std.testing.expectEqualSlices(u8, s_src_font[0..s_font_len], s_card_font[0..s_font_len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mnt));
}

fn fatReflowRenderAndCount() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gfx_init(&s_fb, k_fb_w, k_fb_h, c.k_ra8_gfx_format_argb8888),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gfx_clear(k_bg_argb));

    s_engine = std.mem.zeroes(c.reflow_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(k_fb_w, k_fb_h, &s_card_font, s_font_len, k_font_px, 0xFFFFFFFF, 0xFF4080FF, &s_engine),
    );
    const xhtml = "<html><body><p>The font for this paragraph was loaded from a FAT " ++
        "filesystem, not embedded flash.</p></body></html>";
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_engine, xhtml.ptr, @intCast(xhtml.len), &pages),
    );
    try std.testing.expect(pages >= 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));

    var ink: u32 = 0;
    for (s_fb) |pixel| {
        if (pixel != k_bg_argb) ink += 1;
    }
    try std.testing.expect(ink > 0);
}

test "font on FAT volume -> ra8_fs -> reflow render" {
    if (!loadSrcFont()) return;
    try fatReflowWriteReadFont();
    try fatReflowRenderAndCount();
}
