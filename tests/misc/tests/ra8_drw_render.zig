// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_drw_render`.

const std = @import("std");
const c = @import("misc_part1_api");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const drw_alpha_opaque: u32 = 0xFF000000;
const drw_grey_step: u32 = 0x010101;
const drw_probe_perfcount1: u32 = 0x12345678;
const drw_probe_perfcount2: u32 = 0xDEADBEEF;

const ra8_drw_test_fb_addr_lo: u32 = c.k_ra8_board_sdram_base;
const ra8_drw_test_tex_addr: u32 = c.k_ra8_board_sdram_base + 0x100000;
const ra8_drw_test_dlist_addr: u32 = c.k_ra8_board_sdram_base + 0x200000;
const ra8_drw_test_pitch_px: u16 = 1024;
const ra8_drw_test_rect_w: u16 = 16;
const ra8_drw_test_rect_h: u16 = 8;
const ra8_drw_test_rect_x: i16 = 4;
const ra8_drw_test_rect_y: i16 = 2;
const ra8_drw_test_rect_color: u32 = 0xFFAA5500;
const ra8_drw_test_too_big_dim: u16 = 2048;
const ra8_drw_test_zero_dim: u16 = 0;
const ra8_drw_test_color_key: u32 = 0x0000FF00;
const ra8_drw_test_clut_count: u32 = 8;
const ra8_drw_test_clut_off: u8 = 0x10;

const drw_dl_tag_color1: u32 = 0x80808019;
const drw_dl_tag_size: u32 = 0x8080801E;
const drw_dl_tag_control: u32 = 0x80808000;
const drw_dl_tag_origin: u32 = 0x80808020;
const drw_dl_wait: u32 = 0x000002FF;
const drw_dl_term: u32 = 0x000003FF;
const drw_dl_words: u32 = 19;
const drw_dl_clear_dim: u16 = 32;
const drw_dl_clear_color: u32 = 0x00000000;
const drw_dl_box_xy: i16 = 8;
const drw_dl_box_wh: u16 = 16;
const drw_dl_cap: usize = 32;
const drw_dl_tiny_cap: usize = 8;
const drw_dl_fill_cap: usize = 9;

fn reg32(off: soc.drw.ra8_drw_off_t) *volatile u32 {
    return @ptrCast(soc.drw.ra8_drw_reg32(off));
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeCfg() c.Ra8DrwConfig {
    return .{
        .framebuffer_addr = ra8_drw_test_fb_addr_lo,
        .pitch_px = ra8_drw_test_pitch_px,
        .format = soc.drw.k_ra8_drw_writefmt_argb8888,
        .enable_caches = true,
        .enable_buffered_writes = true,
    };
}

fn makeTex() c.Ra8DrwTexture {
    return .{
        .base_addr = ra8_drw_test_tex_addr,
        .pitch_px = 256,
        .u_mask = 0x00FF,
        .v_mask = 0x00FF,
        .format = soc.drw.k_ra8_drw_readfmt_argb8888,
        .clamp_x = true,
        .clamp_y = true,
        .filter_x = true,
        .filter_y = true,
        .enable_clut = false,
        .clut_565 = false,
        .enable_color_key = true,
        .color_key_rgb = ra8_drw_test_color_key,
        .enable_rle = false,
        .rle_pixel_width = soc.drw.k_ra8_drw_rle_4byte,
        .clut_offset = ra8_drw_test_clut_off,
    };
}

test "drw set_texture ARGB8888 + filter + clamp + colour key" {
    prep();
    const tex = makeTex();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_texture(&tex));

    try std.testing.expectEqual(tex.base_addr, reg32(soc.drw.k_ra8_drw_off_texorigin).*);
    try std.testing.expectEqual(@as(u32, tex.pitch_px), reg32(soc.drw.k_ra8_drw_off_texpitch).*);
    const expected_mask: u32 = ((tex.v_mask & @as(u32, soc.drw.k_ra8_drw_texmask_vmask_mask)) << soc.drw.k_ra8_drw_texmask_vmask_pos) |
        (@as(u32, tex.u_mask) & @as(u32, soc.drw.k_ra8_drw_texmask_umask_mask));
    try std.testing.expectEqual(expected_mask, reg32(soc.drw.k_ra8_drw_off_texmask).*);
    try std.testing.expectEqual(@as(u32, tex.clut_offset), reg32(soc.drw.k_ra8_drw_off_texcloffset).*);

    const ctl2 = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_textureenable)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_textureclampx)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_texturefiltery)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_colkeyenable)) != 0);
    const rfl = (ctl2 >> soc.drw.k_ra8_drw_control2_readformatl_pos) & 0x3;
    const rfh = (ctl2 >> soc.drw.k_ra8_drw_control2_readformath_pos) & 0x3;
    try std.testing.expectEqual(@as(u32, 2), (rfh << 2) | rfl);
}

