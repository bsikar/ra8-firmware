const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;

const ra8_drw_writefmt_argb8888: u8 = 2;

const drw_demo_baud: u32 = 115200;
const drw_demo_period_ms: u32 = 1000;
const drw_demo_fill_argb: u32 = 0xFF00FF00;
const drw_demo_idle_budget: u32 = 200000;

const drw_demo_fb_dim: u16 = 32;
const drw_demo_rect_xy: i16 = 8;
const drw_demo_rect_wh: u16 = 16;
const drw_demo_center: u16 = 16;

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

fn ra8_drw_get_hwrevision(out_rev: *u32) Ra8Err {
    return hal.abi.ra8_drw_get_hwrevision(out_rev);
}

const drw_demo_ok_msg = "drw: fill match=Y\r\n";
const drw_demo_bad_msg = "drw: fill match=N\r\n";

var drw_fb: [@as(usize, drw_demo_fb_dim) * @as(usize, drw_demo_fb_dim)]u32 align(4) = undefined;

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
    return @as(usize, y) * @as(usize, drw_demo_fb_dim) + @as(usize, x);
}

fn drw_demo_setup_or_halt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = drw_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) {
        drw_demo_panic_halt();
    }
}

fn drw_demo_configure() Ra8Err {
    const cfg = Ra8DrwConfig{
        .framebuffer_addr = @intFromPtr(&drw_fb[0]),
        .pitch_px = drw_demo_fb_dim,
        .format = ra8_drw_writefmt_argb8888,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    var rev: u32 = 0;
    if (ra8_drw_get_hwrevision(&rev) == core.err.ok) {
        g_drw_rev = rev;
    }
    return hal.abi.ra8_drw_init(&cfg);
}

fn drw_demo_fill_and_check(out_ok: *bool) Ra8Err {
    for (0..drw_fb.len) |i| {
        drw_fb[i] = 0;
    }
    const rect = Ra8DrwRect{
        .x = drw_demo_rect_xy,
        .y = drw_demo_rect_xy,
        .width_px = drw_demo_rect_wh,
        .height_px = drw_demo_rect_wh,
        .color_argb8888 = drw_demo_fill_argb,
    };
    const ferr = hal.abi.ra8_drw_fill_rect(&rect);
    if (ferr != core.err.ok) {
        g_drw_fill_err = ferr;
        return ferr;
    }
    const werr = hal.abi.ra8_drw_wait_idle(drw_demo_idle_budget);
    g_drw_fill_err = if (werr == core.err.ok) 0 else werr;

    const centre = drw_fb[drw_demo_px(drw_demo_center, drw_demo_center)];
    const tl = drw_fb[drw_demo_px(0, 0)];
    const br = drw_fb[drw_demo_px(drw_demo_fb_dim - 1, drw_demo_fb_dim - 1)];
    out_ok.* = centre == drw_demo_fill_argb and tl == 0 and br == 0;
    return core.err.ok;
}

pub fn main() noreturn {
    drw_demo_setup_or_halt();
    hal.isr.enableGlobals();

    if (drw_demo_configure() != core.err.ok) {
        drw_demo_panic_halt();
    }

    while (true) {
        var ok = false;
        const err = drw_demo_fill_and_check(&ok);
        const good = err == core.err.ok and ok;
        g_drw_match = if (good) 1 else 0;
        if (good) {
            _ = board.console.write(drw_demo_ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(drw_demo_bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        g_drw_heartbeat += 1;
        core.time.delayMs(drw_demo_period_ms);
    }
}
