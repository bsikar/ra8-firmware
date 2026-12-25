//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Zig reflow v2 engine backed by `apps/shared_libs/fw_layout`
//! behind the `fw_reflow` ABI.
//!
//! Uses `engine.glyphs` byte storage as a zero-heap, caller-owned `FixedArena`
//! backing buffer for `fw_layout`, requiring zero extra static SRAM/BSS and
//! supporting arbitrary concurrent `reflow_t` instances.

const std = @import("std");
const zl = @import("fw_layout");
const abi = @import("reflow_parse.zig");
const rf = @import("reflow_render_face.zig");
const img_mod = @import("reflow_image.zig");
const svg_doc = @import("reflow_svg_doc.zig");
const build_options = @import("reflow_build_options");

const ReflowEngine = abi.ReflowEngine;
const ReflowLoaderFn = abi.ReflowLoaderFn;
const StbttFontinfo = rf.StbttFontinfo;
const FontInfo = rf.StbttFontinfo;

const k_v2_magic: u64 = 0x5A4C_5632_5245_464C; // "ZLV2REFL"
const k_reflow_min_font_px: u16 = 8;
const k_reflow_max_font_px: u16 = 96;
const k_reflow_min_font_bytes: usize = 16;
const k_reflow_max_pages: usize = 256;
const k_reflow_max_images: usize = 64;
const k_reflow_max_links: usize = 255;
const k_reflow_max_link_rects: usize = 512;
const k_reflow_max_anchors: usize = 256;
const k_reflow_text_pool_bytes: usize = 65536;
const k_v2_glyph_dim_max: usize = 96;
const k_v2_alpha_threshold: u8 = 64;
const k_v2_underline_offset_px: i32 = 2;
const k_v2_max_xhtml_dupe: usize = 128 * 1024;

const k_ra8_ok: i32 = 0;
const k_ra8_err_no_mem: i32 = 0x102;
const k_ra8_err_invalid_arg: i32 = 0x103;
const k_ra8_err_invalid_state: i32 = 0x104;
const k_ra8_err_invalid_size: i32 = 0x105;
const k_ra8_err_out_of_range: i32 = 0x208;
const k_ra8_err_not_initialized: i32 = 0x10F;
const k_ra8_err_null_ptr: i32 = 0x504;

extern fn fw_ttf_get_font_offset(data: [*]const u8, index: i32) callconv(.c) i32;
extern fn fw_ttf_init_font(info: *StbttFontinfo, data: [*]const u8, data_size: i32, offset: i32) callconv(.c) i32;
extern fn fw_ttf_scale_for_pixel_height(info: *const StbttFontinfo, height: f32) callconv(.c) f32;
extern fn fw_ttf_get_codepoint_hmetrics(info: *const StbttFontinfo, codepoint: i32, advance: *i32, lsb: *i32) callconv(.c) void;
extern fn fw_ttf_get_codepoint_bitmap_box(info: *const StbttFontinfo, codepoint: i32, scale_x: f32, scale_y: f32, ix0: *i32, iy0: *i32, ix1: *i32, iy1: *i32) callconv(.c) void;
extern fn fw_ttf_make_codepoint_bitmap(info: *const StbttFontinfo, output: [*]u8, out_w: i32, out_h: i32, out_stride: i32, scale_x: f32, scale_y: f32, codepoint: i32) callconv(.c) void;
extern fn ra8_stbtt_sfnt_dir_in_bounds(data: [*]const u8, len: usize, fontstart: u32) callconv(.c) bool;

extern fn fw_gfx_pixel(x: i32, y: i32, color: u32) callconv(.c) i32;
extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
const ra8_img_probe_size = img_mod.ra8_img_probe_size;
const ra8_svg_is_svg = svg_doc.ra8_svg_is_svg;
const ra8_svg_render = svg_doc.ra8_svg_render;

const V2StateHeader = struct {
    magic: u64,
    result: zl.RenderResult,
    font: FontInfo,
    has_font: bool,
};

var s_v2_glyph_mask: [k_v2_glyph_dim_max * k_v2_glyph_dim_max]u8 = undefined;

