// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig module entry point for `fw_reflow` and `fw_reflow_v2`.
//! Compiled with `emit_c_abi = false` so consumers never collide with C-ABI archives.

const abi = @import("reflow_parse.zig");
const build_options = @import("reflow_build_options");

pub const imgdec = abi.imgdec;
pub const cache = abi.cache;
pub const css = abi.css;
pub const css_cascade = abi.css_cascade;
pub const css_rules = abi.css_rules;
pub const image = abi.image;
pub const layout = abi.layout;
pub const layout_driver = abi.layout_driver;
pub const layout_image = @import("reflow_layout_image.zig");
pub const layout_table = @import("reflow_layout_table.zig");
pub const link = abi.link;
pub const render = abi.render;
pub const render_face = abi.render_face;
pub const shape = abi.shape;
pub const shape_layout = abi.shape_layout;
pub const svg = abi.svg;
pub const svg_doc = abi.svg_doc;
pub const svg_path = abi.svg_path;
pub const svg_shape = abi.svg_shape;
pub const svg_xform = abi.svg_xform;
pub const tokenize = abi.tokenize;
pub const tokenize_attr = @import("reflow_tokenize_attr.zig");
pub const tokenize_entities = @import("reflow_tokenize_entities.zig");
pub const tokenize_lex = @import("reflow_tokenize_lex.zig");
pub const unicode = abi.unicode;
pub const bidi = abi.bidi;
pub const opentype = abi.opentype;
pub const hyphen = abi.hyphen;
pub const knuth_plass = abi.knuth_plass;
pub const vertical = abi.vertical;
pub const ruby = abi.ruby;
pub const table_blocks = abi.table_blocks;
pub const footnote = abi.footnote;
pub const v2_zig = abi.v2_engine;

pub const ReflowEngine = abi.ReflowEngine;
pub const ReflowToken = abi.ReflowToken;
pub const ReflowGlyph = abi.ReflowGlyph;
pub const ReflowPage = abi.ReflowPage;
pub const ReflowImageBox = abi.ReflowImageBox;
pub const ReflowLinkTarget = abi.ReflowLinkTarget;
pub const ReflowLinkRect = abi.ReflowLinkRect;
pub const ReflowAnchor = abi.ReflowAnchor;
pub const ReflowFace = abi.ReflowFace;
pub const ReflowLoaderFn = abi.ReflowLoaderFn;
pub const CssElement = abi.CssElement;
pub const CssAnc = abi.CssAnc;
pub const CssStyle = abi.CssStyle;
pub const CssRule = abi.CssRule;
pub const CssFontFace = abi.CssFontFace;
pub const CssSheet = abi.CssSheet;
pub const Ra8ImgArena = image.Ra8ImgArena;
pub const GlyphKey = render.GlyphKey;

pub const AtlasStorage = render.AtlasStorage;
pub const TofuRect = render.TofuRect;
pub const SvgXform = svg.SvgXform;
pub const SvgGrads = svg.SvgGrads;
pub const SvgGrad = svg.SvgGrad;

// C-compatible struct & enum typedef aliases
pub const reflow_t = ReflowEngine;
pub const reflow_token_t = ReflowToken;
pub const reflow_glyph_t = ReflowGlyph;
pub const reflow_page_t = ReflowPage;
pub const reflow_image_box_t = ReflowImageBox;
pub const reflow_link_target_t = ReflowLinkTarget;
pub const reflow_link_rect_t = ReflowLinkRect;
pub const reflow_anchor_t = ReflowAnchor;
pub const reflow_face_t = ReflowFace;
pub const reflow_loader_fn = ReflowLoaderFn;
pub const reflow_href_kind_t = u8;
pub const reflow_html_tag_t = u8;
pub const reflow_token_kind_t = u8;
pub const ra8_css_sheet_t = CssSheet;
pub const ra8_css_element_t = CssElement;
pub const ra8_css_style_t = CssStyle;
pub const ra8_css_rule_t = CssRule;
pub const ra8_css_font_face_t = CssFontFace;
pub const ra8_img_arena_t = Ra8ImgArena;
pub const ra8_glyph_key_t = render.GlyphKey;
pub const reflow_glyph_atlas_storage_t = render.AtlasStorage;
pub const priv_reflow_tofu_rect_t = render.TofuRect;
pub const svg_xform_t = svg.SvgXform;
pub const svg_grads_t = svg.SvgGrads;
pub const svg_grad_t = svg.SvgGrad;
pub const ra8_glyph_dims_t = extern struct {
    w: u16,
    h: u16,
};