test "drw set_texture CLUT + RLE bits" {
    prep();
    var tex = makeTex();
    tex.format = soc.drw.k_ra8_drw_readfmt_clut8;
    tex.enable_clut = true;
    tex.clut_565 = true;
    tex.enable_rle = true;
    tex.rle_pixel_width = soc.drw.k_ra8_drw_rle_2byte;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_texture(&tex));
    const ctl2 = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_clutenable)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_clutformat_565)) != 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_rleenable)) != 0);
    const rle_field = (ctl2 >> soc.drw.k_ra8_drw_control2_rlepixel_pos) & 0x3;
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_rle_2byte), rle_field);
}

test "drw set_texture rejects null + oversize pitch" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_set_texture(null));
    var tex = makeTex();
    tex.pitch_px = @intCast(soc.drw.k_ra8_drw_max_texpitch_tx + 1);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_set_texture(&tex));
}

test "drw clear_texture clears CONTROL2 bits" {
    prep();
    var tex = makeTex();
    tex.enable_rle = true;
    tex.enable_clut = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_texture(&tex));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_clear_texture());
    const ctl2 = reg32(soc.drw.k_ra8_drw_off_control2).*;
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_textureenable)) == 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_rleenable)) == 0);
    try std.testing.expect((ctl2 & @as(u32, soc.drw.k_ra8_drw_control2_clutenable)) == 0);
}

test "drw load_clut writes addr + data" {
    prep();
    var entries: [ra8_drw_test_clut_count]u32 = undefined;
    for (&entries, 0..) |*entry, i| {
        entry.* = drw_alpha_opaque | (@as(u32, @intCast(i)) * drw_grey_step);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_load_clut(0, &entries, ra8_drw_test_clut_count));
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_texcladdr).*);
    try std.testing.expectEqual(entries[ra8_drw_test_clut_count - 1], reg32(soc.drw.k_ra8_drw_off_texcldata).*);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_load_clut(0, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_load_clut(0, &entries, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_load_clut(255, &entries, 2));
}

test "drw fill_rect happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    const rect: c.Ra8DrwRect = .{
        .x = ra8_drw_test_rect_x,
        .y = ra8_drw_test_rect_y,
        .width_px = ra8_drw_test_rect_w,
        .height_px = ra8_drw_test_rect_h,
        .color_argb8888 = ra8_drw_test_rect_color,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_fill_rect(&rect));

    const expected_size: u32 = (@as(u32, ra8_drw_test_rect_h) << 16) | @as(u32, ra8_drw_test_rect_w);
    try std.testing.expectEqual(expected_size, reg32(soc.drw.k_ra8_drw_off_size).*);
    try std.testing.expectEqual(ra8_drw_test_rect_color, reg32(soc.drw.k_ra8_drw_off_color1).*);

    const expected_origin: u32 = ra8_drw_test_fb_addr_lo +
        (((@as(u32, @intCast(ra8_drw_test_rect_y)) * @as(u32, ra8_drw_test_pitch_px)) +
            @as(u32, @intCast(ra8_drw_test_rect_x))) * soc.drw.k_ra8_drw_bytes_px_32bpp);
    try std.testing.expectEqual(expected_origin, reg32(soc.drw.k_ra8_drw_off_origin).*);

    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l1start).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l2start).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l3start).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l4start).*);

    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l1xadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l2xadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l3xadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l4xadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l1yadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l2yadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l3yadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_l4yadd).*);

    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_control).*);
}