fn stateStorageSlice(engine: *ReflowEngine) []u8 {
    const ptr: [*]u8 = @ptrCast(&engine.glyphs);
    return ptr[0..@sizeOf(@TypeOf(engine.glyphs))];
}

fn stateHeaderMut(engine: *ReflowEngine) ?struct { hdr: *V2StateHeader, arena: []u8 } {
    const raw = stateStorageSlice(engine);
    const base_addr = @intFromPtr(raw.ptr);
    const aligned_addr = std.mem.alignForward(usize, base_addr, @alignOf(V2StateHeader));
    const offset = aligned_addr - base_addr;
    if (raw.len <= @sizeOf(V2StateHeader) or offset >= raw.len - @sizeOf(V2StateHeader)) return null;
    const hdr: *V2StateHeader = @ptrFromInt(aligned_addr);
    const arena_addr = std.mem.alignForward(usize, aligned_addr + @sizeOf(V2StateHeader), 16);
    const arena_off = arena_addr - base_addr;
    if (arena_off >= raw.len) return null;
    return .{ .hdr = hdr, .arena = raw[arena_off..] };
}

fn stateHeaderConst(engine: *const ReflowEngine) ?*const V2StateHeader {
    const raw: [*]const u8 = @ptrCast(&engine.glyphs);
    const base_addr = @intFromPtr(raw);
    const aligned_addr = std.mem.alignForward(usize, base_addr, @alignOf(V2StateHeader));
    const offset = aligned_addr - base_addr;
    const total_len = @sizeOf(@TypeOf(engine.glyphs));
    if (total_len <= @sizeOf(V2StateHeader) or offset >= total_len - @sizeOf(V2StateHeader)) return null;
    const hdr: *const V2StateHeader = @ptrFromInt(aligned_addr);
    if (hdr.magic != k_v2_magic) return null;
    return hdr;
}

fn colorFromEngine(c: u32) zl.css.Color {
    return zl.css.Color.fromRgb24(@truncate(c));
}

fn colorToArgb(c: zl.css.Color) u32 {
    return (@as(u32, c.a) << 24) | (@as(u32, c.r) << 16) | (@as(u32, c.g) << 8) | @as(u32, c.b);
}

fn initV2Font(engine: *const ReflowEngine, out_font: *FontInfo) bool {
    const data = engine.font_data orelse return false;
    if (engine.font_len < k_reflow_min_font_bytes) return false;
    const off = fw_ttf_get_font_offset(data, 0);
    if (off < 0) return false;
    if (!ra8_stbtt_sfnt_dir_in_bounds(data, engine.font_len, @intCast(off))) return false;
    const font_len_i32 = std.math.cast(i32, engine.font_len) orelse return false;
    const info: *StbttFontinfo = @ptrCast(out_font);
    if (fw_ttf_init_font(info, data, font_len_i32, off) == 0) return false;
    return true;
}

fn clampAdvancePx(adv: i32, scale: f32) i32 {
    if (!std.math.isFinite(scale) or scale <= 0.0 or adv <= 0) return 1;
    const scaled = @round(@as(f32, @floatFromInt(adv)) * scale);
    if (!std.math.isFinite(scaled) or scaled <= 1.0) return 1;
    if (scaled >= 1_000_000.0) return 1_000_000;
    return @intFromFloat(scaled);
}

fn measureGlyphAdv(info: *const StbttFontinfo, scale: f32, cp: i32) i32 {
    var adv: i32 = 0;
    var lsb: i32 = 0;
    fw_ttf_get_codepoint_hmetrics(info, cp, &adv, &lsb);
    return clampAdvancePx(adv, scale);
}

const FontMeasureCtx = struct {
    font: *const FontInfo,

    fn measure(ctx_opt: ?*anyopaque, cp: u21, font_px: u16, flags: zl.display_list.FontFlags) i32 {
        if (zl.bidi.isSoftHyphen(cp) or zl.bidi.isZeroWidthSpace(cp)) return 0;
        const self: *const FontMeasureCtx = @ptrCast(@alignCast(ctx_opt orelse return 1));
        const info: *const StbttFontinfo = @ptrCast(self.font);
        const scale = fw_ttf_scale_for_pixel_height(info, @floatFromInt(@max(font_px, 1)));
        const base = measureGlyphAdv(info, scale, @intCast(cp));
        return base + @as(i32, if (flags.bold and base > 0) 1 else 0);
    }
};

