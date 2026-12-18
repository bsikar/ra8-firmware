// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared engine fixture for the `reflow_tokenize_*_mcdc_test` siblings.

const std = @import("std");
const reflow = @import("fw_reflow");

pub var s_engine: reflow.ReflowEngine = std.mem.zeroes(reflow.ReflowEngine);

pub const k_cp_uppercase_a: u32 = 65;
pub const k_cp_hex_4f: u32 = 0x4F;
pub const k_cp_hex_4f_upper: u32 = 0x4F;
pub const k_avail_three: u32 = 3;
pub const k_used_dec_a: u32 = 5;
pub const k_default_font_px: u16 = 16;
pub const k_viewport_w: u16 = 200;
pub const k_viewport_h: u16 = 400;
pub const k_body_color: u32 = 0xFFFFFF;
pub const k_link_color: u32 = 0x3060FF;
pub const k_face_css_idx: u8 = 0;
pub const k_count_one: u32 = 1;
pub const k_no_text_sentinel: u32 = 0xDEADBEEF;

pub fn walk(xhtml: []const u8) c_int {
    s_engine.token_count = 0;
    s_engine.text_pool_used = 0;
    return reflow.priv_reflow_xml_walk(&s_engine, xhtml.ptr, xhtml.len);
}

pub fn text_has(needle: []const u8) bool {
    var i: u32 = 0;
    while (i < s_engine.token_count) : (i += 1) {
        if (s_engine.tokens[i].kind != reflow.k_reflow_tok_text) continue;
        const off = s_engine.tokens[i].text_off;
        const tl = s_engine.tokens[i].text_len;
        const slice = s_engine.text_pool[off .. off + tl];
        if (std.mem.indexOf(u8, slice, needle) != null) return true;
    }
    return false;
}

pub fn count_kind(kind: u8) u32 {
    var n: u32 = 0;
    var i: u32 = 0;
    while (i < s_engine.token_count) : (i += 1) {
        if (s_engine.tokens[i].kind == kind) n += 1;
    }
    return n;
}

const k_ext_css = ".lead{color:#c80000}";

pub fn css_stub(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out_bytes: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c_int {
    _ = ctx;
    _ = href;
    _ = href_len;
    out_bytes.?.* = k_ext_css;
    out_len.?.* = k_ext_css.len;
    return reflow.k_ra8_ok;
}

pub fn css_fail_stub(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out_bytes: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c_int {
    _ = ctx;
    _ = href;
    _ = href_len;
    _ = out_bytes;
    out_len.?.* = 0;
    return reflow.k_ra8_err_not_found;
}

pub fn first_text_color() u32 {
    var i: u32 = 0;
    while (i < s_engine.token_count) : (i += 1) {
        if (s_engine.tokens[i].kind == reflow.k_reflow_tok_text) {
            return s_engine.tokens[i].color;
        }
    }
    return k_no_text_sentinel;
}
