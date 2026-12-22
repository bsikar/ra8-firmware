const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_leds_all: u32 = 0x7;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_led3: u8 = 2;
const k_ra8_level_low: u8 = 0;
const k_ra8_level_high: u8 = 1;
const k_ra8_acmphs_edge_none: u8 = 0;
const k_acmphs_demo_period_ms: u32 = 1000;
const k_acmphs_demo_channel: u8 = 0;
const k_acmphs_demo_ivpsel: u8 = 0;
const k_acmphs_demo_ivrefsel: u8 = 0;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8AcmphsCfg = extern struct {
    ivpsel: u8,
    ivrefsel: u8,
    edge: u8,
    filter_en: bool,
    invert_out: bool,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_acmphs_init() callconv(.c) u16;
extern fn ra8_acmphs_channel_init(ch: u8, cfg: *const Ra8AcmphsCfg) callconv(.c) u16;
extern fn ra8_acmphs_read_output(ch: u8, out: *u8) callconv(.c) u16;
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_acmphs_compare_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setup() u16 {
    const bringup_cfg: Ra8BoardBringupCfg = .{ .leds_mask = k_ra8_board_bringup_leds_all };
    var bringup_out: Ra8BoardBringupOut = .{};
    var err = ra8_board_bringup(&bringup_cfg, &bringup_out);
    if (err != k_ra8_ok) return err;
    err = ra8_acmphs_init();
    if (err != k_ra8_ok) return err;
    const cfg: Ra8AcmphsCfg = .{
        .ivpsel = k_acmphs_demo_ivpsel,
        .ivrefsel = k_acmphs_demo_ivrefsel,
        .edge = k_ra8_acmphs_edge_none,
        .filter_en = false,
        .invert_out = false,
    };
    return ra8_acmphs_channel_init(k_acmphs_demo_channel, &cfg);
}

fn oneIter() u16 {
    var lv: u8 = k_ra8_level_low;
    const err = ra8_acmphs_read_output(k_acmphs_demo_channel, &lv);
    if (err != k_ra8_ok) return err;
    if (lv == k_ra8_level_high) {
        return ra8_board_led_toggle(k_ra8_board_led1);
    }
    return ra8_board_led_toggle(k_ra8_board_led2);
}

pub fn main() void {
    if (setup() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    const tick: *volatile u32 = &g_acmphs_compare_tick;
    while (true) {
        if (oneIter() != k_ra8_ok) {
            _ = ra8_board_led_on(k_ra8_board_led3);
            break;
        }
        tick.* += 1;
        ra8_delay_ms(k_acmphs_demo_period_ms);
    }
    panicHalt();
}
