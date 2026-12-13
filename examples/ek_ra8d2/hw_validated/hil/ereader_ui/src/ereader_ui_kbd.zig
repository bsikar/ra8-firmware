//! On-screen keyboard + low-battery nag overlay rendering for ereader_ui.

const std = @import("std");
const abi = @import("ui_abi.zig");
const state = @import("ui_state.zig");
const screens = @import("ereader_ui_screens.zig");

const k_er_kbd_glyph_w: i32 = 8;
const k_er_kbd_glyph_h: i32 = 16;
const k_er_kbd_qlabel: i32 = 72;
const k_er_kbd_gap: i32 = 6;
const k_er_kbd_radius: i32 = 10;
const k_er_kbd_shadow_dy: i32 = 3;

const k_er_ico_aw: i32 = 11;
const k_er_ico_atop: i32 = 12;
const k_er_ico_abot: i32 = 2;
const k_er_ico_sw: i32 = 3;
const k_er_ico_sbot: i32 = 11;
const k_er_ico_dw: i32 = 14;
const k_er_ico_dh: i32 = 9;
const k_er_ico_dx: i32 = 5;
const k_er_ico_dxo: i32 = 4;
const k_er_ico_rw: i32 = 11;
const k_er_ico_rh: i32 = 10;
const k_er_ico_rah: i32 = 6;

const k_er_kbd_bg: u32 = 0xCCCCCC;
const k_er_kbd_keylt: u32 = 0xFFFFFF;
const k_er_kbd_keydk: u32 = 0xAAAAAA;
const k_er_kbd_keysh: u32 = 0x909090;

fn kbdLabel(idx: u8, scratch: *[8]u8) [*:0]const u8 {
    return switch (state.s_kb.keys[idx].kind) {
        abi.k_ra8_kbd_key_space => "space",
        abi.k_ra8_kbd_key_layer => if (state.s_kb.keys[idx].aux == abi.k_ra8_kbd_layer_numbers)
            "123"
        else if (state.s_kb.keys[idx].aux == abi.k_ra8_kbd_layer_symbols)
            "#+="
        else
            "ABC",
        else => blk: {
            scratch[0] = abi.ra8_kbd_key_glyph(&state.s_kb, idx);
            scratch[1] = 0;
            break :blk @ptrCast(scratch);
        },
    };
}

fn roundRect(x: i32, y: i32, w: i32, h: i32, c: u32) void {
    const r = k_er_kbd_radius;
    _ = abi.ra8_gfx_rect(x + r, y, w - (2 * r), h, c, true);
    _ = abi.ra8_gfx_rect(x, y + r, w, h - (2 * r), c, true);
    _ = abi.ra8_gfx_circle(x + r, y + r, r, c, true);
    _ = abi.ra8_gfx_circle((x + w - r) - 1, y + r, r, c, true);
    _ = abi.ra8_gfx_circle(x + r, (y + h - r) - 1, r, c, true);
    _ = abi.ra8_gfx_circle((x + w - r) - 1, (y + h - r) - 1, r, c, true);
}

fn triUp(cx: i32, ay: i32, by: i32, hw: i32, c: u32) void {
    const span = by - ay;
    var y = ay;
    while (y <= by) : (y += 1) {
        const half = if (span > 0) @divTrunc(hw * (y - ay), span) else hw;
        _ = abi.ra8_gfx_line(cx - half, y, cx + half, y, c);
    }
}

fn iconShift(cx: i32, cy: i32, c: u32) void {
    triUp(cx, cy - k_er_ico_atop, cy - k_er_ico_abot, k_er_ico_aw, c);
    _ = abi.ra8_gfx_rect(cx - k_er_ico_sw, cy - k_er_ico_abot, 2 * k_er_ico_sw, k_er_ico_abot + k_er_ico_sbot, c, true);
}

