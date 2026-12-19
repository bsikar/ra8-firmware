//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public parse entry point `reflow_parse_xhtml`: validates arguments,
//! resets token/text pools and link targets, and dispatches to
//! `src/reflow_tokenize.zig`.
//!
//! The `ReflowEngine` mirror below is a comptime-faithful extern-struct
//! copy of `reflow_t` with its nested pool, face,
//! link and stylesheet types; the `ra8_img_arena_t` and `fw_glyph_atlas_t`
//! members are pointer-only here, so they stay opaque. The host tests
//! assert the touched fields sit at the offsets the C compiler computes
//! for the same header.

const std = @import("std");

// Layout constants from reflow_types and reflow_css.
const k_reflow_max_tokens = 4096;
const k_reflow_text_pool_bytes = 65536;
const k_reflow_max_glyphs = 32768;
const k_reflow_max_pages = 256;
const k_reflow_max_images = 64;
const k_reflow_max_links = 255;
const k_reflow_max_link_rects = 512;
const k_reflow_max_anchors = 256;
const k_reflow_max_faces = 8;
const k_reflow_face_pad8 = 7;
const k_ra8_css_max_rules = 128;
const k_ra8_css_max_faces = 16;
const k_ra8_css_max_anc = 4;
const k_ra8_css_name_pool = 2048;

// Error codes from ra8_err (the C ABI keeps ra8_err_t
// a plain int-sized enum).
pub const k_ra8_ok: c_int = 0;
pub const k_ra8_err_invalid_size: c_int = 0x105;
pub const k_ra8_err_not_initialized: c_int = 0x10F;
pub const k_ra8_err_null_ptr: c_int = 0x504;

pub const ReflowToken = extern struct {
    kind: u8,
    tag: u8,
    style: u8,
    reserved: u8,
    text_off: u32,
    text_len: u32,
    color: u32,
    css_font_px: u16,
    reserved16: u16,
};

pub const ReflowGlyph = extern struct {
    x: i32,
    y: i32,
    cp: i32,
    color: u32,
    font_px: u16,
    style: u8,
    reserved: u8,
};

pub const ReflowPage = extern struct {
    glyph_first: u32,
    glyph_count: u32,
};

pub const ReflowImageBox = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    src_off: u32,
    src_len: u32,
    page_index: u32,
    reserved: u32,
};

pub const ReflowLinkTarget = extern struct {
    href_off: u32,
    href_len: u32,
};

pub const ReflowLinkRect = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    target: u32,
    page_index: u32,
};

pub const ReflowAnchor = extern struct {
    id_off: u32,
    id_len: u32,
    page_index: u32,
    y: i32,
};

pub const ReflowFace = extern struct {
    blob: ?[*]const u8,
    len: usize,
    css_face_idx: u8,
    pad8: [k_reflow_face_pad8]u8,
};

/// Mirror of `ra8_css_element_t`: the identity of one
/// element, with the id / class slices pointing at caller-owned bytes.
pub const CssElement = extern struct {
    tag: u8,
    pad0: [7]u8,
    id: ?[*]const u8,
    id_len: u16,
    pad1: [6]u8,
    class_str: ?[*]const u8,
    class_len: u16,
    pad2: [6]u8,
};

pub const CssAnc = extern struct {
    tag: u8,
    pad8: u8,
    class_off: u16,
    class_len: u16,
    id_off: u16,
    id_len: u16,
};

pub const CssStyle = extern struct {
    set: u8,
    style: u8,
    @"align": u8,
    font_unit: u8,
    color: u32,
    font_val: u16,
    display: u8,
    pad: u8,
    family_off: u16,
    family_len: u16,
};

pub const CssRule = extern struct {
    sel_tag: u8,
    anc_count: u8,
    class_off: u16,
    class_len: u16,
    id_off: u16,
    id_len: u16,
    order: u16,
    anc: [k_ra8_css_max_anc]CssAnc,
    decl: CssStyle,
};

pub const CssFontFace = extern struct {
    family_off: u16,
    family_len: u16,
    src_off: u16,
    src_len: u16,
    weight_bold: u8,
    style_italic: u8,
    pad: u16,
};

pub const CssSheet = extern struct {
    rules: [k_ra8_css_max_rules]CssRule,
    faces: [k_ra8_css_max_faces]CssFontFace,
    rule_count: u16,
    face_count: u16,
    next_order: u16,
    names_used: u16,
    names: [k_ra8_css_name_pool]u8,
};

