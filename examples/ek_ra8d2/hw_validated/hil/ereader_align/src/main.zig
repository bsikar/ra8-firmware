//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Headless on-silicon HIL gate for text alignment + justification.
//! [Ring 7 / App] {World: NS}

extern const k_ahem_ttf: u8;
extern const k_ahem_ttf_len: u32;

const k_ra8_ok: u16 = 0;
const k_al_view_w: u16 = 280;
const k_al_view_h: u16 = 360;
const k_al_font_px: u16 = 16;
const k_al_ink: u32 = 0xFF101010;
const k_al_link_col: u32 = 0xFF2A52BE;
const k_al_uart_baud: u32 = 115200;
const k_al_fnv_offset: u32 = 2166136261;
const k_al_fnv_prime: u32 = 16777619;
const k_al_hex_nibbles: usize = 8;
const k_al_dec_ten: usize = 10;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const ReflowGlyph = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    _rest: [12]u8 = @splat(0),
};

const ReflowEngine = extern struct {
    _head: [0x240AC]u8 = @splat(0),
    glyphs: [32768]ReflowGlyph = @splat(.{}),
    glyph_count: u32 = 0,
    _tail: [0x82F0]u8 = @splat(0),
};

comptime {
    if (@sizeOf(ReflowGlyph) != 20 or @offsetOf(ReflowGlyph, "y") != 4) @compileError("ReflowGlyph");
    if (@offsetOf(ReflowEngine, "glyphs") != 0x240AC or @offsetOf(ReflowEngine, "glyph_count") != 0xC40AC or @sizeOf(ReflowEngine) != 0xCC3A0) {
        @compileError("ReflowEngine");
    }
}

var s_engine = ReflowEngine{};

const k_al_chapter =
    "<html><body><h1 style=\"text-align:center\">Aligned</h1>" ++
    "<p style=\"text-align:right\">Right aligned paragraph flush to the margin.</p>" ++
    "<p style=\"text-align:center\">Centred paragraph line in the column.</p>" ++
    "<p style=\"text-align:justify\">aa bb cc dd ee ff gg hh ii jj kk ll mm nn oo " ++
    "pp qq rr ss tt uu vv ww xx yy zz</p>" ++
    "<p>Plain left paragraph as the default baseline.</p></body></html>";

const k_msg_boot = "ereader-align-hil: boot\r\n";
const k_msg_fail = "ereader-align-hil: FAIL init\r\n";
const k_msg_lerr = "ereader-align-hil: FAIL layout\r\n";
const k_msg_pre = "ereader-align-hil: glyphs=";
const k_msg_geom = " geom=";
const k_msg_eol = "\r\n";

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
extern fn reflow_init(vw: u16, vh: u16, font_data: ?[*]const u8, font_len: usize, font_px: u16, body_col: u32, link_col: u32, engine: ?*ReflowEngine) callconv(.c) u16;
extern fn reflow_layout_chapter(engine: ?*ReflowEngine, xhtml: ?[*]const u8, len: u32, out_pages: ?*u32) callconv(.c) u16;

fn alPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn alPanicHalt(msg: []const u8) noreturn {
    alPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn alPrintHex(value: u32) void {
    var buf: [k_al_hex_nibbles]u8 = undefined;
    for (0..k_al_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_al_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @truncate((value >> shift) & 0xF);
        buf[i] = if (nib < 10) '0' + nib else 'A' + (nib - 10);
    }
    alPrint(&buf);
}

fn alPrintUint(val_in: u32) void {
    var value = val_in;
    var buf: [k_al_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_al_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        alPrint(buf[n - 1 - i .. n - i]);
    }
}

fn geomHash() u32 {
    var hsh: u32 = k_al_fnv_offset;
    for (0..s_engine.glyph_count) |g| {
        const coords = [2]i32{ s_engine.glyphs[g].x, s_engine.glyphs[g].y };
        const p: [*]const u8 = @ptrCast(&coords);
        for (0..8) |i| {
            hsh = (hsh ^ p[i]) *% k_al_fnv_prime;
        }
    }
    return hsh;
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_al_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) alPanicHalt(k_msg_fail);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    alPrint(k_msg_boot);

    if (reflow_init(k_al_view_w, k_al_view_h, @ptrCast(&k_ahem_ttf), k_ahem_ttf_len, k_al_font_px, k_al_ink, k_al_link_col, &s_engine) != k_ra8_ok) {
        alPanicHalt(k_msg_fail);
    }
    var pages: u32 = 0;
    if (reflow_layout_chapter(&s_engine, k_al_chapter.ptr, k_al_chapter.len, &pages) != k_ra8_ok) {
        alPanicHalt(k_msg_lerr);
    }

    alPrint(k_msg_pre);
    alPrintUint(s_engine.glyph_count);
    alPrint(k_msg_geom);
    alPrintHex(geomHash());
    alPrint(k_msg_eol);

    while (true) {
        asm volatile ("wfi");
    }
}
