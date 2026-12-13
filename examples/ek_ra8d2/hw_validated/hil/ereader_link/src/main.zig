//! Headless on-silicon HIL gate for in-content hyperlink navigation.

const std = @import("std");
const abi = @import("reflow_abi.zig");
extern const k_ahem_ttf: u8;
extern const k_ahem_ttf_len: u32;

const k_ra8_ok: u32 = 0;
const k_reflow_href_empty: u8 = 0;
const k_reflow_href_fragment: u8 = 1;
const k_reflow_href_chapter: u8 = 2;
const k_reflow_href_chapter_fragment: u8 = 3;

const k_lk_view_w: u16 = 280;
const k_lk_view_h: u16 = 360;
const k_lk_font_px: u16 = 16;
const k_lk_ink: u32 = 0xFF101010;
const k_lk_link_col: u32 = 0xFF2A52BE;
const k_lk_uart_baud: u32 = 115200;
const k_lk_fnv_offset: u32 = 2166136261;
const k_lk_fnv_prime: u32 = 16777619;

const k_lk_chapter =
    "<html><body><h1>Chapter One</h1>" ++
    "<p>Jump to the <a href=\"ch2.xhtml\">next chapter</a> or skip to the " ++
    "<a href=\"#foot\">footnote</a> below for the citation.</p>" ++
    "<p>Body paragraph with enough words to occupy a couple of lines so the " ++
    "layout has real content to paginate around the links.</p>" ++
    "<p id=\"foot\">Footnote: this is the cited reference text.</p></body></html>";

extern fn ra8_board_bringup(cfg: *const abi.BringupCfg, out: *abi.BringupOut) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32;
extern fn ra8_isr_globals_enable() void;
extern fn reflow_init(
    viewport_w: u16,
    viewport_h: u16,
    font_data: [*]const u8,
    font_len: usize,
    font_px: u16,
    body_color: u32,
    link_color: u32,
    out_engine: *abi.Reflow,
) u32;
extern fn reflow_layout_chapter(
    engine: *abi.Reflow,
    xhtml_buf: [*]const u8,
    xhtml_len: usize,
    out_total_pages: *u32,
) u32;
extern fn reflow_hit_test_link(
    engine: *const abi.Reflow,
    page_idx: u32,
    x: i32,
    y: i32,
    out_href_off: *u32,
    out_href_len: *u32,
) u32;
extern fn reflow_href_split(
    href: [*]const u8,
    len: u32,
    out_kind: *u8,
    out_path_len: *u32,
    out_frag_off: *u32,
    out_frag_len: *u32,
) u32;
extern fn reflow_find_anchor(
    engine: *const abi.Reflow,
    id: [*]const u8,
    id_len: u32,
    out_page: *u32,
) u32;

var s_engine: abi.Reflow = .{};

fn print(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt(msg: []const u8) noreturn {
    print(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn printHex(value: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    print(&buf);
}

fn printUint(v_in: u32) void {
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (v > 0 and n < 10) {
        buf[n] = @intCast('0' + (v % 10));
        n += 1;
        v /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        print(buf[n - 1 - i ..][0..1]);
    }
}

fn geomHash() u32 {
    const rects = s_engine.link_rects[0..s_engine.link_rect_count];
    const bytes = std.mem.sliceAsBytes(rects);
    var hsh: u32 = k_lk_fnv_offset;
    for (bytes) |b| {
        hsh = (hsh ^ b) *% k_lk_fnv_prime;
    }
    return hsh;
}

fn probeRect(idx: u32, out_cross: *bool, out_frag: *bool) void {
    const rect = &s_engine.link_rects[idx];
    const cx = rect.x + @divTrunc(rect.w, 2);
    const cy = rect.y + @divTrunc(rect.h, 2);
    var off: u32 = 0;
    var len: u32 = 0;
    if (reflow_hit_test_link(&s_engine, rect.page_index, cx, cy, &off, &len) != k_ra8_ok) {
        return;
    }
    var kind: u8 = k_reflow_href_empty;
    var pl: u32 = 0;
    var fo: u32 = 0;
    var fl: u32 = 0;
    if (reflow_href_split(@ptrCast(&s_engine.text_pool[off]), len, &kind, &pl, &fo, &fl) != k_ra8_ok) {
        return;
    }
    if (kind == k_reflow_href_chapter or kind == k_reflow_href_chapter_fragment) {
        out_cross.* = true;
    }
    if (kind == k_reflow_href_fragment) {
        out_frag.* = true;
    }
}

export fn main() callconv(.c) void {
    const bringup_cfg: abi.BringupCfg = .{ .console_baud = k_lk_uart_baud };
    var bringup_out: abi.BringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        panicHalt("ereader-link-hil: FAIL init\r\n");
    }
    ra8_isr_globals_enable();
    print("ereader-link-hil: boot\r\n");

    if (reflow_init(
        k_lk_view_w,
        k_lk_view_h,
        @ptrCast(&k_ahem_ttf),
        k_ahem_ttf_len,
        k_lk_font_px,
        k_lk_ink,
        k_lk_link_col,
        &s_engine,
    ) != k_ra8_ok) {
        panicHalt("ereader-link-hil: FAIL init\r\n");
    }
    var pages: u32 = 0;
    if (reflow_layout_chapter(&s_engine, k_lk_chapter.ptr, k_lk_chapter.len, &pages) != k_ra8_ok) {
        panicHalt("ereader-link-hil: FAIL layout\r\n");
    }

    var cross = false;
    var frag = false;
    for (0..s_engine.link_rect_count) |i| {
        probeRect(@intCast(i), &cross, &frag);
    }

    var apage: u32 = 0;
    if (reflow_find_anchor(&s_engine, "foot", 4, &apage) != k_ra8_ok) {
        apage = k_lk_view_h;
    }

    print("ereader-link-hil: links=");
    printUint(s_engine.link_target_count);
    print(" cross=");
    print(if (cross) "Y" else "N");
    print(" frag=");
    print(if (frag) "Y" else "N");
    print(" apage=");
    printUint(apage);
    print(" geom=");
    printHex(geomHash());
    print("\r\n");

    while (true) {
        asm volatile ("wfi");
    }
}