pub const ra8_err_t = c_int;
// Error codes matching libs/fw_core/src/internal/err.zig (as c_int for reflow ABI)
pub const k_ra8_ok: c_int = 0;
pub const k_ra8_fail: c_int = 0x101;
pub const k_ra8_err_no_mem: c_int = 0x102;
pub const k_ra8_err_invalid_arg: c_int = 0x103;
pub const k_ra8_err_invalid_state: c_int = 0x104;
pub const k_ra8_err_invalid_size: c_int = 0x105;
pub const k_ra8_err_not_found: c_int = 0x106;
pub const k_ra8_err_not_supported: c_int = 0x107;
pub const k_ra8_err_not_initialized: c_int = 0x10F;
pub const k_ra8_err_out_of_range: c_int = 0x208;
pub const k_ra8_err_validation_failed: c_int = 0x501;
pub const k_ra8_err_checksum_mismatch: c_int = 0x502;
pub const k_ra8_err_null_ptr: c_int = 0x504;

// Limits & layout constants
pub const k_reflow_max_tokens: u32 = 4096;
pub const k_reflow_text_pool_bytes: u32 = 65536;
pub const k_reflow_max_glyphs: u32 = 32768;
pub const k_reflow_max_pages: u32 = 256;
pub const k_reflow_max_lines_per_page: u32 = 96;
pub const k_reflow_max_images: u32 = 64;
pub const k_reflow_max_links: u32 = 255;
pub const k_reflow_max_link_rects: u32 = 512;
pub const k_reflow_max_anchors: u32 = 256;
pub const k_reflow_max_faces: u32 = 8;
pub const k_reflow_margin_px: u16 = 16;
pub const k_reflow_line_spacing_num: u16 = 12;
pub const k_reflow_line_spacing_den: u16 = 10;
pub const k_reflow_paragraph_gap_px: u16 = 8;
pub const k_reflow_indent_px: u16 = 24;
pub const k_reflow_default_font_px: u16 = 18;
pub const k_reflow_min_font_px: u16 = 8;
pub const k_reflow_max_font_px: u16 = 96;
pub const k_reflow_min_font_bytes: u16 = 16;

// Tag enum
pub const k_reflow_tag_unknown: u8 = 0;
pub const k_reflow_tag_p: u8 = 1;
pub const k_reflow_tag_h1: u8 = 2;
pub const k_reflow_tag_h2: u8 = 3;
pub const k_reflow_tag_h3: u8 = 4;
pub const k_reflow_tag_h4: u8 = 5;
pub const k_reflow_tag_h5: u8 = 6;
pub const k_reflow_tag_h6: u8 = 7;
pub const k_reflow_tag_em: u8 = 8;
pub const k_reflow_tag_strong: u8 = 9;
pub const k_reflow_tag_b: u8 = 10;
pub const k_reflow_tag_i: u8 = 11;
pub const k_reflow_tag_br: u8 = 12;
pub const k_reflow_tag_hr: u8 = 13;
pub const k_reflow_tag_ul: u8 = 14;
pub const k_reflow_tag_ol: u8 = 15;
pub const k_reflow_tag_li: u8 = 16;
pub const k_reflow_tag_blockquote: u8 = 17;
pub const k_reflow_tag_a: u8 = 18;
pub const k_reflow_tag_img: u8 = 19;
pub const k_reflow_tag_table: u8 = 20;
pub const k_reflow_tag_tr: u8 = 21;
pub const k_reflow_tag_td: u8 = 22;
pub const k_reflow_tag_th: u8 = 23;
pub const k_reflow_tag_link: u8 = 24;

// Style, align, token kind, href kind
pub const k_reflow_style_normal: u8 = 0;
pub const k_reflow_style_bold: u8 = 1 << 0;
pub const k_reflow_style_italic: u8 = 1 << 1;
pub const k_reflow_style_underline: u8 = 1 << 2;
pub const k_reflow_face_shift: u8 = 4;
pub const k_reflow_face_mask: u8 = 0x0F;
pub const k_reflow_align_left: u8 = 0;
pub const k_reflow_align_right: u8 = 1;
pub const k_reflow_align_center: u8 = 2;
pub const k_reflow_align_justify: u8 = 3;
pub const k_reflow_tok_block_start: u8 = 0;
pub const k_reflow_tok_block_end: u8 = 1;
pub const k_reflow_tok_text: u8 = 2;
pub const k_reflow_tok_break: u8 = 3;
pub const k_reflow_tok_rule: u8 = 4;
pub const k_reflow_tok_image: u8 = 5;
pub const k_reflow_color_inherit: u32 = 0xFFFFFFFF;
pub const k_reflow_href_empty: u8 = 0;
pub const k_reflow_href_fragment: u8 = 1;
pub const k_reflow_href_chapter: u8 = 2;
pub const k_reflow_href_chapter_fragment: u8 = 3;
pub const k_reflow_href_external: u8 = 4;

