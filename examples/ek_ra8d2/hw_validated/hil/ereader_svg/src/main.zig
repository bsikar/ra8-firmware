//! On-silicon HIL: SVG vector-art render-at-size + CRC gate.

const std = @import("std");

const k_ra8_ok: u32 = 0;
const k_ra8_gfx_format_rgb565: u8 = 2;

const k_es_uart_baud: u32 = 115200;
const k_es_fb_w: u16 = 160;
const k_es_fb_h: u16 = 120;
const k_es_col_bg: u32 = 0x202028;
const k_es_fnv_offset: u32 = 0x811C9DC5;
const k_es_fnv_prime: u32 = 0x01000193;

const k_svg_fixture =
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\"" ++
    " width=\"100\" height=\"100\">\n" ++
    "  <rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"#202840\"/>\n" ++
    "  <circle cx=\"50\" cy=\"35\" r=\"22\" fill=\"#E0A018\"/>\n" ++
    "  <rect x=\"20\" y=\"62\" width=\"60\" height=\"12\" fill=\"#18A030\"/>\n" ++
    "  <polygon points=\"50,12 62,33 38,33\" fill=\"#C01020\"/>\n" ++
    "</svg>\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32;
extern fn ra8_isr_globals_enable() void;
inline fn fw_gfx_init(fb: *anyopaque, width: u16, height: u16, format: u8) u32 {
    const Abi = struct {
        extern fn fw_gfx_init(fb: *anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init(fb, width, height, format));
}
inline fn fw_gfx_clear(color: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
extern fn ra8_svg_size(svg: [*]const u8, len: usize, out_w: *i32, out_h: *i32) u32;
extern fn ra8_svg_render(svg: [*]const u8, len: usize, x: i32, y: i32, w: i32, h: i32) u32;

var s_framebuffer: [k_es_fb_h * k_es_fb_w]u16 = @splat(0);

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

fn framebufferHash() u32 {
    const bytes = std.mem.sliceAsBytes(&s_framebuffer);
    var hsh: u32 = k_es_fnv_offset;
    for (bytes) |b| {
        hsh = (hsh ^ b) *% k_es_fnv_prime;
    }
    return hsh;
}

pub fn main() void {
    const bringup_cfg: BringupCfg = .{ .console_baud = k_es_uart_baud };
    var bringup_out: BringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        panicHalt("ereader-svg-hil: FAIL init\r\n");
    }
    ra8_isr_globals_enable();
    print("ereader-svg-hil: boot\r\n");

    if (fw_gfx_init(&s_framebuffer, k_es_fb_w, k_es_fb_h, k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        panicHalt("ereader-svg-hil: FAIL init\r\n");
    }
    _ = fw_gfx_clear(k_es_col_bg);

    var svg_w: i32 = 0;
    var svg_h: i32 = 0;
    if (ra8_svg_size(k_svg_fixture.ptr, k_svg_fixture.len, &svg_w, &svg_h) != k_ra8_ok) {
        panicHalt("ereader-svg-hil: FAIL size\r\n");
    }
    if (ra8_svg_render(k_svg_fixture.ptr, k_svg_fixture.len, 0, 0, k_es_fb_w, k_es_fb_h) != k_ra8_ok) {
        panicHalt("ereader-svg-hil: FAIL render\r\n");
    }

    print("ereader-svg-hil: svg ");
    printUint(@bitCast(svg_w));
    print("x");
    printUint(@bitCast(svg_h));
    print(" crc=");
    printHex(framebufferHash());
    print(" PASS\r\n");

    while (true) {
        asm volatile ("wfi");
    }
}
