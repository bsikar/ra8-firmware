//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Headless on-silicon HIL gate for the e-reader chrome render pipeline.
//! [Ring 6 / APP] {World: S}

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const gfx = @import("fw_gfx");
const box = @import("fw_box");

const k_ra8_ok: u16 = 0;
const k_ra8_gfx_format_rgb565: u8 = 2;
const k_ra8_box_stack_v: u8 = 0;
const k_ra8_box_grid: u8 = 2;
const k_ra8_box_leaf: u8 = 3;
const k_ra8_box_none: i16 = -1;
const k_ra8_box_no_colour: u32 = 0;

const k_ch_fb_w: u32 = 320;
const k_ch_fb_h: u32 = 240;
const k_ch_uart_baud: u32 = 115200;
const k_ch_max_nodes: usize = 16;
const k_ch_cell_count: usize = 4;
const k_ch_status_h: i16 = 28;
const k_ch_root_pad: i16 = 8;
const k_ch_grid_pad: i16 = 6;
const k_ch_grid_gap: i16 = 8;
const k_ch_cell_pad: i16 = 8;
const k_ch_border_w: i16 = 1;
const k_ch_fnv_offset: u32 = 2166136261;
const k_ch_fnv_prime: u32 = 16777619;
const k_ch_hex_nibbles: usize = 8;
const k_ch_dec_ten: usize = 10;

const k_ch_col_page: u32 = 0xF4F0E8;
const k_ch_col_bar: u32 = 0x303860;
const k_ch_col_bar_tx: u32 = 0xFFFFFF;
const k_ch_col_cell: u32 = 0xC8D8F0;
const k_ch_col_edge: u32 = 0x283048;
const k_ch_col_ink: u32 = 0x101010;

const Ra8BoardBringupCfg = board.bringup.Cfg;

const Ra8BoardBringupOut = board.bringup.Rates;

const Ra8UiRect = box.Rect;
const Ra8Box = box.Node;
const Ra8BoxTree = box.Tree;

var s_framebuffer: [k_ch_fb_h * k_ch_fb_w]u16 = @splat(0);
var s_box_nodes: [k_ch_max_nodes]Ra8Box = @splat(.{});
var s_label: [k_ch_max_nodes]?[:0]const u8 = @splat(null);

const k_ch_titles = [k_ch_cell_count][:0]const u8{
    "Frankenstein",
    "Moby Dick",
    "Walden",
    "The Odyssey",
};

const k_msg_boot = "ereader-hil: boot\r\n";
const k_msg_fail = "ereader-hil: FAIL init\r\n";
const k_msg_pre = "ereader-hil: chrome boxes=";
const k_msg_crc = " crc=";
const k_msg_eol = "\r\n";

const fw_gfx_font_8x16 = gfx.font.font_8x16;

