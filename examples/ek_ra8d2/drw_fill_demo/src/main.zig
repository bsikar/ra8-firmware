const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;

const k_ra8_drw_writefmt_argb8888: u8 = 2;

const k_drw_demo_baud: u32 = 115200;
const k_drw_demo_period_ms: u32 = 1000;
const k_drw_demo_fill_argb: u32 = 0xFF00FF00;
const k_drw_demo_idle_budget: u32 = 200000;

const k_drw_demo_fb_dim: u16 = 32;
const k_drw_demo_rect_xy: i16 = 8;
const k_drw_demo_rect_wh: u16 = 16;
const k_drw_demo_center: u16 = 16;

const ra8_drw_config_t = extern struct {
    framebuffer_addr: usize,
    pitch_px: u16,
    format: u8,
    enable_caches: bool,
    enable_buffered_writes: bool,
};

const ra8_drw_rect_t = extern struct {
    x: i16,
    y: i16,
    width_px: u16,
    height_px: u16,
    color_argb8888: u32,
};

extern fn ra8_drw_get_hwrevision(out_rev: *u32) callconv(.c) ra8_err_t;

const k_drw_demo_ok_msg = "drw: fill match=Y\r\n";
const k_drw_demo_bad_msg = "drw: fill match=N\r\n";

var g_drw_fb: [@as(usize, k_drw_demo_fb_dim) * @as(usize, k_drw_demo_fb_dim)]u32 align(4) = undefined;

export var g_drw_match: u32 = 0;
export var g_drw_rev: u32 = 0;
export var g_drw_fill_err: u32 = 0;
export var g_drw_heartbeat: u32 = 0;

fn drw_demo_panic_halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn drw_demo_px(x: u16, y: u16) usize {
    return @as(usize, y) * @as(usize, k_drw_demo_fb_dim) + @as(usize, x);
}

fn drw_demo_setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = k_drw_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
        drw_demo_panic_halt();
    }
}

fn drw_demo_configure() ra8_err_t {
    const cfg = ra8_drw_config_t{
        .framebuffer_addr = @intFromPtr(&g_drw_fb[0]),
        .pitch_px = k_drw_demo_fb_dim,
        .format = k_ra8_drw_writefmt_argb8888,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    var rev: u32 = 0;
    if (ra8_drw_get_hwrevision(&rev) == k_ra8_ok) {
        g_drw_rev = rev;
    }
    return hal.abi.ra8_drw_init(&cfg);
}

fn drw_demo_fill_and_check(out_ok: *u8) ra8_err_t {
    for (0..g_drw_fb.len) |i| {
        g_drw_fb[i] = 0;
    }
    const rect = ra8_drw_rect_t{
        .x = k_drw_demo_rect_xy,
        .y = k_drw_demo_rect_xy,
        .width_px = k_drw_demo_rect_wh,
        .height_px = k_drw_demo_rect_wh,
        .color_argb8888 = k_drw_demo_fill_argb,
    };
    const ferr = hal.abi.ra8_drw_fill_rect(&rect);
    if (ferr != k_ra8_ok) {
        g_drw_fill_err = ferr;
        return ferr;
    }
    const werr = hal.abi.ra8_drw_wait_idle(k_drw_demo_idle_budget);
    g_drw_fill_err = if (werr == k_ra8_ok) 0 else werr;

    const centre = g_drw_fb[drw_demo_px(k_drw_demo_center, k_drw_demo_center)];
    const tl = g_drw_fb[drw_demo_px(0, 0)];
    const br = g_drw_fb[drw_demo_px(k_drw_demo_fb_dim - 1, k_drw_demo_fb_dim - 1)];
    out_ok.* = if (centre == k_drw_demo_fill_argb and tl == 0 and br == 0) 1 else 0;
    return k_ra8_ok;
}

pub fn main() noreturn {
    drw_demo_setup_or_halt();
    hal.isr.enableGlobals();

    if (drw_demo_configure() != k_ra8_ok) {
        drw_demo_panic_halt();
    }

    while (true) {
        var ok: u8 = 0;
        const err = drw_demo_fill_and_check(&ok);
        const good: u8 = if (err == k_ra8_ok and ok != 0) 1 else 0;
        g_drw_match = good;
        if (good != 0) {
            _ = board.console.write(k_drw_demo_ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(k_drw_demo_bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        g_drw_heartbeat += 1;
        core.time.delayMs(k_drw_demo_period_ms);
    }
}
