const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;

const ra8_drw_writefmt_argb8888: u8 = 2;

const drw_blend_baud: u32 = 115200;
const drw_blend_period_ms: u32 = 1000;
const drw_blend_idle_budget: u32 = 200000;
const drw_blend_alpha: u8 = 0x80;
const drw_blend_fnv_offset: u32 = 2166136261;
const drw_blend_fnv_prime: u32 = 16777619;

const drw_blend_byte_bits: u5 = 8;
const drw_blend_byte_mask: u32 = 0xFF;
const drw_blend_hex_digit: u32 = 8;
const drw_blend_hi_nibble: u32 = 7;
const drw_blend_nib_bits: u5 = 4;
const drw_blend_nib_mask: u32 = 0xF;

const drw_blend_bg_argb: u32 = 0xFF202060;
const drw_blend_sp_argb: u32 = 0xFF40C040;
const drw_blend_fg_argb: u32 = 0xFFE04040;
const drw_blend_fg_a80: u32 = 0x80E04040;

const drw_blend_fb_dim: u16 = 32;
const drw_blend_sp_xy: i16 = 8;
const drw_blend_sp_wh: u16 = 16;
const drw_blend_fg_xy: i16 = 4;
const drw_blend_fg_wh: u16 = 16;
const drw_blend_full_org: i16 = 0;

const Ra8DrwConfig = extern struct {
    framebuffer_addr: usize,
    pitch_px: u16,
    format: u8,
    enable_caches: bool,
    enable_buffered_writes: bool,
};

const Ra8DrwRect = extern struct {
    x: i16,
    y: i16,
    width_px: u16,
    height_px: u16,
    color_argb8888: u32,
};

const Ra8DrwGradient = extern struct {
    color1_argb8888: u32,
    color2_argb8888: u32,
};

const Ra8DrwBlend = extern struct {
    use_alpha_channel: bool,
    src_factor: bool,
    dst_factor: bool,
    src_invert: bool,
    dst_invert: bool,
    src_factor_alpha: bool,
    dst_factor_alpha: bool,
    src_invert_alpha: bool,
    dst_invert_alpha: bool,
    use_color2_dst: bool,
    global_alpha: u8,
};

fn ra8_drw_set_gradient(grad: *const Ra8DrwGradient) Ra8Err {
    return hal.abi.ra8_drw_set_gradient(grad);
}
fn ra8_drw_set_blend(blend: *const Ra8DrwBlend) Ra8Err {
    return hal.abi.ra8_drw_set_blend(blend);
}

const drw_blend_pass_pfx = "drw: blit+blend crc=";
const drw_blend_pass_sfx = " PASS\r\n";
const drw_blend_fail_msg = "drw: blit+blend FAIL\r\n";

export var g_drw_blend_fb: [@as(usize, drw_blend_fb_dim) * @as(usize, drw_blend_fb_dim)]u32 align(4) = undefined;
export var g_drw_blend_crc: u32 = 0;
export var g_drw_blend_err: u32 = 0;
export var g_drw_blend_heartbeat: u32 = 0;

fn drw_blend_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn drw_blend_setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = drw_blend_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) {
        drw_blend_panic_halt();
    }
}