fn chPrint(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn chPanicHalt() noreturn {
    chPrint(k_msg_fail);
    while (true) {
        asm volatile ("wfi");
    }
}

fn chPrintHex(value: u32) void {
    var buf: [k_ch_hex_nibbles]u8 = undefined;
    for (0..k_ch_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_ch_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @truncate((value >> shift) & 0xF);
        buf[i] = if (nib < 10) '0' + nib else 'A' + (nib - 10);
    }
    chPrint(&buf);
}

fn chPrintUint(val_in: u32) void {
    var value = val_in;
    var buf: [k_ch_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_ch_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        chPrint(buf[n - 1 - i .. n - i]);
    }
}

fn buildChrome(tree: *Ra8BoxTree) usize {
    s_label = @splat(null);
    tree.* = box.Tree.init(&s_box_nodes) catch chPanicHalt();
    const root = tree.add(null, .{
        .kind = .stack_v,
        .pad = k_ch_root_pad,
        .gap = k_ch_root_pad,
        .flex = 1,
        .fill = k_ch_col_page,
    }) catch chPanicHalt();

    const bar = tree.add(root, .{
        .kind = .leaf,
        .fixed = k_ch_status_h,
        .fill = k_ch_col_bar,
    }) catch chPanicHalt();
    s_label[bar] = "Library";

    const grid = tree.add(root, .{
        .kind = .grid,
        .grid_cols = 2,
        .flex = 1,
        .pad = k_ch_grid_pad,
        .gap = k_ch_grid_gap,
    }) catch chPanicHalt();

    for (0..k_ch_cell_count) |i| {
        const cell = tree.add(grid, .{
            .kind = .leaf,
            .flex = 1,
            .pad = k_ch_cell_pad,
            .fill = k_ch_col_cell,
            .border = k_ch_col_edge,
            .border_w = k_ch_border_w,
            .tag = @intCast(i),
        }) catch chPanicHalt();
        s_label[cell] = k_ch_titles[i];
    }
    return root;
}

fn chFill(r: *const Ra8UiRect, color: u32) void {
    var row: i32 = 0;
    while (row < r.h) : (row += 1) {
        _ = gfx.abi.fw_gfx_line(r.x, r.y + row, r.x + r.w - 1, r.y + row, color);
    }
}

fn chBorder(r: *const Ra8UiRect, color: u32) void {
    const x1 = r.x + r.w - 1;
    const y1 = r.y + r.h - 1;
    _ = gfx.abi.fw_gfx_line(r.x, r.y, x1, r.y, color);
    _ = gfx.abi.fw_gfx_line(r.x, y1, x1, y1, color);
    _ = gfx.abi.fw_gfx_line(r.x, r.y, r.x, y1, color);
    _ = gfx.abi.fw_gfx_line(x1, r.y, x1, y1, color);
}

fn chRender(tree: *const Ra8BoxTree) void {
    _ = gfx.abi.fw_gfx_clear(k_ch_col_page);
    const nodes = tree.items();
    for (0..tree.count) |i| {
        const b = &nodes[i];
        if (b.fill != k_ra8_box_no_colour) chFill(&b.rect, b.fill);
        if (b.border != k_ra8_box_no_colour and b.border_w > 0) chBorder(&b.rect, b.border);
        if (i < s_label.len) {
            if (s_label[i]) |lbl| {
                const fg = if (b.fill == k_ch_col_bar) k_ch_col_bar_tx else k_ch_col_ink;
                const bg = if (b.fill != k_ra8_box_no_colour) b.fill else k_ch_col_page;
                _ = gfx.abi.fw_gfx_text_out(b.rect.x + k_ch_cell_pad, b.rect.y + k_ch_cell_pad, lbl.ptr, &fw_gfx_font_8x16, fg, bg);
            }
        }
    }
}

fn framebufferHash() u32 {
    const p: [*]const u8 = @ptrCast(&s_framebuffer);
    const n: usize = @sizeOf(@TypeOf(s_framebuffer));
    var hsh: u32 = k_ch_fnv_offset;
    for (0..n) |i| {
        hsh = (hsh ^ p[i]) *% k_ch_fnv_prime;
    }
    return hsh;
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_ch_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) chPanicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    chPrint(k_msg_boot);

    if (gfx.abi.fw_gfx_init(&s_framebuffer, @intCast(k_ch_fb_w), @intCast(k_ch_fb_h), k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        chPanicHalt();
    }
    var tree = Ra8BoxTree{};
    const root = buildChrome(&tree);
    const frame = Ra8UiRect{ .x = 0, .y = 0, .w = @intCast(k_ch_fb_w), .h = @intCast(k_ch_fb_h) };
    tree.layout(root, frame) catch chPanicHalt();
    chRender(&tree);

    chPrint(k_msg_pre);
    chPrintUint(tree.count);
    chPrint(k_msg_crc);
    chPrintHex(framebufferHash());
    chPrint(k_msg_eol);

    while (true) {
        asm volatile ("wfi");
    }
}
