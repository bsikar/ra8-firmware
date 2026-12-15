// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Widget-rendered CRC golden of the app-framework chrome + launcher.

const std = @import("std");
const c = @import("c");
const ra8_app = struct {
    pub const appimg = struct {
        pub const Format = struct {
            pub const magic: u32 = 0x52413841;
            pub const version_v1: u32 = 0x00000001;
            pub const version_v2: u32 = 0x00000002;
            pub const api_version_current: u32 = 0x00000002;
            pub const icon_width: u32 = 16;
            pub const icon_height: u32 = 16;
            pub const icon_bytes: u32 = 64;
        };
        pub const Capability = struct {
            pub const display: u32 = 0x00000001;
        };
    };

    pub const AppImgHeader = extern struct {
        magic: u32,
        format_version: u32,
        entry_offset: u32,
        code_size: u32,
        data_size: u32,
        stack_size: u32,
        min_api_version: u32,
        capabilities: u32,
        app_id: [32]u8,
        display_name: [32]u8,
        icon_offset: u32,
        icon_length: u32,
        signature: [64]u8,
    };

    pub extern fn ra8_appimg_parse(bytes: ?[*]const u8, len: usize, out: ?*AppImgHeader) callconv(.c) c.ra8_err_t;
    pub extern fn ra8_appimg_get_icon(
        header: ?*const AppImgHeader,
        bytes: ?[*]const u8,
        len: usize,
        out_icon: ?*?[*]const u8,
        out_len: ?*usize,
    ) callconv(.c) c.ra8_err_t;
};

const k_crc32_init: u32 = 0xFFFF_FFFF;
const k_crc32_poly_reflected: u32 = 0xEDB8_8320;

const k_lr_fb_w: usize = 128;
const k_lr_fb_h: usize = 96;
const k_lr_pad: i16 = 4;
const k_lr_gap: i16 = 2;
const k_lr_header_h: i16 = 18;
const k_lr_tile_h: i16 = 16;
const k_lr_text_pad: i16 = 0;

const k_lr_child_cap: usize = 8;
const k_lr_box_cap: usize = 9;

const k_lr_bg: u32 = 0x0010_1820;
const k_lr_header: u32 = 0x0020_4060;
const k_lr_tile: u32 = 0x0030_3030;
const k_lr_fg: u32 = 0x00FF_FFFF;

const k_lr_id_library: u16 = 1;
const k_lr_id_reader: u16 = 2;
const k_lr_id_settings: u16 = 3;

const k_lr_golden_a: u32 = 0xA6AA_065A;
const k_lr_golden_b: u32 = 0x759D_F0EC;
const k_lr_golden_icon: u32 = 0x0380_436B;

var s_lr_fb: [k_lr_fb_w * k_lr_fb_h]u32 = @splat(0);
var s_lr_fb2: [k_lr_fb_w * k_lr_fb_h]u32 = @splat(0);

const k_lr_vt: c.ra8_app_vtable_t = .{};

var s_lr_kids: [k_lr_child_cap]c.ra8_widget_t = @splat(.{});
var s_lr_labels: [k_lr_child_cap]c.ra8_widget_label_t = @splat(.{});
var s_lr_box: [k_lr_box_cap]c.ra8_box_t = @splat(.{});

fn lrCrc32(data: []const u8) u32 {
    var crc: u32 = k_crc32_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var b: u32 = 0;
        while (b < 8) : (b += 1) {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ k_crc32_poly_reflected;
            } else {
                crc = crc >> 1;
            }
        }
    }
    return ~crc;
}

fn lrFill(user: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
    _ = user;
    _ = c.ra8_gfx_rect(x, y, w, h, color, true);
}

fn lrText(user: ?*anyopaque, x: i32, y: i32, str: [*c]const u8, fg: u32, bg: u32) callconv(.c) void {
    _ = user;
    _ = c.ra8_gfx_text_out(x, y, str, &c.ra8_gfx_font_8x16, fg, bg);
}

fn lrSize(user: ?*anyopaque, str: [*c]const u8, out_w: [*c]i32, out_h: [*c]i32) callconv(.c) void {
    _ = user;
    var w: u32 = 0;
    var h: u32 = 0;
    _ = c.ra8_gfx_text_size(str, &c.ra8_gfx_font_8x16, &w, &h);
    out_w.* = @intCast(w);
    out_h.* = @intCast(h);
}

const k_lr_paint: c.ra8_widget_paint_t = .{
    .user = null,
    .fill_rect = lrFill,
    .draw_text = lrText,
    .text_size = lrSize,
};

fn lrMakeApp(id: u16, name: [*c]const u8, removable: bool) c.ra8_app_t {
    var a: c.ra8_app_t = .{};
    a.vt = &k_lr_vt;
    a.id = id;
    a.name = name;
    a.removable = removable;
    return a;
}

