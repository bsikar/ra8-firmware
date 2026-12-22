const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_dac_b_vref_normal: u8 = 0;
const k_ra8_dac_b_format_right: u8 = 0;

const k_dac_b_demo_full_scale: u16 = 4095;
const k_dac_b_demo_step: u16 = 16;
const k_dac_b_demo_step_ms: u32 = 20;
const k_dac_b_demo_channel: u8 = 0;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8DacBCfg = extern struct {
    vref: u8,
    data_format: u8,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_dac_b_init_configured(cfg: *const Ra8DacBCfg) callconv(.c) u16;
extern fn ra8_dac_b_set_output_enable(ch: u8, enable: bool) callconv(.c) u16;
extern fn ra8_dac_b_write(ch: u8, code: u16) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_dac_b_demo_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    const cfg: Ra8DacBCfg = .{
        .vref = k_ra8_dac_b_vref_normal,
        .data_format = k_ra8_dac_b_format_right,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    return ra8_dac_b_init_configured(&cfg);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (arm() != k_ra8_ok) panicHalt();
    if (ra8_dac_b_set_output_enable(k_dac_b_demo_channel, true) != k_ra8_ok) panicHalt();

    var code: u16 = 0;
    var up: bool = true;
    const tick: *volatile u32 = &g_dac_b_demo_tick;
    while (true) {
        if (ra8_dac_b_write(k_dac_b_demo_channel, code) != k_ra8_ok) break;
        tick.* += 1;
        if (up) {
            if (code +% k_dac_b_demo_step >= k_dac_b_demo_full_scale) {
                code = k_dac_b_demo_full_scale;
                up = false;
            } else {
                code +%= k_dac_b_demo_step;
            }
        } else {
            if (code <= k_dac_b_demo_step) {
                code = 0;
                up = true;
            } else {
                code -= k_dac_b_demo_step;
            }
        }
        ra8_delay_ms(k_dac_b_demo_step_ms);
    }
    panicHalt();
}