noinline fn loadLoaderBytes(loader: ReflowLoaderFn, ctx: ?*anyopaque, key: []const u8) ?[]const u8 {
    if (key.len == 0 or key.len >= 256) return null;
    var key_z: [256]u8 = undefined;
    @memcpy(key_z[0..key.len], key);
    key_z[key.len] = 0;
    var bytes: [*]const u8 = undefined;
    var blen: usize = 0;
    if (loader(ctx, @ptrCast(&key_z), @intCast(key.len), &bytes, &blen) != k_ra8_ok or blen == 0) {
        return null;
    }
    return bytes[0..blen];
}

const CssLoadCtx = struct {
    engine: *const ReflowEngine,
    arena: *zl.FixedArena,

    fn load(ctx_opt: ?*anyopaque, href: []const u8) ?[]const u8 {
        const self: *CssLoadCtx = @ptrCast(@alignCast(ctx_opt orelse return null));
        const loader = self.engine.css_loader orelse return null;
        const data = loadLoaderBytes(loader, self.engine.css_loader_ctx, href) orelse return null;
        return self.arena.dupe(u8, data) catch null;
    }
};

const ImgProbeCtx = struct {
    engine: *const ReflowEngine,

    fn probe(ctx_opt: ?*anyopaque, src: []const u8) ?zl.display_list.ImageSize {
        const self: *const ImgProbeCtx = @ptrCast(@alignCast(ctx_opt orelse return null));
        const loader = self.engine.img_loader orelse return null;
        const data = loadLoaderBytes(loader, self.engine.img_loader_ctx, src) orelse return null;
        var iw: i32 = 0;
        var ih: i32 = 0;
        if (ra8_img_probe_size(data.ptr, data.len, &iw, &ih) != k_ra8_ok or iw <= 0 or ih <= 0) {
            return null;
        }
        return .{ .w = iw, .h = ih };
    }
};

fn appendPoolString(engine: *ReflowEngine, s: []const u8) ?struct { off: u32, len: u32 } {
    const used: usize = engine.text_pool_used;
    const need: usize = s.len + 1;
    if (used > k_reflow_text_pool_bytes or need > k_reflow_text_pool_bytes - used) return null;
    @memcpy(engine.text_pool[used .. used + s.len], s);
    engine.text_pool[used + s.len] = 0;
    engine.text_pool_used = @intCast(used + need);
    return .{ .off = @intCast(used), .len = @intCast(s.len) };
}

noinline fn syncEngineMetadata(engine: *ReflowEngine, dl: *const zl.DisplayList) void {
    const pcount = @min(dl.pages.items.len, k_reflow_max_pages);
    engine.page_count = @intCast(if (pcount == 0) 1 else pcount);
    for (0..engine.page_count) |i| {
        engine.pages[i] = .{ .glyph_first = 0, .glyph_count = 0 };
    }

    engine.text_pool_used = 0;
    engine.image_box_count = 0;
    engine.link_target_count = 0;
    engine.link_rect_count = 0;
    engine.anchor_count = 0;

    for (dl.link_targets.items) |lt| {
        if (engine.link_target_count >= k_reflow_max_links) break;
        const ps = appendPoolString(engine, lt.href) orelse break;
        engine.link_targets[engine.link_target_count] = .{
            .href_off = ps.off,
            .href_len = ps.len,
        };
        engine.link_target_count += 1;
    }

    for (dl.link_rects.items) |lr| {
        if (engine.link_rect_count >= k_reflow_max_link_rects) break;
        if (lr.target_index >= engine.link_target_count) continue;
        engine.link_rects[engine.link_rect_count] = .{
            .x = lr.rect.x,
            .y = lr.rect.y,
            .w = lr.rect.w,
            .h = lr.rect.h,
            .target = lr.target_index,
            .page_index = lr.page_index,
        };
        engine.link_rect_count += 1;
    }

    for (dl.anchors.items) |anc| {
        if (engine.anchor_count >= k_reflow_max_anchors) break;
        const ps = appendPoolString(engine, anc.id) orelse break;
        engine.anchors[engine.anchor_count] = .{
            .id_off = ps.off,
            .id_len = ps.len,
            .page_index = anc.page_index,
            .y = anc.y,
        };
        engine.anchor_count += 1;
    }

    for (dl.ops.items) |op| {
        if (op.kind != .image) continue;
        if (engine.image_box_count >= k_reflow_max_images) break;
        const ps = appendPoolString(engine, op.text) orelse break;
        engine.image_boxes[engine.image_box_count] = .{
            .x = op.rect.x,
            .y = op.rect.y,
            .w = op.rect.w,
            .h = op.rect.h,
            .src_off = ps.off,
            .src_len = ps.len,
            .page_index = op.page_index,
            .reserved = 0,
        };
        engine.image_box_count += 1;
    }
}