test "drw fill_rect null" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_fill_rect(null));
}

test "drw fill_rect zero dim" {
    prep();

    var rect: c.Ra8DrwRect = .{
        .x = 0,
        .y = 0,
        .width_px = ra8_drw_test_zero_dim,
        .height_px = ra8_drw_test_rect_h,
        .color_argb8888 = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_fill_rect(&rect));

    rect.width_px = ra8_drw_test_rect_w;
    rect.height_px = ra8_drw_test_zero_dim;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_fill_rect(&rect));
}

test "drw fill_rect oversize" {
    prep();

    var rect: c.Ra8DrwRect = .{
        .x = 0,
        .y = 0,
        .width_px = ra8_drw_test_too_big_dim,
        .height_px = ra8_drw_test_rect_h,
        .color_argb8888 = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_fill_rect(&rect));

    rect.width_px = ra8_drw_test_rect_w;
    rect.height_px = ra8_drw_test_too_big_dim;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_fill_rect(&rect));
}

test "drw blit_textured_rect happy + bad args" {
    prep();
    const tex = makeTex();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_texture(&tex));
    const rect: c.Ra8DrwRect = .{
        .x = 0,
        .y = 0,
        .width_px = ra8_drw_test_rect_w,
        .height_px = ra8_drw_test_rect_h,
        .color_argb8888 = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_blit_textured_rect(&rect));
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_control).*);
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_subpixel_unit), reg32(soc.drw.k_ra8_drw_off_luxadd).*);
    try std.testing.expectEqual(@as(u32, tex.pitch_px), reg32(soc.drw.k_ra8_drw_off_lvyaddi).*);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_blit_textured_rect(null));
    var bad = rect;
    bad.width_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_blit_textured_rect(&bad));
    bad = rect;
    bad.height_px = ra8_drw_test_too_big_dim;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_blit_textured_rect(&bad));
}

test "drw draw_line writes limiters + bands" {
    prep();
    const line: c.Ra8DrwLine = .{
        .x0 = 10,
        .y0 = 20,
        .x1 = 50,
        .y1 = 80,
        .width_px = 4,
        .color_argb8888 = ra8_drw_test_rect_color,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_draw_line(&line));
    try std.testing.expectEqual(line.color_argb8888, reg32(soc.drw.k_ra8_drw_off_color1).*);
    const expected_band: u32 = @as(u32, line.width_px) * @as(u32, soc.drw.k_ra8_drw_subpixel_unit);
    try std.testing.expectEqual(expected_band, reg32(soc.drw.k_ra8_drw_off_l1band).*);
    try std.testing.expectEqual(expected_band, reg32(soc.drw.k_ra8_drw_off_l2band).*);
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_control_line_quad), reg32(soc.drw.k_ra8_drw_off_control).*);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_draw_line(null));
    var bad = line;
    bad.width_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_draw_line(&bad));
    bad.width_px = ra8_drw_test_too_big_dim;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_draw_line(&bad));
}

test "drw draw_triangle writes 3 limiters" {
    prep();
    const tri: c.Ra8DrwTriangle = .{
        .x0 = 0,
        .y0 = 0,
        .x1 = 100,
        .y1 = 0,
        .x2 = 50,
        .y2 = 80,
        .color_argb8888 = ra8_drw_test_rect_color,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_draw_triangle(&tri));
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_control_triangle), reg32(soc.drw.k_ra8_drw_off_control).*);
    try std.testing.expectEqual(tri.color_argb8888, reg32(soc.drw.k_ra8_drw_off_color1).*);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_draw_triangle(null));
}

