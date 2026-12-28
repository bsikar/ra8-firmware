// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Widget-rendered CRC golden of the app-framework chrome + launcher.

const std = @import("std");
const fw_err = @import("fw_core").err;
const fw_gfx = @import("fw_gfx");
const fw_widget = @import("fw_widget");
const fw_box = @import("fw_box");
const fw_app = @import("fw_app");

fn widgetPanelCompose(
    panel_w: ?*fw_widget.types.Widget,
    frame: ?*const fw_widget.types.Rect,
    out_damage: ?*fw_widget.types.Rect,
    out_hint: ?*u8,
    out_dirty: ?*u16,
) fw_err.Err {
    var hint_val: fw_widget.types.Refresh = .none;
    const rc = fw_widget.panel.fw_widget_panel_compose(
        panel_w,
        frame,
        out_damage,
        if (out_hint != null) &hint_val else null,
        out_dirty,
    );
    if (out_hint) |h| h.* = @backingInt(hint_val);
    return rc;
}

fn widgetInvalidate(w: ?*fw_widget.types.Widget, refresh: u8) fw_err.Err {
    return fw_widget.core.fw_widget_invalidate(w, @fromBackingInt(@intCast(refresh)));
}
const icon_width: u32 = 16;
const icon_height: u32 = 16;

const crc32_init: u32 = 0xFFFF_FFFF;
const crc32_poly_reflected: u32 = 0xEDB8_8320;

const lr_fb_w: usize = 128;
const lr_fb_h: usize = 96;
const lr_pad: i16 = 4;
const lr_gap: i16 = 2;
const lr_header_h: i16 = 18;
const lr_tile_h: i16 = 16;
const lr_text_pad: i16 = 0;

const lr_child_cap: usize = 8;
const lr_box_cap: usize = 9;

const lr_bg: u32 = 0x0010_1820;
const lr_header: u32 = 0x0020_4060;
const lr_tile: u32 = 0x0030_3030;
const lr_fg: u32 = 0x00FF_FFFF;

const lr_id_library: u16 = 1;
const lr_id_reader: u16 = 2;
const lr_id_settings: u16 = 3;

const lr_golden_a: u32 = 0xA6AA_065A;
const lr_golden_b: u32 = 0x759D_F0EC;
const lr_golden_icon: u32 = 0x0380_436B;

var lr_fb: [lr_fb_w * lr_fb_h]u32 = @splat(0);
var lr_fb2: [lr_fb_w * lr_fb_h]u32 = @splat(0);

const lr_vt: fw_app.Vtable = .{};

var lr_kids: [lr_child_cap]fw_widget.types.Widget = @splat(.{});
var lr_labels: [lr_child_cap]fw_widget.label.Label = @splat(.{ .paint = null, .text = null, .fg = 0, .bg = 0, .pad = 0, .alignment = .left, .face = .sans });
var lr_box: [lr_box_cap]fw_box.Node = @splat(.{});

fn zeroAppImgHeader() fw_app.AppImgHeader {
    return .{
        .magic = 0,
        .format_version = 0,
        .abi_major = 0,
        .abi_minor = 0,
        .app_version_major = 0,
        .app_version_minor = 0,
        .app_version_patch = 0,
        .flags = 0,
        .entry_offset = 0,
        .code_size = 0,
        .data_size = 0,
        .bss_size = 0,
        .stack_size = 0,
        .ram_cap_bytes = 0,
        .flash_cap_bytes = 0,
        .capabilities = 0,
        .app_id = @splat(0),
        .display_name = @splat(0),
        .icon_offset = 0,
        .icon_length = 0,
        .payload_sha256 = @splat(0),
        .signature = @splat(0),
    };
}

fn lrCrc32(data: []const u8) u32 {
    var crc: u32 = crc32_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var b: u32 = 0;
        while (b < 8) : (b += 1) {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ crc32_poly_reflected;
            } else {
                crc = crc >> 1;
            }
        }
    }
    return ~crc;
}

fn lrFill(user: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    _ = user;
    _ = fw_gfx.abi.fw_gfx_rect(x, y, w, h, color, true);
}

fn lrText(user: ?*anyopaque, x: i32, y: i32, str: ?[*:0]const u8, fg: u32, bg: u32) void {
    _ = user;
    _ = fw_gfx.abi.fw_gfx_text_out(x, y, str, fw_gfx.font_8x16, fg, bg);
}

fn lrSize(user: ?*anyopaque, str: ?[*:0]const u8, out_w: ?*i32, out_h: ?*i32) void {
    _ = user;
    var w: u32 = 0;
    var h: u32 = 0;
    _ = fw_gfx.abi.fw_gfx_text_size(str, fw_gfx.font_8x16, &w, &h);
    out_w.?.* = @intCast(w);
    out_h.?.* = @intCast(h);
}

const lr_paint: fw_widget.types.Paint = .{
    .user = null,
    .fill_rect = lrFill,
    .draw_text = lrText,
    .text_size = lrSize,
};