fn drw_blend_configure() Ra8Err {
    const cfg = Ra8DrwConfig{
        .framebuffer_addr = @intFromPtr(&g_drw_blend_fb[0]),
        .pitch_px = drw_blend_fb_dim,
        .format = ra8_drw_writefmt_argb8888,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    return hal.abi.ra8_drw_init(&cfg);
}

fn drw_blend_fill(x: i16, y: i16, w: u16, h: u16, argb: u32) Ra8Err {
    const rect = Ra8DrwRect{
        .x = x,
        .y = y,
        .width_px = w,
        .height_px = h,
        .color_argb8888 = argb,
    };
    const ferr = hal.abi.ra8_drw_fill_rect(&rect);
    if (ferr != core.err.ok) {
        return ferr;
    }
    return hal.abi.ra8_drw_wait_idle(drw_blend_idle_budget);
}

fn drw_blend_arm() Ra8Err {
    const grad = Ra8DrwGradient{
        .color1_argb8888 = drw_blend_fg_argb,
        .color2_argb8888 = drw_blend_bg_argb,
    };
    const gerr = ra8_drw_set_gradient(&grad);
    if (gerr != core.err.ok) {
        return gerr;
    }
    const blend = Ra8DrwBlend{
        .use_alpha_channel = true,
        .src_factor = true,
        .dst_factor = true,
        .src_invert = false,
        .dst_invert = true,
        .src_factor_alpha = true,
        .dst_factor_alpha = true,
        .src_invert_alpha = false,
        .dst_invert_alpha = true,
        .use_color2_dst = false,
        .global_alpha = drw_blend_alpha,
    };
    return ra8_drw_set_blend(&blend);
}

fn drw_blend_framebuffer_hash() u32 {
    const words: usize = @as(usize, drw_blend_fb_dim) * @as(usize, drw_blend_fb_dim);
    var hsh: u32 = drw_blend_fnv_offset;
    for (0..words) |w| {
        const px: u32 = g_drw_blend_fb[w];
        var b: u32 = 0;
        while (b < @sizeOf(u32)) : (b += 1) {
            const shift: u5 = @intCast(b * drw_blend_byte_bits);
            const byte: u32 = (px >> shift) & drw_blend_byte_mask;
            hsh = (hsh ^ byte) *% drw_blend_fnv_prime;
        }
    }
    return hsh;
}

fn drw_blend_render(out_crc: *u32) Ra8Err {
    const bg = drw_blend_fill(
        drw_blend_full_org,
        drw_blend_full_org,
        drw_blend_fb_dim,
        drw_blend_fb_dim,
        drw_blend_bg_argb,
    );
    if (bg != core.err.ok) {
        g_drw_blend_err = bg;
        return bg;
    }
    const sp = drw_blend_fill(
        drw_blend_sp_xy,
        drw_blend_sp_xy,
        drw_blend_sp_wh,
        drw_blend_sp_wh,
        drw_blend_sp_argb,
    );
    if (sp != core.err.ok) {
        g_drw_blend_err = sp;
        return sp;
    }
    const armed = drw_blend_arm();
    if (armed != core.err.ok) {
        g_drw_blend_err = armed;
        return armed;
    }
    const fg = drw_blend_fill(
        drw_blend_fg_xy,
        drw_blend_fg_xy,
        drw_blend_fg_wh,
        drw_blend_fg_wh,
        drw_blend_fg_a80,
    );
    if (fg != core.err.ok) {
        g_drw_blend_err = fg;
        return fg;
    }
    g_drw_blend_err = 0;
    out_crc.* = drw_blend_framebuffer_hash();
    return core.err.ok;
}

fn drw_blend_print_hex(value: u32) void {
    const hex = "0123456789ABCDEF";
    var out: [drw_blend_hex_digit]u8 = undefined;
    var i: u32 = 0;
    while (i < drw_blend_hex_digit) : (i += 1) {
        const shift: u5 = @intCast((drw_blend_hi_nibble - i) * drw_blend_nib_bits);
        out[i] = hex[(value >> shift) & drw_blend_nib_mask];
    }
    _ = board.console.write(&out);
}

fn drw_blend_print_pass(crc: u32) void {
    _ = board.console.write(drw_blend_pass_pfx);
    drw_blend_print_hex(crc);
    _ = board.console.write(drw_blend_pass_sfx);
}

pub fn main() noreturn {
    drw_blend_setup_or_halt();
    hal.isr.enableGlobals();

    if (drw_blend_configure() != core.err.ok) {
        drw_blend_panic_halt();
    }

    while (true) {
        var crc: u32 = 0;
        const err = drw_blend_render(&crc);
        if (err == core.err.ok) {
            g_drw_blend_crc = crc;
            drw_blend_print_pass(crc);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(drw_blend_fail_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        g_drw_blend_heartbeat += 1;
        core.time.delayMs(drw_blend_period_ms);
    }
}
