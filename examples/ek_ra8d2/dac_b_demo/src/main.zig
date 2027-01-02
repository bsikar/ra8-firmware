const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_dac_b_vref_normal: u8 = 0;
const ra8_dac_b_format_right: u8 = 0;

const dac_b_demo_full_scale: u16 = 4095;
const dac_b_demo_step: u16 = 16;
const dac_b_demo_step_ms: u32 = 20;
const dac_b_demo_channel: u8 = 0;

const Ra8DacBCfg = extern struct {
    vref: u8,
    data_format: u8,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

const ra8_dac_b_init_configured = hal.direct.ra8_dac_b_init_configured;
const ra8_dac_b_set_output_enable = hal.direct.ra8_dac_b_set_output_enable;
pub export var g_dac_b_demo_tick: u32 = 0;
pub export var g_dac_b_demo_err: u32 = 0;
pub export var g_dac_b_demo_last_code: u32 = 0;

fn panicHalt() noreturn {
    const err_ptr: *volatile u32 = &g_dac_b_demo_err;
    err_ptr.* +%= 1;
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{ .leds_mask = board.bringup.Leds.led1 };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
}

fn arm() u16 {
    const cfg: Ra8DacBCfg = .{
        .vref = ra8_dac_b_vref_normal,
        .data_format = ra8_dac_b_format_right,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    return ra8_dac_b_init_configured(&cfg);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (arm() != core.err.ok) panicHalt();
    if (ra8_dac_b_set_output_enable(dac_b_demo_channel, true) != core.err.ok) panicHalt();

    var code: u16 = 0;
    var up: bool = true;
    const tick: *volatile u32 = &g_dac_b_demo_tick;
    const last_code: *volatile u32 = &g_dac_b_demo_last_code;
    while (true) {
        if (code > dac_b_demo_full_scale) break;
        if (hal.abi.ra8_dac_b_write(dac_b_demo_channel, code) != core.err.ok) break;
        last_code.* = code;
        tick.* += 1;
        if (up) {
            if (code +% dac_b_demo_step >= dac_b_demo_full_scale) {
                code = dac_b_demo_full_scale;
                up = false;
            } else {
                code +%= dac_b_demo_step;
            }
        } else {
            if (code <= dac_b_demo_step) {
                code = 0;
                up = true;
            } else {
                code -= dac_b_demo_step;
            }
        }
        core.time.delayMs(dac_b_demo_step_ms);
    }
    panicHalt();
}