fn lrMakeApp(id: u16, name: ?[*:0]const u8, removable: bool) fw_app.App {
    var a: fw_app.App = .{};
    a.vt = &lr_vt;
    a.id = id;
    a.name = name;
    a.removable = removable;
    return a;
}

fn lrBindLabel(idx: usize, text: ?[*:0]const u8, bg: u32, fixed: i16) void {
    lr_labels[idx] = .{
        .paint = &lr_paint,
        .text = text,
        .fg = lr_fg,
        .bg = bg,
        .pad = lr_text_pad,
        .alignment = .left,
        .face = .sans,
    };
    lr_kids[idx] = .{};
    _ = fw_widget.label.fw_widget_label_init(&lr_kids[idx], &lr_labels[idx]);
    lr_kids[idx].fixed = fixed;
    lr_kids[idx].visible = true;
}

fn lrBuildLauncher(root: *fw_widget.types.Widget, panel: *fw_widget.panel.Panel, reg: *const fw_app.Registry) !void {
    var n: u16 = 0;
    lrBindLabel(n, "Apps", lr_header, lr_header_h);
    n += 1;

    var count: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_count(reg, &count));
    var i: u16 = 0;
    while (i < count and n < lr_child_cap) : (i += 1) {
        var app: ?*fw_app.App = null;
        if (fw_app.fw_app_at(reg, i, &app) == fw_err.ok) {
            if (app) |a| {
                lrBindLabel(n, a.name, lr_tile, lr_tile_h);
                n += 1;
            }
        }
    }

    panel.* = .{
        .children = &lr_kids,
        .box_scratch = @ptrCast(&lr_box[0]),
        .count = n,
        .box_cap = @intCast(lr_box_cap),
        .gap = lr_gap,
        .pad = lr_pad,
        .axis = .col,
        .reserved = 0,
    };
    root.* = .{};
    try std.testing.expectEqual(fw_err.ok, fw_widget.panel.fw_widget_panel_init(root, panel));
}

fn lrComposeCrc(buf: *[lr_fb_w * lr_fb_h]u32, reg: *const fw_app.Registry) !u32 {
    var root: fw_widget.types.Widget = .{};
    var panel: fw_widget.panel.Panel = .{ .children = null, .box_scratch = null, .count = 0, .box_cap = 0, .gap = 0, .pad = 0, .axis = .col, .reserved = 0 };
    const frame: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = @intCast(lr_fb_w), .h = @intCast(lr_fb_h) };
    try lrBuildLauncher(&root, &panel, reg);
    try std.testing.expectEqual(
        fw_err.ok,
        fw_gfx.abi.fw_gfx_init(&buf[0], @intCast(lr_fb_w), @intCast(lr_fb_h), @as(u8, 4)),
    );
    try std.testing.expectEqual(fw_err.ok, fw_gfx.abi.fw_gfx_clear(lr_bg));
    var i: u16 = 0;
    while (i < panel.count) : (i += 1) {
        try std.testing.expectEqual(fw_err.ok, widgetInvalidate(&lr_kids[i], @as(u8, 2)));
    }
    var damage: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: u8 = @as(u8, 0);
    var dirty: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, widgetPanelCompose(&root, &frame, &damage, &hint, &dirty));
    return lrCrc32(std.mem.sliceAsBytes(buf[0..]));
}

fn lrRenderAppimgIcon(img_bytes: ?[*]const u8, img_len: usize, dst_x: i32, dst_y: i32) fw_err.Err {
    const bytes = img_bytes orelse return fw_err.null_ptr;
    var hdr = zeroAppImgHeader();
    var err = fw_app.ra8_appimg_parse(bytes, img_len, &hdr);
    if (err != fw_err.ok) {
        return err;
    }
    var icon_data: ?[*]const u8 = null;
    var icon_len: usize = 0;
    err = fw_app.ra8_appimg_get_icon(&hdr, bytes, img_len, &icon_data, &icon_len);
    if (err != fw_err.ok) {
        return err;
    }
    const icon = icon_data orelse return fw_err.not_found;
    if (icon_len == 0) {
        return fw_err.not_found;
    }

    const tone_lut = [4]u32{
        0x0000_0000,
        0x0055_5555,
        0x00AA_AAAA,
        0x00FF_FFFF,
    };

    var y: i32 = 0;
    while (y < @as(i32, icon_height)) : (y += 1) {
        var x: i32 = 0;
        while (x < @as(i32, icon_width)) : (x += 1) {
            const byte_idx: usize = @intCast(@divTrunc(y * @as(i32, icon_width) + x, 4));
            const shift: u3 = @intCast(6 - 2 * @rem(x, 4));
            const level2: u8 = (icon[byte_idx] >> shift) & 0x03;
            _ = fw_gfx.abi.fw_gfx_pixel(dst_x + x, dst_y + y, tone_lut[level2]);
        }
    }
    return fw_err.ok;
}