fn runV2Layout(engine: *ReflowEngine) i32 {
    const buf_ptr = engine.xhtml_buf orelse return k_ra8_err_invalid_state;
    if (engine.xhtml_len == 0) return k_ra8_err_invalid_size;

    const slot = stateHeaderMut(engine) orelse return k_ra8_err_no_mem;
    slot.hdr.magic = 0;
    slot.hdr.font = std.mem.zeroes(FontInfo);
    slot.hdr.has_font = initV2Font(engine, &slot.hdr.font);

    var arena = zl.FixedArena.init(slot.arena);
    const raw_xhtml = buf_ptr[0..engine.xhtml_len];
    const xhtml_src: []const u8 = if (raw_xhtml.len <= k_v2_max_xhtml_dupe)
        (arena.dupe(u8, raw_xhtml) catch return k_ra8_err_no_mem)
    else
        raw_xhtml;

    var measurer_ctx = FontMeasureCtx{ .font = &slot.hdr.font };
    var css_ctx = CssLoadCtx{ .engine = engine, .arena = &arena };
    var img_ctx = ImgProbeCtx{ .engine = engine };

    const doc = zl.xhtml.parse(&arena, xhtml_src) catch return k_ra8_err_no_mem;
    var sheet: zl.Stylesheet = .{};
    for (doc.stylesheet_hrefs) |href| {
        if (CssLoadCtx.load(&css_ctx, href)) |ext_css| {
            sheet.parseAppend(&arena, ext_css) catch return k_ra8_err_no_mem;
        }
    }
    for (doc.style_blocks) |blk| {
        sheet.parseAppend(&arena, blk) catch return k_ra8_err_no_mem;
    }

    const layout_cfg: zl.LayoutConfig = .{
        .viewport_w = @intCast(engine.viewport_w),
        .viewport_h = @intCast(engine.viewport_h),
        .defaults = .{
            .font_px = engine.font_px,
            .body_color = colorFromEngine(engine.body_color),
            .link_color = colorFromEngine(engine.link_color),
        },
        .measurer = if (slot.hdr.has_font)
            .{ .ctx = &measurer_ctx, .measure_cp_fn = FontMeasureCtx.measure }
        else
            .{},
        .prober = .{ .ctx = &img_ctx, .probe_fn = ImgProbeCtx.probe },
    };

    const dl = zl.layout.layoutDocument(&arena, &doc, &sheet, layout_cfg) catch return k_ra8_err_no_mem;
    slot.hdr.result = .{
        .document = doc,
        .stylesheet = sheet,
        .display_list = dl,
        .arena_used_bytes = arena.used(),
        .arena_high_water_bytes = arena.highWater(),
    };
    slot.hdr.magic = k_v2_magic;
    engine.glyph_count = 0;
    syncEngineMetadata(engine, &slot.hdr.result.display_list);
    return k_ra8_ok;
}