// Cache constants
pub const k_reflow_cache_magic: u32 = 0x52464331;
pub const k_reflow_cache_version: u32 = 2;
pub const k_reflow_cache_header_bytes: u32 = 52;
pub const k_reflow_cache_glyph_bytes: u32 = 20;
pub const k_reflow_cache_page_bytes: u32 = 8;

// CSS constants
pub const k_ra8_css_max_rules: u32 = 128;
pub const k_ra8_css_name_pool: u32 = 2048;
pub const k_ra8_css_max_classes: u32 = 8;
pub const k_ra8_css_name_max: u32 = 64;
pub const k_ra8_css_max_faces: u32 = 16;
pub const k_ra8_css_max_anc: u32 = 4;
pub const k_ra8_css_no_face: i16 = -1;
pub const k_ra8_css_set_bold: u8 = 1 << 0;
pub const k_ra8_css_set_italic: u8 = 1 << 1;
pub const k_ra8_css_set_underline: u8 = 1 << 2;
pub const k_ra8_css_set_align: u8 = 1 << 3;
pub const k_ra8_css_set_color: u8 = 1 << 4;
pub const k_ra8_css_set_fontsize: u8 = 1 << 5;
pub const k_ra8_css_set_display: u8 = 1 << 6;
pub const k_ra8_css_set_family: u8 = 1 << 7;
pub const k_ra8_css_font_px: u8 = 0;
pub const k_ra8_css_font_pct: u8 = 1;

// Tokenizer internal constants
pub const k_priv_entity_name_max: u32 = 10;
pub const k_priv_uc_2byte: u32 = 0x80;
pub const k_priv_uc_3byte: u32 = 0x800;
pub const k_priv_uc_4byte: u32 = 0x10000;
pub const k_priv_uc_max: u32 = 0x10FFFF;
pub const k_priv_uc_replace: u32 = 0xFFFD;
pub const k_priv_uc_surr_hi: u32 = 0xDFFF;
pub const k_priv_uc_surr_lo: u32 = 0xD800;
pub const k_priv_uc_cr: u32 = 0x0D;
pub const k_priv_uc_lf: u32 = 0x0A;
pub const k_priv_uc_tab: u32 = 0x09;

// Core v1/v2 dispatched public API
const core = if (build_options.reflow_v2_engine) v2_zig else struct {
    pub const reflow_init = layout_driver.reflow_init;
    pub const reflow_close = layout_driver.reflow_close;
    pub const reflow_layout_chapter = layout_driver.reflow_layout_chapter;
    pub const reflow_get_page_count = layout_driver.reflow_get_page_count;
    pub const reflow_set_font_size = layout_driver.reflow_set_font_size;
    pub const reflow_parse_xhtml = abi.reflow_parse_xhtml;
    pub const reflow_run_layout = layout_driver.reflow_run_layout;
    pub const reflow_render_page = render.reflow_render_page;
    pub const reflow_render_page_at = render.reflow_render_page_at;
};

pub const reflow_init = core.reflow_init;
pub const reflow_close = core.reflow_close;
pub const reflow_layout_chapter = core.reflow_layout_chapter;
pub const reflow_get_page_count = core.reflow_get_page_count;
pub const reflow_set_font_size = core.reflow_set_font_size;
pub const reflow_parse_xhtml = core.reflow_parse_xhtml;
pub const reflow_run_layout = core.reflow_run_layout;
pub const reflow_render_page = core.reflow_render_page;
pub const reflow_render_page_at = core.reflow_render_page_at;
pub const reflow_v2_digest64 = v2_zig.reflow_v2_digest64;

pub const reflow_set_image_loader = layout_driver.reflow_set_image_loader;
pub const reflow_set_css_loader = layout_driver.reflow_set_css_loader;
pub const reflow_bind_font = layout_driver.reflow_bind_font;
pub const reflow_register_face = layout_driver.reflow_register_face;
pub const reflow_set_glyph_atlas = render.reflow_set_glyph_atlas;