test "fw_app: widget launcher CRC golden + uninstall reflow" {
    var a_lib = lrMakeApp(lr_id_library, "library", false);
    var a_rdr = lrMakeApp(lr_id_reader, "reader", false);
    var a_set = lrMakeApp(lr_id_settings, "settings", true);
    var slots = [3]?*fw_app.App{ null, null, null };
    var reg: fw_app.Registry = .{};
    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_registry_init(&reg, &slots, 3));
    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_register(&reg, &a_lib));
    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_register(&reg, &a_rdr));
    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_register(&reg, &a_set));

    const crc_a = try lrComposeCrc(&lr_fb, &reg);

    try std.testing.expectEqual(fw_err.not_supported, fw_app.fw_app_uninstall(&reg, lr_id_library));
    const crc_a2 = try lrComposeCrc(&lr_fb2, &reg);
    try std.testing.expectEqual(crc_a, crc_a2);

    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_uninstall(&reg, lr_id_settings));
    const crc_b = try lrComposeCrc(&lr_fb, &reg);

    try std.testing.expectEqual(lr_golden_a, crc_a);
    try std.testing.expectEqual(lr_golden_b, crc_b);
    try std.testing.expect(crc_a != crc_b);
}

test "fw_app: launcher reads and renders .fwapp v3 icon" {
    var a_lib = lrMakeApp(lr_id_library, "library", false);
    var slots = [1]?*fw_app.App{null};
    var reg: fw_app.Registry = .{};
    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_registry_init(&reg, &slots, 1));
    try std.testing.expectEqual(fw_err.ok, fw_app.fw_app_register(&reg, &a_lib));

    const crc_base = try lrComposeCrc(&lr_fb, &reg);
    try std.testing.expect(crc_base != 0);

    const code_len: u32 = 64;
    const data_len: u32 = 32;
    const icon_len: u32 = fw_app.appimg.Format.icon_bytes;
    const v3_size: usize = @sizeOf(fw_app.AppImgHeader) + code_len + data_len + icon_len;
    var v3_file: [@sizeOf(fw_app.AppImgHeader) + 64 + 32 + 64]u8 align(@alignOf(fw_app.AppImgHeader)) = @splat(0);

    const hdr: *fw_app.AppImgHeader = @ptrCast(&v3_file[0]);
    hdr.magic = fw_app.appimg.Format.magic;
    hdr.format_version = fw_app.appimg.Format.version;
    hdr.abi_major = fw_app.appimg.Format.api_version_current;
    hdr.abi_minor = fw_app.appimg.Format.api_minor_current;
    hdr.entry_offset = 0;
    hdr.code_size = code_len;
    hdr.data_size = data_len;
    hdr.stack_size = 2048;
    hdr.capabilities = fw_app.appimg.Capability.display;
    hdr.icon_offset = code_len + data_len;
    hdr.icon_length = icon_len;
    @memcpy(hdr.app_id[0.."com.ra8.reader".len], "com.ra8.reader");
    @memcpy(hdr.display_name[0.."Reader".len], "Reader");

    const icon_data = v3_file[@sizeOf(fw_app.AppImgHeader) + hdr.icon_offset ..];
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

    try std.testing.expectEqual(fw_err.ok, lrRenderAppimgIcon(&v3_file, v3_size, 108, 24));
    const crc_with_icon = lrCrc32(std.mem.sliceAsBytes(&lr_fb));
    try std.testing.expect(crc_with_icon != crc_base);
    try std.testing.expectEqual(lr_golden_icon, crc_with_icon);

    // A v3 container with no icon returns k_ra8_err_not_found.
    var no_icon: [@sizeOf(fw_app.AppImgHeader) + 64]u8 align(@alignOf(fw_app.AppImgHeader)) = @splat(0);
    const no_icon_hdr: *fw_app.AppImgHeader = @ptrCast(&no_icon[0]);
    no_icon_hdr.magic = fw_app.appimg.Format.magic;
    no_icon_hdr.format_version = fw_app.appimg.Format.version;
    no_icon_hdr.abi_major = fw_app.appimg.Format.api_version_current;
    no_icon_hdr.code_size = 64;
    no_icon_hdr.stack_size = 2048;
    @memcpy(no_icon_hdr.app_id[0.."com.ra8.noicon".len], "com.ra8.noicon");
    @memcpy(no_icon_hdr.display_name[0.."NoIcon".len], "NoIcon");
    try std.testing.expectEqual(fw_err.not_found, lrRenderAppimgIcon(&no_icon, no_icon.len, 108, 24));

    // Legacy v1 container is refused as validation_failed.
    var v1_file: [160 + 64]u8 align(@alignOf(u32)) = @splat(0);
    std.mem.writeInt(u32, v1_file[0..4], fw_app.appimg.Format.magic, .little);
    std.mem.writeInt(u32, v1_file[4..8], 1, .little);
    try std.testing.expectEqual(fw_err.validation_failed, lrRenderAppimgIcon(&v1_file, v1_file.len, 108, 24));

    try std.testing.expectEqual(fw_err.null_ptr, lrRenderAppimgIcon(null, v3_size, 108, 24));
    try std.testing.expectEqual(fw_err.invalid_size, lrRenderAppimgIcon(&v3_file, 32, 108, 24));
}