fn renderTextOp(font: *const FontInfo, op: zl.display_list.PaintOp, ox: i32, oy: i32) void {
    const info: *const StbttFontinfo = @ptrCast(font);
    const px = @max(op.font_px, 1);
    const scale = fw_ttf_scale_for_pixel_height(info, @floatFromInt(px));
    const col = colorToArgb(op.color);
    var pen_x = op.rect.x + ox;
    const base_y = op.baseline_y + oy;

    var pos: usize = 0;
    while (pos < op.text.len) {
        const d = zl.bidi.decodeUtf8(op.text, pos);
        if (d.len == 0) break;
        pos += d.len;
        if (zl.bidi.isSoftHyphen(d.cp) or zl.bidi.isZeroWidthSpace(d.cp)) continue;

        const adv_px = measureGlyphAdv(info, scale, @intCast(d.cp));

        var ix0: i32 = 0;
        var iy0: i32 = 0;
        var ix1: i32 = 0;
        var iy1: i32 = 0;
        fw_ttf_get_codepoint_bitmap_box(info, @intCast(d.cp), scale, scale, &ix0, &iy0, &ix1, &iy1);
        const bw64 = @as(i64, ix1) - @as(i64, ix0);
        const bh64 = @as(i64, iy1) - @as(i64, iy0);
        if (bw64 > 0 and bh64 > 0 and bw64 <= k_v2_glyph_dim_max and bh64 <= k_v2_glyph_dim_max) {
            const bw: i32 = @intCast(bw64);
            const bh: i32 = @intCast(bh64);
            const wu: usize = @intCast(bw64);
            const hu: usize = @intCast(bh64);
            fw_ttf_make_codepoint_bitmap(info, &s_v2_glyph_mask, bw, bh, bw, scale, scale, @intCast(d.cp));
            var r: usize = 0;
            while (r < hu) : (r += 1) {
                var c: usize = 0;
                while (c < wu) : (c += 1) {
                    if (s_v2_glyph_mask[r * wu + c] >= k_v2_alpha_threshold) {
                        _ = fw_gfx_pixel(pen_x + ix0 + @as(i32, @intCast(c)), base_y + iy0 + @as(i32, @intCast(r)), col);
                    }
                }
            }
        }
        if (op.flags.underline) {
            const uy = base_y + k_v2_underline_offset_px;
            var ux: i32 = 0;
            while (ux < adv_px) : (ux += 1) {
                _ = fw_gfx_pixel(pen_x + ux, uy, col);
            }
        }
        pen_x +|= adv_px;
    }
}

fn renderImageOp(engine: *const ReflowEngine, op: zl.display_list.PaintOp, ox: i32, oy: i32) void {
    const loader = engine.img_loader orelse return;
    const data = loadLoaderBytes(loader, engine.img_loader_ctx, op.text) orelse return;
    const bx = op.rect.x + ox;
    const by = op.rect.y + oy;
    if (ra8_svg_is_svg(data.ptr, data.len)) {
        _ = ra8_svg_render(data.ptr, data.len, bx, by, op.rect.w, op.rect.h);
        return;
    }
    const arena = engine.img_arena orelse return;
    _ = img_mod.ra8_img_decode_blit(@ptrCast(@alignCast(arena)), data.ptr, data.len, bx, by, op.rect.w, op.rect.h, null, null);
}

fn renderPageV2(engine: *const ReflowEngine, page_idx: u32, ox: i32, oy: i32) i32 {
    if (engine.in_use == 0) return k_ra8_err_not_initialized;
    if (page_idx >= engine.page_count) return k_ra8_err_out_of_range;
    const hdr = stateHeaderConst(engine) orelse return k_ra8_ok;
    const ops = hdr.result.display_list.pageOps(page_idx);

    for (ops) |op| {
        switch (op.kind) {
            .fill_rect => {
                if (op.color.a > 0 and op.rect.w > 0 and op.rect.h > 0) {
                    _ = fw_gfx_rect(op.rect.x + ox, op.rect.y + oy, op.rect.w, op.rect.h, colorToArgb(op.color), true);
                }
            },
            .border_rect => {
                if (op.color.a > 0 and op.rect.w > 0 and op.rect.h > 0) {
                    const col = colorToArgb(op.color);
                    const bx = op.rect.x + ox;
                    const by = op.rect.y + oy;
                    if (op.border_top > 0) _ = fw_gfx_rect(bx, by, op.rect.w, op.border_top, col, true);
                    if (op.border_bottom > 0) _ = fw_gfx_rect(bx, by + op.rect.h - @as(i32, op.border_bottom), op.rect.w, op.border_bottom, col, true);
                    if (op.border_left > 0) _ = fw_gfx_rect(bx, by, op.border_left, op.rect.h, col, true);
                    if (op.border_right > 0) _ = fw_gfx_rect(bx + op.rect.w - @as(i32, op.border_right), by, op.border_right, op.rect.h, col, true);
                }
            },
            .rule => {
                if (op.color.a > 0 and op.rect.w > 0) {
                    _ = fw_gfx_rect(op.rect.x + ox, op.rect.y + oy, op.rect.w, @max(1, op.rect.h), colorToArgb(op.color), true);
                }
            },
            .text_run, .list_marker => {
                if (hdr.has_font) {
                    renderTextOp(&hdr.font, op, ox, oy);
                }
            },
            .image => renderImageOp(engine, op, ox, oy),
        }
    }
    return k_ra8_ok;
}