/// Mirror of `reflow_t`. Only `in_use` and the three
/// pool counters are touched by this TU; the rest exists to hold the C
/// layout exactly.
pub const ReflowEngine = extern struct {
    viewport_w: u16,
    viewport_h: u16,
    font_px: u16,
    reserved16: u16,
    body_color: u32,
    link_color: u32,
    font_data: ?[*]const u8,
    font_len: usize,
    faces: [k_reflow_max_faces]ReflowFace,
    face_count: u8,
    xhtml_buf: ?[*]const u8,
    xhtml_len: usize,
    tokens: [k_reflow_max_tokens]ReflowToken,
    token_count: u32,
    text_pool: [k_reflow_text_pool_bytes]u8,
    text_pool_used: u32,
    glyphs: [k_reflow_max_glyphs]ReflowGlyph,
    glyph_count: u32,
    pages: [k_reflow_max_pages]ReflowPage,
    page_count: u32,
    img_loader: ?ReflowLoaderFn,
    img_loader_ctx: ?*anyopaque,
    img_arena: ?*anyopaque,
    css_loader: ?ReflowLoaderFn,
    css_loader_ctx: ?*anyopaque,
    image_boxes: [k_reflow_max_images]ReflowImageBox,
    image_box_count: u32,
    link_targets: [k_reflow_max_links]ReflowLinkTarget,
    link_target_count: u32,
    link_rects: [k_reflow_max_link_rects]ReflowLinkRect,
    link_rect_count: u32,
    anchors: [k_reflow_max_anchors]ReflowAnchor,
    anchor_count: u32,
    css: CssSheet,
    glyph_atlas: ?*anyopaque,
    in_use: u8,
    reserved8: [3]u8,
};

/// The image / stylesheet loader hooks (reflow_types typedefs).
pub const ReflowLoaderFn = *const fn (?*anyopaque, [*]const u8, c_uint, ?*[*]const u8, ?*usize) callconv(.c) c_int;

/// The markup walk, ported to Zig in src/reflow_tokenize.zig (RA8FW-1213).
const walk = @import("reflow_tokenize.zig");

/// Validate the arguments, reset the token and text pools plus the
/// link-target table, and hand the buffer to the tokenizer. The layout
/// pools (glyphs/pages/images/link-rects/anchors) are cleared separately
/// by reflow_run_layout().
pub fn reflow_parse_xhtml(engine: ?*ReflowEngine, xhtml_buf: ?[*]const u8, xhtml_len: usize) callconv(.c) c_int {
    if (engine == null or xhtml_buf == null) {
        return k_ra8_err_null_ptr;
    }
    if (engine.?.in_use == 0) {
        return k_ra8_err_not_initialized;
    }
    if (xhtml_len == 0) {
        return k_ra8_err_invalid_size;
    }

    engine.?.token_count = 0;
    engine.?.text_pool_used = 0;
    engine.?.link_target_count = 0;

    return walk.priv_reflow_xml_walk(engine.?, xhtml_buf.?, xhtml_len);
}

pub const imgdec = @import("ra8_img_imgdec.zig");
pub const cache = @import("reflow_cache.zig");
pub const css = @import("reflow_css.zig");
pub const css_cascade = @import("reflow_css_cascade.zig");
pub const css_rules = @import("reflow_css_rules.zig");
pub const image = @import("reflow_image.zig");
pub const layout = @import("reflow_layout.zig");
pub const layout_driver = @import("reflow_layout_driver.zig");
pub const link = @import("reflow_link.zig");
pub const render = @import("reflow_render.zig");
pub const render_face = @import("reflow_render_face.zig");
pub const shape = @import("reflow_shape.zig");
pub const shape_layout = @import("reflow_shape_layout.zig");
pub const svg = @import("reflow_svg.zig");
pub const svg_doc = @import("reflow_svg_doc.zig");
pub const svg_path = @import("reflow_svg_path.zig");
pub const svg_shape = @import("reflow_svg_shape.zig");
pub const svg_xform = @import("reflow_svg_xform.zig");
pub const tokenize = @import("reflow_tokenize.zig");
pub const unicode = @import("reflow_unicode.zig");
pub const bidi = @import("reflow_bidi.zig");
pub const opentype = @import("reflow_opentype.zig");
pub const hyphen = @import("reflow_hyphen.zig");
pub const knuth_plass = @import("reflow_knuth_plass.zig");
pub const vertical = @import("reflow_vertical.zig");
pub const ruby = @import("reflow_ruby.zig");
pub const table_blocks = @import("reflow_table_blocks.zig");
pub const footnote = @import("reflow_footnote.zig");

comptime {
    _ = k_ra8_ok;
    _ = @import("reflow_layout.zig");
    _ = @import("reflow_layout_table.zig");
    _ = @import("reflow_layout_driver.zig");
    _ = @import("reflow_link.zig");
    _ = unicode;
    _ = bidi;
    _ = opentype;
    _ = hyphen;
    _ = knuth_plass;
    _ = vertical;
    _ = ruby;
    _ = table_blocks;
    _ = footnote;
    _ = shape;
    _ = imgdec;
    _ = cache;
    _ = css_rules;
    _ = css_cascade;
    _ = image;
    _ = svg;
    _ = svg_xform;
    _ = svg_shape;
    _ = svg_path;
    _ = svg_doc;
    _ = render_face;
    _ = render;
}

// RA8FW-1624: when the fw_layout v2 engine is enabled it owns the core reflow
// ABI; the archive keeps the auxiliary seams and routes core calls through
// reflow_v2_zig.zig. The default (v1) build keeps every v1 export.
const build_options = @import("reflow_build_options");
pub const v2_zig = if (build_options.reflow_v2_engine) @import("reflow_v2_zig.zig") else struct {};

pub const v2_engine = @import("reflow_v2_zig.zig");

comptime {
    if (build_options.emit_c_abi) {
        _ = @import("reflow_abi_exports.zig");
        if (build_options.reflow_v2_engine) {
            _ = v2_zig;
        } else {
            @export(&reflow_parse_xhtml, .{ .name = "reflow_parse_xhtml" });
        }
    }
}