fn lrBindLabel(idx: usize, text: [*c]const u8, bg: u32, fixed: i16) void {
    s_lr_labels[idx] = .{
        .paint = &k_lr_paint,
        .text = text,
        .fg = k_lr_fg,
        .bg = bg,
        .pad = k_lr_text_pad,
        .@"align" = c.k_ra8_widget_align_left,
    };
    s_lr_kids[idx] = .{};
    _ = c.ra8_widget_label_init(&s_lr_kids[idx], &s_lr_labels[idx]);
    s_lr_kids[idx].fixed = fixed;
    s_lr_kids[idx].visible = true;
}

fn lrBuildLauncher(root: *c.ra8_widget_t, panel: *c.ra8_widget_panel_t, reg: *const c.ra8_app_registry_t) !void {
    var n: u16 = 0;
    lrBindLabel(n, "Apps", k_lr_header, k_lr_header_h);
    n += 1;

    var count: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_count(reg, &count));
    var i: u16 = 0;
    while (i < count and n < k_lr_child_cap) : (i += 1) {
        var app: ?*c.ra8_app_t = null;
        if (c.ra8_app_at(reg, i, &app) == c.k_ra8_ok) {
            if (app) |a| {
                lrBindLabel(n, a.name, k_lr_tile, k_lr_tile_h);
                n += 1;
            }
        }
    }

    panel.* = .{
        .children = &s_lr_kids[0],
        .box_scratch = &s_lr_box[0],
        .count = n,
        .box_cap = @intCast(k_lr_box_cap),
        .gap = k_lr_gap,
        .pad = k_lr_pad,
        .axis = c.k_ra8_widget_axis_col,
    };
    root.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_widget_panel_init(root, panel));
}

fn lrComposeCrc(buf: *[k_lr_fb_w * k_lr_fb_h]u32, reg: *const c.ra8_app_registry_t) !u32 {
    var root: c.ra8_widget_t = .{};
    var panel: c.ra8_widget_panel_t = .{};
    const frame: c.ra8_ui_rect_t = .{ .x = 0, .y = 0, .w = @intCast(k_lr_fb_w), .h = @intCast(k_lr_fb_h) };
    try lrBuildLauncher(&root, &panel, reg);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gfx_init(&buf[0], @intCast(k_lr_fb_w), @intCast(k_lr_fb_h), c.k_ra8_gfx_format_argb8888),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gfx_clear(k_lr_bg));
    var i: u16 = 0;
    while (i < panel.count) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_widget_invalidate(&s_lr_kids[i], c.k_ra8_widget_refresh_quality));
    }
    var damage: c.ra8_ui_rect_t = .{};
    var hint: c.ra8_widget_refresh_t = c.k_ra8_widget_refresh_none;
    var dirty: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_widget_panel_compose(&root, &frame, &damage, &hint, &dirty));
    return lrCrc32(std.mem.sliceAsBytes(buf[0..]));
}

fn lrRenderAppimgIcon(img_bytes: ?[*]const u8, img_len: usize, dst_x: i32, dst_y: i32) c.ra8_err_t {
    const bytes = img_bytes orelse return c.k_ra8_err_null_ptr;
    var hdr = std.mem.zeroes(ra8_app.AppImgHeader);
    var err = ra8_app.ra8_appimg_parse(bytes, img_len, &hdr);
    if (err != c.k_ra8_ok) {
        return err;
    }
    var icon_data: ?[*]const u8 = null;
    var icon_len: usize = 0;
    err = ra8_app.ra8_appimg_get_icon(&hdr, bytes, img_len, &icon_data, &icon_len);
    if (err != c.k_ra8_ok) {
        return err;
    }
    const icon = icon_data orelse return c.k_ra8_err_not_found;
    if (icon_len == 0) {
        return c.k_ra8_err_not_found;
    }

    const tone_lut = [4]u32{
        0x0000_0000,
        0x0055_5555,
        0x00AA_AAAA,
        0x00FF_FFFF,
    };

    var y: i32 = 0;
    while (y < @as(i32, ra8_app.appimg.Format.icon_height)) : (y += 1) {
        var x: i32 = 0;
        while (x < @as(i32, ra8_app.appimg.Format.icon_width)) : (x += 1) {
            const byte_idx: usize = @intCast(@divTrunc(y * @as(i32, ra8_app.appimg.Format.icon_width) + x, 4));
            const shift: u3 = @intCast(6 - 2 * @rem(x, 4));
            const level2: u8 = (icon[byte_idx] >> shift) & 0x03;
            _ = c.ra8_gfx_pixel(dst_x + x, dst_y + y, tone_lut[level2]);
        }
    }
    return c.k_ra8_ok;
}