pub fn reflow_init(
    viewport_w: u16,
    viewport_h: u16,
    font_data: ?[*]const u8,
    font_len: usize,
    font_px: u16,
    body_color: u32,
    link_color: u32,
    out_engine: ?*ReflowEngine,
) callconv(.c) i32 {
    const fdata = font_data orelse return k_ra8_err_null_ptr;
    const eng = out_engine orelse return k_ra8_err_null_ptr;
    @memset(@as([*]u8, @ptrCast(eng))[0..@sizeOf(ReflowEngine)], 0);
    if ((viewport_w == 0) or (viewport_h == 0) or
        (font_px < k_reflow_min_font_px) or (font_px > k_reflow_max_font_px))
    {
        return k_ra8_err_invalid_arg;
    }
    if (font_len < k_reflow_min_font_bytes) {
        return k_ra8_err_invalid_size;
    }
    eng.viewport_w = viewport_w;
    eng.viewport_h = viewport_h;
    eng.font_px = font_px;
    eng.body_color = body_color;
    eng.link_color = link_color;
    eng.font_data = fdata;
    eng.font_len = font_len;
    eng.in_use = 1;
    return k_ra8_ok;
}

pub fn reflow_close(engine: ?*ReflowEngine) callconv(.c) i32 {
    const eng = engine orelse return k_ra8_err_null_ptr;
    if (eng.in_use == 0) return k_ra8_err_not_initialized;
    if (stateHeaderMut(eng)) |slot| {
        slot.hdr.magic = 0;
    }
    eng.in_use = 0;
    eng.page_count = 0;
    eng.glyph_count = 0;
    eng.token_count = 0;
    eng.text_pool_used = 0;
    eng.image_box_count = 0;
    eng.link_target_count = 0;
    eng.link_rect_count = 0;
    eng.anchor_count = 0;
    eng.xhtml_buf = null;
    eng.xhtml_len = 0;
    return k_ra8_ok;
}

pub fn reflow_layout_chapter(
    engine: ?*ReflowEngine,
    xhtml_buf: ?[*]const u8,
    xhtml_len: usize,
    out_total_pages: ?*u32,
) callconv(.c) i32 {
    const eng = engine orelse return k_ra8_err_null_ptr;
    if (eng.in_use == 0) return k_ra8_err_not_initialized;
    const xbuf = xhtml_buf orelse return k_ra8_err_null_ptr;
    const out_pages = out_total_pages orelse return k_ra8_err_null_ptr;
    if (xhtml_len == 0) return k_ra8_err_invalid_size;
    out_pages.* = 0;
    eng.xhtml_buf = xbuf;
    eng.xhtml_len = xhtml_len;
    const err = runV2Layout(eng);
    if (err != k_ra8_ok) return err;
    out_pages.* = eng.page_count;
    return k_ra8_ok;
}

pub fn reflow_get_page_count(engine: ?*const ReflowEngine, out_count: ?*u32) callconv(.c) i32 {
    const eng = engine orelse return k_ra8_err_null_ptr;
    if (eng.in_use == 0) return k_ra8_err_not_initialized;
    const out = out_count orelse return k_ra8_err_null_ptr;
    out.* = eng.page_count;
    return k_ra8_ok;
}