pub const reflow_cache_size = cache.reflow_cache_size;
pub const reflow_cache_serialize = cache.reflow_cache_serialize;
pub const reflow_cache_load = cache.reflow_cache_load;

pub const reflow_hit_test_link = link.reflow_hit_test_link;
pub const reflow_hit_test_image = link.reflow_hit_test_image;
pub const reflow_find_anchor = link.reflow_find_anchor;
pub const reflow_href_split = link.reflow_href_split;

pub const ra8_img_probe_size = image.ra8_img_probe_size;
pub const ra8_img_decode_blit = image.ra8_img_decode_blit;
pub const ra8_img_decode_gray8 = image.ra8_img_decode_gray8;

pub const ra8_svg_is_svg = svg_doc.ra8_svg_is_svg;
pub const ra8_svg_image_href = svg_doc.ra8_svg_image_href;
pub const ra8_svg_size = svg_doc.ra8_svg_size;
pub const ra8_svg_render = svg_doc.ra8_svg_render;
pub const priv_match_grad = svg.priv_match_grad;
pub const priv_ra8_svgp_apply_xform = svg_xform.priv_ra8_svgp_apply_xform;
pub const priv_ra8_svgp_attr = svg.priv_ra8_svgp_attr;
pub const priv_ra8_svgp_draw_line = svg_shape.priv_ra8_svgp_draw_line;
pub const priv_ra8_svgp_numf = svg_xform.priv_ra8_svgp_numf;

pub const ra8_css_sheet_reset = css_cascade.ra8_css_sheet_reset;
pub const ra8_css_parse = css_cascade.ra8_css_parse;
pub const ra8_css_rule_matches = css_cascade.ra8_css_rule_matches;
pub const ra8_css_cascade_ctx = css_cascade.ra8_css_cascade_ctx;
pub const ra8_css_cascade = css_cascade.ra8_css_cascade;
pub const ra8_css_match_face = css_cascade.ra8_css_match_face;
pub const ra8_css_face_src = css_cascade.ra8_css_face_src;
pub const ra8_css_parse_inline = css.ra8_css_parse_inline;
pub const priv_reflow_css_ci_eq = css.priv_reflow_css_ci_eq;

pub const priv_reflow_internal_is_indent_tag = layout.priv_reflow_internal_is_indent_tag;
pub const priv_reflow_internal_right_overflow_break = layout.priv_reflow_internal_right_overflow_break;
pub const priv_reflow_internal_xhtml_invalid = layout.priv_reflow_internal_xhtml_invalid;
pub const priv_reflow_internal_final_page_needed = layout.priv_reflow_internal_final_page_needed;
pub const priv_reflow_render_is_blank_cp = render.priv_reflow_render_is_blank_cp;
pub const priv_reflow_render_needs_tofu = render.priv_reflow_render_needs_tofu;
pub const priv_reflow_render_pick_face = render_face.priv_reflow_render_pick_face;
pub const priv_reflow_render_tofu_rect = render.priv_reflow_render_tofu_rect;

pub const priv_reflow_xml_walk = tokenize.priv_reflow_xml_walk;
pub const priv_reflow_tok_capture_attr = tokenize_attr.priv_reflow_tok_capture_attr;
pub const priv_reflow_tok_classify = tokenize_lex.priv_reflow_tok_classify;
pub const priv_reflow_tok_decode_entity = tokenize_lex.priv_reflow_tok_decode_entity;
pub const priv_reflow_tok_entity_at = tokenize_entities.priv_reflow_tok_entity_at;
pub const priv_reflow_tok_entity_count = tokenize_entities.priv_reflow_tok_entity_count;
pub const priv_reflow_tok_find_attr = tokenize_attr.priv_reflow_tok_find_attr;
pub const priv_reflow_tok_is_xml_char = tokenize_lex.priv_reflow_tok_is_xml_char;
pub const priv_reflow_tok_is_xml_whitespace = tokenize_lex.priv_reflow_tok_is_xml_whitespace;
pub const priv_reflow_tok_lookup_entity = tokenize_entities.priv_reflow_tok_lookup_entity;
pub const priv_reflow_tok_resolve_face_slot = tokenize_attr.priv_reflow_tok_resolve_face_slot;
pub const priv_reflow_tok_utf8_decode = tokenize_lex.priv_reflow_tok_utf8_decode;
pub const priv_reflow_tok_utf8_encode = tokenize_lex.priv_reflow_tok_utf8_encode;
