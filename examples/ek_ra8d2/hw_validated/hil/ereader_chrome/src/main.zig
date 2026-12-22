//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Headless on-silicon HIL gate for the e-reader chrome render pipeline.
//! [Ring 6 / APP] {World: S}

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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8UiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

const Ra8Box = extern struct {
    kind: u8 = 0,
    grid_cols: u8 = 0,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    _pad0: u16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = 0,
    first_child: i32 = 0,
    next: i32 = 0,
    rect: Ra8UiRect = .{},
};

const Ra8BoxTree = extern struct {
    nodes: ?[*]Ra8Box = null,
    cap: u16 = 0,
    count: u16 = 0,
};

const Ra8GfxFont = opaque {};

comptime {
    if (@sizeOf(Ra8UiRect) != 16) @compileError("Ra8UiRect");
    if (@sizeOf(Ra8Box) != 48 or @offsetOf(Ra8Box, "rect") != 32 or @offsetOf(Ra8Box, "tag") != 22) @compileError("Ra8Box");
    if (@sizeOf(Ra8BoxTree) != 8 or @offsetOf(Ra8BoxTree, "count") != 6) @compileError("Ra8BoxTree");
}

var s_framebuffer: [k_ch_fb_h * k_ch_fb_w]u16 = @splat(0);
var s_box_nodes: [k_ch_max_nodes]Ra8Box = @splat(.{});
var s_label: [k_ch_max_nodes]?[*:0]const u8 = @splat(null);

const k_ch_titles = [k_ch_cell_count][*:0]const u8{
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

extern const fw_gfx_font_8x16: Ra8GfxFont;

inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn fw_gfx_init(fb: ?*anyopaque, w: u16, h: u16, fmt: u8) callconv(.c) u16;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
extern fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) callconv(.c) u16;
extern fn fw_gfx_text_out(x: i32, y: i32, text: ?[*:0]const u8, font: ?*const Ra8GfxFont, fg: u32, bg: u32) callconv(.c) u16;
extern fn fw_box_tree_init(tree: ?*Ra8BoxTree, storage: ?[*]Ra8Box, cap: u16) callconv(.c) u16;
extern fn fw_box_add(tree: ?*Ra8BoxTree, parent: i16, node: ?*const Ra8Box) callconv(.c) i16;
extern fn fw_box_layout(tree: ?*Ra8BoxTree, root: i16, frame: ?*const Ra8UiRect) callconv(.c) u16;

fn chPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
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

fn buildChrome(tree: *Ra8BoxTree) i16 {
    s_label = @splat(null);
    _ = fw_box_tree_init(tree, &s_box_nodes, k_ch_max_nodes);
    const root_n = Ra8Box{
        .kind = k_ra8_box_stack_v,
        .pad = k_ch_root_pad,
        .gap = k_ch_root_pad,
        .flex = 1,
        .fill = k_ch_col_page,
    };
    const root = fw_box_add(tree, k_ra8_box_none, &root_n);

    const bar_n = Ra8Box{
        .kind = k_ra8_box_leaf,
        .fixed = k_ch_status_h,
        .fill = k_ch_col_bar,
    };
    const bar = fw_box_add(tree, root, &bar_n);
    s_label[@intCast(bar)] = "Library";

    const grid_n = Ra8Box{
        .kind = k_ra8_box_grid,
        .grid_cols = 2,
        .flex = 1,
        .pad = k_ch_grid_pad,
        .gap = k_ch_grid_gap,
    };
    const grid = fw_box_add(tree, root, &grid_n);

    for (0..k_ch_cell_count) |i| {
        const cell_n = Ra8Box{
            .kind = k_ra8_box_leaf,
            .flex = 1,
            .pad = k_ch_cell_pad,
            .fill = k_ch_col_cell,
            .border = k_ch_col_edge,
            .border_w = k_ch_border_w,
            .tag = @intCast(i),
        };
        const cell = fw_box_add(tree, grid, &cell_n);
        s_label[@intCast(cell)] = k_ch_titles[i];
    }
    return root;
}

fn chFill(r: *const Ra8UiRect, color: u32) void {
    var row: i32 = 0;
    while (row < r.h) : (row += 1) {
        _ = fw_gfx_line(r.x, r.y + row, r.x + r.w - 1, r.y + row, color);
    }
}

fn chBorder(r: *const Ra8UiRect, color: u32) void {
    const x1 = r.x + r.w - 1;
    const y1 = r.y + r.h - 1;
    _ = fw_gfx_line(r.x, r.y, x1, r.y, color);
    _ = fw_gfx_line(r.x, y1, x1, y1, color);
    _ = fw_gfx_line(r.x, r.y, r.x, y1, color);
    _ = fw_gfx_line(x1, r.y, x1, y1, color);
}

fn chRender(tree: *const Ra8BoxTree) void {
    _ = fw_gfx_clear(k_ch_col_page);
    for (0..tree.count) |i| {
        const b = &tree.nodes.?[i];
        if (b.fill != k_ra8_box_no_colour) chFill(&b.rect, b.fill);
        if (b.border != k_ra8_box_no_colour and b.border_w > 0) chBorder(&b.rect, b.border);
        if (s_label[i]) |lbl| {
            const fg = if (b.fill == k_ch_col_bar) k_ch_col_bar_tx else k_ch_col_ink;
            const bg = if (b.fill != k_ra8_box_no_colour) b.fill else k_ch_col_page;
            _ = fw_gfx_text_out(b.rect.x + k_ch_cell_pad, b.rect.y + k_ch_cell_pad, lbl, &fw_gfx_font_8x16, fg, bg);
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
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) chPanicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    chPrint(k_msg_boot);

    if (fw_gfx_init(&s_framebuffer, @intCast(k_ch_fb_w), @intCast(k_ch_fb_h), k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        chPanicHalt();
    }
    var tree = Ra8BoxTree{};
    const root = buildChrome(&tree);
    const frame = Ra8UiRect{ .x = 0, .y = 0, .w = @intCast(k_ch_fb_w), .h = @intCast(k_ch_fb_h) };
    _ = fw_box_layout(&tree, root, &frame);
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