pub fn reflow_set_font_size(engine: ?*ReflowEngine, new_font_px: u16) callconv(.c) i32 {
    const eng = engine orelse return k_ra8_err_null_ptr;
    if (eng.in_use == 0) return k_ra8_err_not_initialized;
    if ((new_font_px < k_reflow_min_font_px) or (new_font_px > k_reflow_max_font_px)) {
        return k_ra8_err_invalid_arg;
    }
    if (eng.xhtml_buf == null or eng.xhtml_len == 0) return k_ra8_err_invalid_state;
    eng.font_px = new_font_px;
    return runV2Layout(eng);
}

pub fn reflow_parse_xhtml(engine: ?*ReflowEngine, xhtml_buf: ?[*]const u8, xhtml_len: usize) callconv(.c) i32 {
    const eng = engine orelse return k_ra8_err_null_ptr;
    if (eng.in_use == 0) return k_ra8_err_not_initialized;
    if (xhtml_buf == null) return k_ra8_err_null_ptr;
    if (xhtml_len == 0) return k_ra8_err_invalid_size;
    eng.xhtml_buf = xhtml_buf;
    eng.xhtml_len = xhtml_len;
    return k_ra8_ok;
}

pub fn reflow_run_layout(engine: ?*ReflowEngine) callconv(.c) i32 {
    const eng = engine orelse return k_ra8_err_null_ptr;
    if (eng.in_use == 0) return k_ra8_err_not_initialized;
    return runV2Layout(eng);
}

pub fn reflow_render_page(engine: ?*const ReflowEngine, page_idx: u32, framebuffer: ?*anyopaque) callconv(.c) i32 {
    _ = framebuffer;
    const eng = engine orelse return k_ra8_err_null_ptr;
    return renderPageV2(eng, page_idx, 0, 0);
}

pub fn reflow_render_page_at(engine: ?*const ReflowEngine, page_idx: u32, origin_x: i32, origin_y: i32) callconv(.c) i32 {
    const eng = engine orelse return k_ra8_err_null_ptr;
    return renderPageV2(eng, page_idx, origin_x, origin_y);
}

pub fn reflow_v2_digest64(engine: ?*const ReflowEngine) callconv(.c) u64 {
    const eng = engine orelse return 0;
    if (eng.in_use == 0) return 0;
    const hdr = stateHeaderConst(eng) orelse return 0;
    return hdr.result.display_list.digest64();
}

comptime {
    if (build_options.emit_c_abi and build_options.reflow_v2_engine) {
        @export(&reflow_init, .{ .name = "reflow_init" });
        @export(&reflow_close, .{ .name = "reflow_close" });
        @export(&reflow_layout_chapter, .{ .name = "reflow_layout_chapter" });
        @export(&reflow_get_page_count, .{ .name = "reflow_get_page_count" });
        @export(&reflow_set_font_size, .{ .name = "reflow_set_font_size" });
        @export(&reflow_parse_xhtml, .{ .name = "reflow_parse_xhtml" });
        @export(&reflow_run_layout, .{ .name = "reflow_run_layout" });
        @export(&reflow_render_page, .{ .name = "reflow_render_page" });
        @export(&reflow_render_page_at, .{ .name = "reflow_render_page_at" });
        @export(&reflow_v2_digest64, .{ .name = "reflow_v2_digest64" });
    }
}

test "reflow_v2_zig clampAdvancePx guards NaN, Inf, negative and overflow" {
    const testing = std.testing;
    try testing.expectEqual(@as(i32, 1), clampAdvancePx(500, std.math.nan(f32)));
    try testing.expectEqual(@as(i32, 1), clampAdvancePx(500, std.math.inf(f32)));
    try testing.expectEqual(@as(i32, 1), clampAdvancePx(500, -std.math.inf(f32)));
    try testing.expectEqual(@as(i32, 1), clampAdvancePx(-50, 1.0));
    try testing.expectEqual(@as(i32, 1), clampAdvancePx(500, -1.0));
    try testing.expectEqual(@as(i32, 1_000_000), clampAdvancePx(std.math.maxInt(i32), 100.0));
    try testing.expectEqual(@as(i32, 12), clampAdvancePx(24, 0.5));
}