fn iconDelete(cx: i32, cy: i32, c: u32) void {
    const w = k_er_ico_dw;
    const h = k_er_ico_dh;
    const tx = (cx - w) + h;
    _ = abi.ra8_gfx_line(cx - w, cy, tx, cy - h, c);
    _ = abi.ra8_gfx_line(tx, cy - h, cx + w, cy - h, c);
    _ = abi.ra8_gfx_line(cx + w, cy - h, cx + w, cy + h, c);
    _ = abi.ra8_gfx_line(cx + w, cy + h, tx, cy + h, c);
    _ = abi.ra8_gfx_line(tx, cy + h, cx - w, cy, c);
    const xo = k_er_ico_dxo;
    const xe = k_er_ico_dx;
    _ = abi.ra8_gfx_line((cx + xo) - xe, cy - xe, cx + xo + xe, cy + xe, c);
    _ = abi.ra8_gfx_line(cx + xo + xe, cy - xe, (cx + xo) - xe, cy + xe, c);
}

fn iconReturn(cx: i32, cy: i32, c: u32) void {
    const w = k_er_ico_rw;
    const a = k_er_ico_rah;
    _ = abi.ra8_gfx_line(cx + w, cy - k_er_ico_rh, cx + w, cy, c);
    _ = abi.ra8_gfx_line(cx + w, cy, cx - w, cy, c);
    _ = abi.ra8_gfx_line(cx - w, cy, (cx - w) + a, cy - a, c);
    _ = abi.ra8_gfx_line(cx - w, cy, (cx - w) + a, cy + a, c);
}

fn keyIsSpecial(kind: u8) bool {
    return kind != abi.k_ra8_kbd_key_char and kind != abi.k_ra8_kbd_key_space;
}

fn drawKeyLabel(idx: u8, kx: i32, ky: i32, kw: i32, kh: i32, fill: u32) void {
    var scratch: [8]u8 = @splat(0);
    const lab = kbdLabel(idx, &scratch);
    const lw: i32 = @as(i32, @intCast(std.mem.len(lab))) * k_er_kbd_glyph_w;
    const lx = kx + @divTrunc(kw - lw, 2);
    const ly = ky + @divTrunc(kh - k_er_kbd_glyph_h, 2);
    _ = abi.ra8_gfx_text_out(lx, ly, lab, &abi.ra8_gfx_font_8x16, abi.k_er_ink, fill);
}

fn drawKey(idx: u8) void {
    const r = state.s_kb.keys[idx].rect;
    const g = k_er_kbd_gap;
    const kx = r.x + g;
    const ky = r.y + g;
    const kw = r.w - (2 * g);
    const kh = r.h - (2 * g);
    const kind = state.s_kb.keys[idx].kind;
    const special = keyIsSpecial(kind);
    const sh_on = kind == abi.k_ra8_kbd_key_shift and state.s_kb.shift;
    const fill = if (special and !sh_on) k_er_kbd_keydk else k_er_kbd_keylt;
    roundRect(kx, ky + k_er_kbd_shadow_dy, kw, kh, k_er_kbd_keysh);
    roundRect(kx, ky, kw, kh, fill);

    const cx = kx + @divTrunc(kw, 2);
    const cy = ky + @divTrunc(kh, 2);
    switch (kind) {
        abi.k_ra8_kbd_key_shift => iconShift(cx, cy, abi.k_er_ink),
        abi.k_ra8_kbd_key_backspace => iconDelete(cx, cy, abi.k_er_ink),
        abi.k_ra8_kbd_key_enter => iconReturn(cx, cy, abi.k_er_ink),
        else => drawKeyLabel(idx, kx, ky, kw, kh, fill),
    }
}

fn kbdSearchRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    const qy = abi.k_er_statusbar_h + abi.k_er_text_pad;
    screens.textLeft(abi.k_er_pad_ui, qy, "Search:", abi.k_er_ink_muted);
    const shown: [*:0]const u8 = if (state.s_query.len > 0) @ptrCast(&state.s_query.buf) else state.k_er_search_hint;
    screens.textLeft(abi.k_er_pad_ui + k_er_kbd_qlabel, qy, shown, abi.k_er_ink);
}