test "ra8_app: widget launcher CRC golden + uninstall reflow" {
    var a_lib = lrMakeApp(k_lr_id_library, "library", false);
    var a_rdr = lrMakeApp(k_lr_id_reader, "reader", false);
    var a_set = lrMakeApp(k_lr_id_settings, "settings", true);
    var slots = [3]?*c.ra8_app_t{ null, null, null };
    var reg: c.ra8_app_registry_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_registry_init(&reg, &slots[0], 3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_register(&reg, &a_lib));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_register(&reg, &a_rdr));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_register(&reg, &a_set));

    const crc_a = try lrComposeCrc(&s_lr_fb, &reg);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_app_uninstall(&reg, k_lr_id_library));
    const crc_a2 = try lrComposeCrc(&s_lr_fb2, &reg);
    try std.testing.expectEqual(crc_a, crc_a2);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_uninstall(&reg, k_lr_id_settings));
    const crc_b = try lrComposeCrc(&s_lr_fb, &reg);

    try std.testing.expectEqual(k_lr_golden_a, crc_a);
    try std.testing.expectEqual(k_lr_golden_b, crc_b);
    try std.testing.expect(crc_a != crc_b);
}

test "ra8_app: launcher reads and renders .ra8app v2 icon" {
    var a_lib = lrMakeApp(k_lr_id_library, "library", false);
    var slots = [1]?*c.ra8_app_t{null};
    var reg: c.ra8_app_registry_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_registry_init(&reg, &slots[0], 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_app_register(&reg, &a_lib));

    const crc_base = try lrComposeCrc(&s_lr_fb, &reg);
    try std.testing.expect(crc_base != 0);

    const code_len: u32 = 64;
    const data_len: u32 = 32;
    const icon_len: u32 = ra8_app.appimg.Format.icon_bytes;
    const v2_size: usize = @sizeOf(ra8_app.AppImgHeader) + code_len + data_len + icon_len;
    var v2_file: [@sizeOf(ra8_app.AppImgHeader) + 64 + 32 + 64]u8 align(@alignOf(ra8_app.AppImgHeader)) = @splat(0);

    const hdr: *ra8_app.AppImgHeader = @ptrCast(&v2_file[0]);
    hdr.magic = ra8_app.appimg.Format.magic;
    hdr.format_version = ra8_app.appimg.Format.version_v2;
    hdr.entry_offset = 0;
    hdr.code_size = code_len;
    hdr.data_size = data_len;
    hdr.stack_size = 2048;
    hdr.min_api_version = ra8_app.appimg.Format.api_version_current;
    hdr.capabilities = ra8_app.appimg.Capability.display;
    hdr.icon_offset = code_len + data_len;
    hdr.icon_length = icon_len;
    @memcpy(hdr.app_id[0.."com.ra8.reader".len], "com.ra8.reader");
    @memcpy(hdr.display_name[0.."Reader".len], "Reader");

    const icon_data = v2_file[@sizeOf(ra8_app.AppImgHeader) + hdr.icon_offset ..];
    var y: u32 = 0;
    while (y < 16) : (y += 1) {
        var x: u32 = 0;
        while (x < 16) : (x += 1) {
            const b_idx: usize = @intCast((y * 16 + x) / 4);
            const sh: u3 = @intCast(6 - 2 * (x % 4));
            var tone: u8 = 1;
            if (x == 0 or x == 15 or y == 0 or y == 15) {
                tone = 3;
            } else if (x == y or (x + y) == 15) {
                tone = 2;
            }
            icon_data[b_idx] |= tone << sh;
        }
    }

    try std.testing.expectEqual(c.k_ra8_ok, lrRenderAppimgIcon(&v2_file, v2_size, 108, 24));
    const crc_with_icon = lrCrc32(std.mem.sliceAsBytes(&s_lr_fb));
    try std.testing.expect(crc_with_icon != crc_base);
    try std.testing.expectEqual(k_lr_golden_icon, crc_with_icon);

    var v1_file: [160 + 64]u8 align(@alignOf(u32)) = @splat(0);
    const v1_words: [*]u32 = @ptrCast(&v1_file[0]);
    v1_words[0] = ra8_app.appimg.Format.magic;
    v1_words[1] = ra8_app.appimg.Format.version_v1;
    v1_words[3] = 64;
    v1_words[5] = 2048;
    v1_words[6] = ra8_app.appimg.Format.api_version_current;
    @memcpy(v1_file[32 .. 32 + "com.ra8.v1app".len], "com.ra8.v1app");
    @memcpy(v1_file[64 .. 64 + "V1App".len], "V1App");
    @memset(v1_file[96 .. 96 + 64], 0x55);

    try std.testing.expectEqual(c.k_ra8_err_not_found, lrRenderAppimgIcon(&v1_file, v1_file.len, 108, 24));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, lrRenderAppimgIcon(null, v2_size, 108, 24));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, lrRenderAppimgIcon(&v2_file, 32, 108, 24));
}
