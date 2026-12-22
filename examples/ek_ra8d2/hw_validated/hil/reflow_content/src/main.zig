extern const s_ahem_ttf: u8;
extern const s_ahem_ttf_len: u32;

const k_ra8_ok: u32 = 0;
const k_ra8_gfx_format_rgb565: u8 = 2;

const k_rc_fb_w: u16 = 160;
const k_rc_fb_h: u16 = 192;
const k_rc_font_px: u16 = 16;
const k_rc_reflow_px: u16 = 24;
const k_rc_ink: u32 = 0xFF101010;
const k_rc_link_col: u32 = 0xFF2A52BE;
const k_rc_bg: u32 = 0xF4F0E8;
const k_rc_uart_baud: u32 = 115200;
const k_rc_fnv_offset: u32 = 2166136261;
const k_rc_fnv_prime: u32 = 16777619;
const k_rc_hex_nibbles: usize = 8;
const k_rc_dec_ten: usize = 10;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const ReflowEngine = extern struct {
    bytes: [836512]u8 = @splat(0),
    _align: [0]u32 = .{},
};

extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
inline fn ra8_sdramc_init() u32 {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
inline fn fw_gfx_init(fb: *anyopaque, w: u16, h: u16, fmt: u8) u32 {
    const Abi = struct {
        extern fn fw_gfx_init(fb: *anyopaque, w: u16, h: u16, fmt: u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init(fb, w, h, fmt));
}
inline fn fw_gfx_clear(color: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
extern fn reflow_init(vw: u16, vh: u16, font_data: [*]const u8, font_len: usize, font_px: u16, body_col: u32, link_col: u32, engine: *ReflowEngine) callconv(.c) u32;
extern fn reflow_layout_chapter(engine: *ReflowEngine, xhtml: [*]const u8, len: usize, out_pages: *u32) callconv(.c) u32;
extern fn reflow_set_font_size(engine: *ReflowEngine, new_px: u16) callconv(.c) u32;
extern fn reflow_get_page_count(engine: *const ReflowEngine, out_pages: *u32) callconv(.c) u32;
extern fn reflow_render_page(engine: *const ReflowEngine, page_idx: u32, fb: *anyopaque) callconv(.c) u32;

var s_framebuffer: [@as(usize, k_rc_fb_h) * @as(usize, k_rc_fb_w)]u16 linksection(".dtcm_bss") = undefined;
var s_engine = ReflowEngine{};

const s_rc_chapter =
    "<html><body><h1>The Machine</h1>" ++
    "<p>The Time Traveller was expounding a recondite matter to us. His pale grey " ++
    "eyes shone and twinkled, and his usually pale face was flushed and animated.</p>" ++
    "<p>The fire burnt brightly, and the soft radiance of the incandescent lights " ++
    "caught the bubbles that flashed and passed in our glasses.</p>" ++
    "<p>Our chairs, being his patents, embraced and caressed us rather than " ++
    "submitted to be sat upon, and there was that luxurious after-dinner " ++
    "atmosphere when thought runs gracefully free of the trammels of precision.</p>" ++
    "<p>And he put it to us in this way, marking the points with a lean forefinger, " ++
    "as we sat and lazily admired his earnestness over this new paradox.</p>" ++
    "</body></html>";

const s_msg_boot = "reflow-content-hil: boot\r\n";
const s_msg_fail = "reflow-content-hil: FAIL init\r\n";
const s_msg_lerr = "reflow-content-hil: FAIL layout\r\n";
const s_msg_pre = "reflow-content-hil: pages=";
const s_msg_crc = " crc=";
const s_msg_rpages = " rpages=";
const s_msg_eol = "\r\n";

fn rcPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn rcPanicHalt(msg: []const u8) noreturn {
    rcPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn rcPrintHex(v: u32) void {
    var buf: [k_rc_hex_nibbles]u8 = undefined;
    for (0..k_rc_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_rc_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @truncate((v >> shift) & 0xF);
        buf[i] = if (nib < 10) '0' + nib else 'A' + (nib - 10);
    }
    rcPrint(&buf);
}

fn rcPrintUint(val_in: u32) void {
    var value = val_in;
    var buf: [k_rc_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_rc_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        rcPrint(buf[n - 1 - i .. n - i]);
    }
}

fn rcRenderAll(out_hash: *u32) u32 {
    var pages: u32 = 0;
    _ = reflow_get_page_count(&s_engine, &pages);
    var hsh: u32 = k_rc_fnv_offset;
    const nbytes: usize = @as(usize, k_rc_fb_w) * @as(usize, k_rc_fb_h) * @sizeOf(u16);
    const fb: [*]const u8 = @ptrCast(&s_framebuffer);
    var p: u32 = 0;
    while (p < pages) : (p += 1) {
        _ = fw_gfx_clear(k_rc_bg);
        _ = reflow_render_page(&s_engine, p, &s_framebuffer);
        for (0..nbytes) |i| {
            hsh = (hsh ^ fb[i]) *% k_rc_fnv_prime;
        }
    }
    out_hash.* = hsh;
    return pages;
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_rc_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) rcPanicHalt(s_msg_fail);
    if (ra8_sdramc_init() != k_ra8_ok) rcPanicHalt(s_msg_fail);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    rcPrint(s_msg_boot);

    if (fw_gfx_init(&s_framebuffer, k_rc_fb_w, k_rc_fb_h, k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        rcPanicHalt(s_msg_fail);
    }
    if (reflow_init(k_rc_fb_w, k_rc_fb_h, @ptrCast(&s_ahem_ttf), s_ahem_ttf_len, k_rc_font_px, k_rc_ink, k_rc_link_col, &s_engine) != k_ra8_ok) {
        rcPanicHalt(s_msg_fail);
    }
    var pages: u32 = 0;
    if (reflow_layout_chapter(&s_engine, s_rc_chapter.ptr, s_rc_chapter.len, &pages) != k_ra8_ok) {
        rcPanicHalt(s_msg_lerr);
    }

    var crc1: u32 = 0;
    const pages1 = rcRenderAll(&crc1);

    if (reflow_set_font_size(&s_engine, k_rc_reflow_px) != k_ra8_ok) {
        rcPanicHalt(s_msg_lerr);
    }
    var crc2: u32 = 0;
    const pages2 = rcRenderAll(&crc2);

    rcPrint(s_msg_pre);
    rcPrintUint(pages1);
    rcPrint(s_msg_crc);
    rcPrintHex(crc1);
    rcPrint(s_msg_rpages);
    rcPrintUint(pages2);
    rcPrint(s_msg_crc);
    rcPrintHex(crc2);
    rcPrint(s_msg_eol);

    while (true) {
        asm volatile ("wfi");
    }
}