test "drw run_dlist alignment + happy" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_run_dlist(null));
    const run_dlist_unaligned: *const fn (?*align(1) const u32) callconv(.c) c.Ra8Err =
        @ptrCast(&c.ra8_drw_run_dlist);
    const unaligned: ?*align(1) const u32 = @ptrFromInt(ra8_drw_test_dlist_addr | 0x1);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, run_dlist_unaligned(unaligned));

    const dlist: *const u32 = @ptrFromInt(ra8_drw_test_dlist_addr);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_run_dlist(@ptrCast(dlist)));
    try std.testing.expectEqual(ra8_drw_test_dlist_addr, reg32(soc.drw.k_ra8_drw_off_dliststart).*);
}

fn buildClearFill(buf: [*]u32, cap: u32) !u32 {
    var dl: hal.drw.Dlist = .{ .buf = null, .cap_words = 0, .count = 0, .overflow = false, .terminated = false };
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_begin(&dl, buf, cap));
    const clear: c.Ra8DrwRect = .{
        .x = 0,
        .y = 0,
        .width_px = drw_dl_clear_dim,
        .height_px = drw_dl_clear_dim,
        .color_argb8888 = drw_dl_clear_color,
    };
    const box: c.Ra8DrwRect = .{
        .x = drw_dl_box_xy,
        .y = drw_dl_box_xy,
        .width_px = drw_dl_box_wh,
        .height_px = drw_dl_box_wh,
        .color_argb8888 = ra8_drw_test_rect_color,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_add_fill(&dl, &clear));
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_add_fill(&dl, &box));
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_end(&dl));
    return dl.count;
}

fn assertClearFillWords(buf: []const u32) !void {
    const clear_size: u32 = (@as(u32, drw_dl_clear_dim) << 16) | @as(u32, drw_dl_clear_dim);
    const box_size: u32 = (@as(u32, drw_dl_box_wh) << 16) | @as(u32, drw_dl_box_wh);
    const box_origin: u32 = ra8_drw_test_fb_addr_lo +
        (((@as(u32, @intCast(drw_dl_box_xy)) * @as(u32, ra8_drw_test_pitch_px)) +
            @as(u32, @intCast(drw_dl_box_xy))) * soc.drw.k_ra8_drw_bytes_px_32bpp);
    const want = [drw_dl_words]u32{
        drw_dl_tag_color1,
        drw_dl_clear_color,
        drw_dl_tag_size,
        clear_size,
        drw_dl_tag_control,
        0,
        drw_dl_tag_origin,
        ra8_drw_test_fb_addr_lo,
        drw_dl_wait,
        drw_dl_tag_color1,
        ra8_drw_test_rect_color,
        drw_dl_tag_size,
        box_size,
        drw_dl_tag_control,
        0,
        drw_dl_tag_origin,
        box_origin,
        drw_dl_wait,
        drw_dl_term,
    };
    try std.testing.expectEqualSlices(u32, &want, buf[0..drw_dl_words]);
}

test "drw dlist build encoding" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    var buf: [drw_dl_cap]u32 = @splat(0);
    try std.testing.expectEqual(drw_dl_words, try buildClearFill(&buf, drw_dl_cap));
    try assertClearFillWords(&buf);
}

