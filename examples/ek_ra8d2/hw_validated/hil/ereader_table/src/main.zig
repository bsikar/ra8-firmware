//! Headless on-silicon HIL gate for `<table>` grid layout.

const std = @import("std");
const abi = @import("reflow_abi.zig");
extern const k_ahem_ttf: u8;
extern const k_ahem_ttf_len: u32;

const k_ra8_ok: u32 = 0;

const k_tb_view_w: u16 = 280;
const k_tb_view_h: u16 = 360;
const k_tb_font_px: u16 = 16;
const k_tb_ink: u32 = 0xFF101010;
const k_tb_link_col: u32 = 0xFF2A52BE;
const k_tb_uart_baud: u32 = 115200;
const k_tb_fnv_offset: u32 = 2166136261;
const k_tb_fnv_prime: u32 = 16777619;

const k_tb_chapter =
    "<html><body><h1>Schedule</h1>" ++
    "<table>" ++
    "<tr><th>Day</th><th>Activity for the morning</th></tr>" ++
    "<tr><td>Monday</td><td>Read the first three chapters</td></tr>" ++
    "<tr><td>Tuesday</td><td>Notes and a short summary</td></tr>" ++
    "<tr><td>Wednesday</td><td>Review and discuss</td></tr>" ++
    "</table>" ++
    "<p>Text after the table resumes the normal flow.</p></body></html>";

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
    var hsh: u32 = k_tb_fnv_offset;
    for (0..s_engine.glyph_count) |g| {
        const coords = [2]i32{ s_engine.glyphs[g].x, s_engine.glyphs[g].y };
        for (std.mem.asBytes(&coords)) |b| {
            hsh = (hsh ^ b) *% k_tb_fnv_prime;
        }
    }
    return hsh;
}

export fn main() callconv(.c) void {
    const bringup_cfg: abi.BringupCfg = .{ .console_baud = k_tb_uart_baud };
    var bringup_out: abi.BringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        panicHalt("ereader-table-hil: FAIL init\r\n");
    }
    ra8_isr_globals_enable();
    print("ereader-table-hil: boot\r\n");

    if (reflow_init(
        k_tb_view_w,
        k_tb_view_h,
        @ptrCast(&k_ahem_ttf),
        k_ahem_ttf_len,
        k_tb_font_px,
        k_tb_ink,
        k_tb_link_col,
        &s_engine,
    ) != k_ra8_ok) {
        panicHalt("ereader-table-hil: FAIL init\r\n");
    }
    var pages: u32 = 0;
    if (reflow_layout_chapter(&s_engine, k_tb_chapter.ptr, k_tb_chapter.len, &pages) != k_ra8_ok) {
        panicHalt("ereader-table-hil: FAIL layout\r\n");
    }

    print("ereader-table-hil: glyphs=");
    printUint(s_engine.glyph_count);
    print(" geom=");
    printHex(geomHash());
    print("\r\n");

    while (true) {
        asm volatile ("wfi");
    }
}
