// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared sheet fixture for `reflow_css_parse_mcdc_test` and
//! `reflow_css_select_mcdc_test` (`reflow_css_test_util.h` port).

const std = @import("std");
const c = @import("fw_reflow");

pub const k_css_name_overflow: usize = 70;
pub const k_css_buf_cap: usize = 256;
pub const k_css_big_buf: usize = 512;
pub const k_css_fs_156: u16 = 156;
pub const k_css_fs_150: u16 = 150;
pub const k_css_face_one: u16 = 1;
pub const k_css_face_two: u16 = 2;
pub const k_css_rule_one: u16 = 1;

pub const k_css_color_navy: u32 = 0x000080;
pub const k_css_color_gray: u32 = 0x808080;
pub const k_css_color_red: u32 = 0xFF0000;
pub const k_css_color_blue: u32 = 0x0000FF;

pub var s_sheet: c.ra8_css_sheet_t = std.mem.zeroes(c.ra8_css_sheet_t);

pub fn append(dst: []u8, pos: usize, text: []const u8) usize {
    var i: usize = 0;
    while ((pos + i + 1 < dst.len) and (i < text.len)) : (i += 1) {
        dst[pos + i] = text[i];
    }
    dst[pos + i] = 0;
    return pos + i;
}

pub fn load(css: []const u8) !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_css_sheet_reset(&s_sheet));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_css_parse(&s_sheet, css.ptr, @intCast(css.len)));
}

pub fn elem(tag: c.reflow_html_tag_t, id: ?[:0]const u8, cls: ?[:0]const u8) c.ra8_css_element_t {
    var e = std.mem.zeroes(c.ra8_css_element_t);
    e.tag = @intCast(tag);
    e.id = if (id) |s| s.ptr else null;
    e.id_len = if (id) |s| @intCast(s.len) else 0;
    e.class_str = if (cls) |s| s.ptr else null;
    e.class_len = if (cls) |s| @intCast(s.len) else 0;
    return e;
}

pub fn noInline() c.ra8_css_style_t {
    return std.mem.zeroes(c.ra8_css_style_t);
}

pub fn inl(decls: []const u8) c.ra8_css_style_t {
    var d = std.mem.zeroes(c.ra8_css_style_t);
    _ = c.ra8_css_parse_inline(decls.ptr, @intCast(decls.len), &d);
    return d;
}