fn kbdKeysRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    const band_y = abi.k_er_statusbar_h + abi.k_er_toolbar_h;
    _ = abi.ra8_gfx_rect(0, band_y, state.s_fb.width_px, @as(i32, state.s_fb.height_px) - band_y, k_er_kbd_bg, true);

    const ky = band_y + abi.k_er_pad_ui;
    const frame: abi.Ra8UiRect = .{
        .x = abi.k_er_pad_ui,
        .y = ky,
        .w = @as(i32, state.s_fb.width_px) - (2 * abi.k_er_pad_ui),
        .h = @as(i32, state.s_fb.height_px) - ky - abi.k_er_pad_ui,
    };
    _ = abi.ra8_kbd_layout_init(&state.s_kb, &frame);

    state.s_target_count = 0;
    for (0..state.s_kb.count) |i| {
        const idx: u8 = @intCast(i);
        drawKey(idx);
        if (state.s_target_count < abi.k_er_max_targets) {
            state.s_targets[state.s_target_count] = .{
                .rect = state.s_kb.keys[idx].rect,
                .action_id = abi.k_er_act_key_base + idx,
                .reserved = 0,
            };
            state.s_target_count += 1;
        }
    }
}

const k_er_kbd_search_vt: abi.Ra8WidgetVtable = .{ .render = kbdSearchRender };
const k_er_kbd_keys_vt: abi.Ra8WidgetVtable = .{ .render = kbdKeysRender };

pub fn renderKeyboard() void {
    _ = abi.ra8_gfx_clear(abi.k_er_paper);
    const frame: abi.Ra8UiRect = .{ .x = 0, .y = 0, .w = state.s_fb.width_px, .h = state.s_fb.height_px };
    var bands: [2]abi.Ra8Widget = @splat(.{});
    bands[0].vt = &k_er_kbd_search_vt;
    bands[0].fixed = @intCast(abi.k_er_statusbar_h + abi.k_er_toolbar_h);
    bands[0].visible = true;
    bands[1].vt = &k_er_kbd_keys_vt;
    bands[1].flex = 1;
    bands[1].visible = true;
    var band_scratch: [3]abi.Ra8Box = @splat(.{});
    _ = abi.ra8_widget_layout_stack(&bands, 2, &frame, abi.k_ra8_widget_axis_col, 0, 0, &band_scratch, 3);
    _ = abi.ra8_widget_invalidate(&bands[0], abi.k_ra8_widget_refresh_quality);
    _ = abi.ra8_widget_invalidate(&bands[1], abi.k_ra8_widget_refresh_quality);
    _ = abi.ra8_widget_render_dirty(&bands, 2);
}

fn appendPct(buf: []u8, pos: *usize, v_in: u8) void {
    var tmp: [abi.k_er_nag_dec_max]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0 and n < abi.k_er_nag_dec_max) {
        tmp[n] = '0' + (v % abi.k_er_nag_dec_ten);
        n += 1;
        v /= abi.k_er_nag_dec_ten;
    }
    var i: usize = 0;
    while (i < n and pos.* < buf.len - 1) : (i += 1) {
        buf[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
    if (pos.* < buf.len - 1) {
        buf[pos.*] = '%';
        pos.* += 1;
    }
    buf[pos.*] = 0;
}

fn appendStr(buf: []u8, pos: *usize, s: []const u8) void {
    for (s) |ch| {
        if (pos.* >= buf.len - 1) break;
        buf[pos.*] = ch;
        pos.* += 1;
    }
    buf[pos.*] = 0;
}

pub fn nagRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    if (state.s_batt_nag == abi.k_ra8_batt_nag_none) return;
    const crit = state.s_batt_nag == abi.k_ra8_batt_nag_critical;
    const bg = if (crit) abi.k_er_nag_crit_bg else abi.k_er_nag_low_bg;
    const x = abi.k_er_nag_margin;
    const bw: i32 = @as(i32, state.s_fb.width_px) - (2 * abi.k_er_nag_margin);
    _ = abi.ra8_gfx_rect(x, abi.k_er_nag_top, bw, abi.k_er_nag_h, bg, true);
    _ = abi.ra8_gfx_rect(x, abi.k_er_nag_top, bw, abi.k_er_nag_h, abi.k_er_ink, false);
    var line: [abi.k_er_nag_line_max]u8 = undefined;
    var pos: usize = 0;
    appendStr(&line, &pos, if (crit) "Battery critical " else "Low battery ");
    appendPct(&line, &pos, state.s_batt_soc);
    appendStr(&line, &pos, "  (tap to dismiss)");
    _ = abi.ra8_gfx_text_out(
        x + abi.k_er_nag_text_dx,
        abi.k_er_nag_top + abi.k_er_nag_text_dy,
        @ptrCast(&line),
        &abi.ra8_gfx_font_8x16,
        abi.k_er_nag_text,
        bg,
    );
}