test "drw dlist begin/add rejects" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    var buf: [drw_dl_cap]u32 = @splat(0);
    var dl: hal.drw.Dlist = .{ .buf = null, .cap_words = 0, .count = 0, .overflow = false, .terminated = false };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_dlist_begin(null, &buf, drw_dl_cap));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_dlist_begin(&dl, null, drw_dl_cap));
    const dlist_begin_unaligned: *const fn (?*hal.drw.Dlist, ?*align(1) u32, u32) callconv(.c) c.Ra8Err =
        @ptrCast(&hal.drw.ra8_drw_dlist_begin);
    const unaligned: ?*align(1) u32 = @ptrFromInt(ra8_drw_test_dlist_addr | 0x1);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        dlist_begin_unaligned(&dl, unaligned, drw_dl_cap),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_begin(&dl, &buf, 0));

    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_begin(&dl, &buf, drw_dl_cap));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_dlist_add_fill(&dl, null));
    const zero: c.Ra8DrwRect = .{
        .x = 0,
        .y = 0,
        .width_px = 0,
        .height_px = drw_dl_box_wh,
        .color_argb8888 = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_add_fill(&dl, &zero));
    const big: c.Ra8DrwRect = .{
        .x = 0,
        .y = 0,
        .width_px = ra8_drw_test_too_big_dim,
        .height_px = drw_dl_box_wh,
        .color_argb8888 = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_add_fill(&dl, &big));
    const offs: c.Ra8DrwRect = .{
        .x = -1,
        .y = 0,
        .width_px = drw_dl_box_wh,
        .height_px = drw_dl_box_wh,
        .color_argb8888 = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_add_fill(&dl, &offs));
}

test "drw dlist overflow" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    var tiny: [drw_dl_tiny_cap]u32 = @splat(0);
    var dl: hal.drw.Dlist = .{ .buf = null, .cap_words = 0, .count = 0, .overflow = false, .terminated = false };
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_begin(&dl, &tiny, drw_dl_tiny_cap));
    const box: c.Ra8DrwRect = .{
        .x = drw_dl_box_xy,
        .y = drw_dl_box_xy,
        .width_px = drw_dl_box_wh,
        .height_px = drw_dl_box_wh,
        .color_argb8888 = ra8_drw_test_rect_color,
    };
    try std.testing.expectEqual(c.k_ra8_err_no_mem, hal.drw.ra8_drw_dlist_add_fill(&dl, &box));
    try std.testing.expect(dl.overflow);
    try std.testing.expectEqual(@as(u32, 0), dl.count);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_end(&dl));

    var exact: [drw_dl_fill_cap]u32 = @splat(0);
    var dl2: hal.drw.Dlist = .{ .buf = null, .cap_words = 0, .count = 0, .overflow = false, .terminated = false };
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_begin(&dl2, &exact, drw_dl_fill_cap));
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_add_fill(&dl2, &box));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, hal.drw.ra8_drw_dlist_end(&dl2));
    try std.testing.expect(dl2.overflow);
}

test "drw MC/DC: dlist_run OR" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    var buf: [drw_dl_cap]u32 = @splat(0);
    buf[0] = drw_dl_term;

    var v1: hal.drw.Dlist = .{
        .buf = &buf,
        .cap_words = drw_dl_cap,
        .count = 1,
        .overflow = false,
        .terminated = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_dlist_run(&v1));
    const expected_dliststart: u32 = @truncate(@intFromPtr(&buf));
    try std.testing.expectEqual(expected_dliststart, reg32(soc.drw.k_ra8_drw_off_dliststart).*);

    var v2: hal.drw.Dlist = .{
        .buf = &buf,
        .cap_words = drw_dl_cap,
        .count = 1,
        .overflow = true,
        .terminated = true,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_run(&v2));

    var v3: hal.drw.Dlist = .{
        .buf = &buf,
        .cap_words = drw_dl_cap,
        .count = 1,
        .overflow = false,
        .terminated = false,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_run(&v3));

    var v4: hal.drw.Dlist = .{
        .buf = &buf,
        .cap_words = drw_dl_cap,
        .count = 0,
        .overflow = false,
        .terminated = true,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_dlist_run(&v4));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_dlist_run(null));
}

