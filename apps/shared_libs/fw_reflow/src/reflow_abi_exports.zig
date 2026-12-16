// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Conditional C-ABI export table for `fw_reflow_parse` and `fw_reflow_v2`.

const ra8_img_imgdec = @import("ra8_img_imgdec.zig");
const reflow_cache = @import("reflow_cache.zig");
const reflow_image = @import("reflow_image.zig");
const reflow_layout = @import("reflow_layout.zig");
const reflow_layout_image = @import("reflow_layout_image.zig");
const reflow_layout_table = @import("reflow_layout_table.zig");
const reflow_link = @import("reflow_link.zig");
const reflow_render_face = @import("reflow_render_face.zig");
const reflow_svg = @import("reflow_svg.zig");
const reflow_svg_doc = @import("reflow_svg_doc.zig");
const reflow_svg_path = @import("reflow_svg_path.zig");
const reflow_svg_shape = @import("reflow_svg_shape.zig");
const reflow_svg_xform = @import("reflow_svg_xform.zig");
const reflow_tokenize_entities = @import("reflow_tokenize_entities.zig");

comptime {
    @export(&ra8_img_imgdec.ra8_img_imgdec_bind, .{ .name = "ra8_img_imgdec_bind" });
    @export(&reflow_cache.reflow_cache_size, .{ .name = "reflow_cache_size" });
    @export(&reflow_cache.reflow_cache_serialize, .{ .name = "reflow_cache_serialize" });
    @export(&reflow_cache.reflow_cache_load, .{ .name = "reflow_cache_load" });
    @export(&reflow_image.ra8_img_probe_size, .{ .name = "ra8_img_probe_size" });
    @export(&reflow_image.ra8_img_decode_blit, .{ .name = "ra8_img_decode_blit" });
    @export(&reflow_image.ra8_img_decode_gray8, .{ .name = "ra8_img_decode_gray8" });
    @export(&reflow_layout.priv_reflow_internal_is_indent_tag, .{ .name = "priv_reflow_internal_is_indent_tag" });
    @export(&reflow_layout.priv_reflow_internal_right_overflow_break, .{ .name = "priv_reflow_internal_right_overflow_break" });
    @export(&reflow_layout.priv_reflow_internal_xhtml_invalid, .{ .name = "priv_reflow_internal_xhtml_invalid" });
    @export(&reflow_layout.priv_reflow_internal_final_page_needed, .{ .name = "priv_reflow_internal_final_page_needed" });
    @export(&reflow_layout.priv_reflow_layout_byte_zero, .{ .name = "priv_reflow_layout_byte_zero" });
    @export(&reflow_layout.priv_reflow_layout_init_font, .{ .name = "priv_reflow_layout_init_font" });
    @export(&reflow_layout.priv_reflow_layout_line_height, .{ .name = "priv_reflow_layout_line_height" });
    @export(&reflow_layout.priv_reflow_layout_glyph_advance, .{ .name = "priv_reflow_layout_glyph_advance" });
    @export(&reflow_layout.priv_reflow_layout_push_glyph, .{ .name = "priv_reflow_layout_push_glyph" });
    @export(&reflow_layout.priv_reflow_layout_finish_page, .{ .name = "priv_reflow_layout_finish_page" });
    @export(&reflow_layout.priv_reflow_layout_newline, .{ .name = "priv_reflow_layout_newline" });
    @export(&reflow_layout.priv_reflow_layout_build_link_rects, .{ .name = "priv_reflow_layout_build_link_rects" });
    @export(&reflow_layout.priv_reflow_layout_apply_token, .{ .name = "priv_reflow_layout_apply_token" });
    @export(&reflow_layout_image.priv_reflow_layout_apply_image, .{ .name = "priv_reflow_layout_apply_image" });
    @export(&reflow_layout_table.priv_reflow_layout_table, .{ .name = "priv_reflow_layout_table" });
    @export(&reflow_link.reflow_hit_test_link, .{ .name = "reflow_hit_test_link" });
    @export(&reflow_link.reflow_hit_test_image, .{ .name = "reflow_hit_test_image" });
    @export(&reflow_link.reflow_find_anchor, .{ .name = "reflow_find_anchor" });
    @export(&reflow_link.reflow_href_split, .{ .name = "reflow_href_split" });
    @export(&reflow_render_face.priv_reflow_render_pick_face, .{ .name = "priv_reflow_render_pick_face" });
    @export(&reflow_render_face.priv_reflow_render_face_for, .{ .name = "priv_reflow_render_face_for" });
    @export(&reflow_svg.priv_ra8_svgp_ws, .{ .name = "priv_ra8_svgp_ws" });
    @export(&reflow_svg.priv_ra8_svgp_lc, .{ .name = "priv_ra8_svgp_lc" });
    @export(&reflow_svg.priv_ra8_svgp_starts_ci, .{ .name = "priv_ra8_svgp_starts_ci" });
    @export(&reflow_svg.priv_ra8_svgp_find_ci, .{ .name = "priv_ra8_svgp_find_ci" });
    @export(&reflow_svg.priv_ra8_svgp_num, .{ .name = "priv_ra8_svgp_num" });
    @export(&reflow_svg.priv_ra8_svgp_attr, .{ .name = "priv_ra8_svgp_attr" });
    @export(&reflow_svg.priv_ra8_svgp_attr_num, .{ .name = "priv_ra8_svgp_attr_num" });
    @export(&reflow_svg.priv_ra8_svgp_paint, .{ .name = "priv_ra8_svgp_paint" });
    @export(&reflow_svg.priv_ra8_svgp_attr_paint, .{ .name = "priv_ra8_svgp_attr_paint" });
    @export(&reflow_svg.priv_match_grad, .{ .name = "priv_match_grad" });
    @export(&reflow_svg.priv_ra8_svgp_resolve_fill, .{ .name = "priv_ra8_svgp_resolve_fill" });
    @export(&reflow_svg_doc.ra8_svg_is_svg, .{ .name = "ra8_svg_is_svg" });
    @export(&reflow_svg_doc.ra8_svg_image_href, .{ .name = "ra8_svg_image_href" });
    @export(&reflow_svg_doc.ra8_svg_size, .{ .name = "ra8_svg_size" });
    @export(&reflow_svg_doc.ra8_svg_render, .{ .name = "ra8_svg_render" });
    @export(&reflow_svg_path.priv_ra8_svgp_draw_path, .{ .name = "priv_ra8_svgp_draw_path" });
    @export(&reflow_svg_shape.priv_ra8_svgp_draw_rect, .{ .name = "priv_ra8_svgp_draw_rect" });
    @export(&reflow_svg_shape.priv_ra8_svgp_draw_circle, .{ .name = "priv_ra8_svgp_draw_circle" });
    @export(&reflow_svg_shape.priv_ra8_svgp_draw_line, .{ .name = "priv_ra8_svgp_draw_line" });
    @export(&reflow_svg_shape.priv_ra8_svgp_fill_poly, .{ .name = "priv_ra8_svgp_fill_poly" });
    @export(&reflow_svg_shape.priv_ra8_svgp_fill_poly_grad, .{ .name = "priv_ra8_svgp_fill_poly_grad" });
    @export(&reflow_svg_shape.priv_ra8_svgp_draw_polygon, .{ .name = "priv_ra8_svgp_draw_polygon" });
    @export(&reflow_svg_shape.priv_ra8_svgp_draw_polyline, .{ .name = "priv_ra8_svgp_draw_polyline" });
    @export(&reflow_svg_shape.priv_ra8_svgp_flatten_arc, .{ .name = "priv_ra8_svgp_flatten_arc" });
    @export(&reflow_svg_xform.priv_ra8_svgp_has_rot, .{ .name = "priv_ra8_svgp_has_rot" });
    @export(&reflow_svg_xform.priv_ra8_svgp_map_point, .{ .name = "priv_ra8_svgp_map_point" });
    @export(&reflow_svg_xform.priv_ra8_svgp_mx, .{ .name = "priv_ra8_svgp_mx" });
    @export(&reflow_svg_xform.priv_ra8_svgp_my, .{ .name = "priv_ra8_svgp_my" });
    @export(&reflow_svg_xform.priv_ra8_svgp_sx, .{ .name = "priv_ra8_svgp_sx" });
    @export(&reflow_svg_xform.priv_ra8_svgp_numf, .{ .name = "priv_ra8_svgp_numf" });
    @export(&reflow_svg_xform.priv_ra8_svgp_apply_xform, .{ .name = "priv_ra8_svgp_apply_xform" });
    @export(&reflow_tokenize_entities.priv_reflow_tok_entity_count, .{ .name = "priv_reflow_tok_entity_count" });
    @export(&reflow_tokenize_entities.priv_reflow_tok_entity_at, .{ .name = "priv_reflow_tok_entity_at" });
    @export(&reflow_tokenize_entities.priv_reflow_tok_lookup_entity, .{ .name = "priv_reflow_tok_lookup_entity" });
}