test "drw perf arm/read/reset" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_drw_perf_arm(soc.drw.k_ra8_drw_perfev_active_cycles, soc.drw.k_ra8_drw_perfev_fb_read),
    );
    const expected: u32 = (@as(u32, soc.drw.k_ra8_drw_perfev_fb_read) << 16) | @as(u32, soc.drw.k_ra8_drw_perfev_active_cycles);
    try std.testing.expectEqual(expected, reg32(soc.drw.k_ra8_drw_off_perftrigger).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_perfcount1).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_perfcount2).*);

    reg32(soc.drw.k_ra8_drw_off_perfcount1).* = drw_probe_perfcount1;
    var count: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_perf_read(soc.drw.k_ra8_drw_perfctr_1, &count));
    try std.testing.expectEqual(@as(u32, 0x12345678), count);

    reg32(soc.drw.k_ra8_drw_off_perfcount2).* = drw_probe_perfcount2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_perf_reset(soc.drw.k_ra8_drw_perfctr_1));
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_perfcount1).*);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), reg32(soc.drw.k_ra8_drw_off_perfcount2).*);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_drw_perf_read(soc.drw.k_ra8_drw_perfctr_1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_perf_read(@as(soc.drw.ra8_drw_perfcounter_id_t, 42), &count));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_perf_reset(@as(soc.drw.ra8_drw_perfcounter_id_t, 42)));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_drw_perf_arm(@as(soc.drw.ra8_drw_perftrigger_t, 0xBAD), soc.drw.k_ra8_drw_perfev_disabled),
    );
}

test "drw MC/DC: cache_flush + perf_arm 2-cond decisions" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    _ = reg32(soc.drw.k_ra8_drw_off_cachectl).*;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_cache_flush(true, false));
    const after_v1 = reg32(soc.drw.k_ra8_drw_off_cachectl).*;
    try std.testing.expect((after_v1 & @as(u32, soc.drw.k_ra8_drw_cachectl_cflushfx)) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_cache_flush(false, true));
    const after_v2 = reg32(soc.drw.k_ra8_drw_off_cachectl).*;
    try std.testing.expect((after_v2 & @as(u32, soc.drw.k_ra8_drw_cachectl_cflushtx)) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_cache_flush(false, false));

    const in_range: soc.drw.ra8_drw_perftrigger_t = @intCast(0);
    const out_range: soc.drw.ra8_drw_perftrigger_t = @intCast(0xBAD);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_perf_arm(in_range, in_range));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_perf_arm(out_range, in_range));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_perf_arm(in_range, out_range));
}

test "drw MC/DC: rect_below_min OR" {
    try std.testing.expect(!hal.drw.priv_ra8_drw_internal_rect_below_min(1, 10, 10));
    try std.testing.expect(hal.drw.priv_ra8_drw_internal_rect_below_min(1, 0, 10));
    try std.testing.expect(hal.drw.priv_ra8_drw_internal_rect_below_min(1, 10, 0));
}

test "drw MC/DC: rect_above_max OR" {
    try std.testing.expect(!hal.drw.priv_ra8_drw_internal_rect_above_max(1024, 1024, 10, 10));
    try std.testing.expect(hal.drw.priv_ra8_drw_internal_rect_above_max(1024, 1024, 2000, 10));
    try std.testing.expect(hal.drw.priv_ra8_drw_internal_rect_above_max(1024, 1024, 10, 2000));
}

test "drw MC/DC: rect_off_surface OR" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));

    const on: c.Ra8DrwRect = .{
        .x = ra8_drw_test_rect_x,
        .y = ra8_drw_test_rect_y,
        .width_px = ra8_drw_test_rect_w,
        .height_px = ra8_drw_test_rect_h,
        .color_argb8888 = 0,
    };
    var neg_x = on;
    neg_x.x = -1;
    var neg_y = on;
    neg_y.y = -1;

    try std.testing.expect(!hal.drw.priv_ra8_drw_internal_rect_off_surface(&on));
    try std.testing.expect(hal.drw.priv_ra8_drw_internal_rect_off_surface(&neg_x));
    try std.testing.expect(hal.drw.priv_ra8_drw_internal_rect_off_surface(&neg_y));
}
