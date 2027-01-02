const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const hw_error: u16 = 0x204;
const ra8_dac_b_vref_normal: u8 = 0;
const ra8_dac_b_format_right: u8 = 0;

const dac_demo_channel: u8 = 0;
const dac_demo_steps: u16 = 64;
const dac_demo_step_ms: u32 = 1;
const dac_demo_max_code: u16 = 4095;

const Ra8DacBCfg = extern struct {
    vref: u8,
    data_format: u8,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

const ra8_dac_b_init_configured = hal.direct.ra8_dac_b_init_configured;
pub export var g_dac_waveform_tick: u32 = 0;
pub export var g_dac_waveform_err: u32 = 0;
pub export var g_dac_waveform_last_peak: u32 = 0;

fn panicHalt() noreturn {
    const err_ptr: *volatile u32 = &g_dac_waveform_err;
    err_ptr.* +%= 1;
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{};
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
    const cfg: Ra8DacBCfg = .{
        .vref = ra8_dac_b_vref_normal,
        .data_format = ra8_dac_b_format_right,
        .internal_output_enabled = false,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    if (ra8_dac_b_init_configured(&cfg) != core.err.ok) panicHalt();
}

fn oneTrianglePeriod() u16 {
    const step: u16 = dac_demo_max_code / dac_demo_steps;
    var i: u16 = 0;
    var peak: u16 = 0;
    while (i < dac_demo_steps) : (i += 1) {
        const code: u16 = i * step;
        if (code > dac_demo_max_code) return hw_error;
        if (hal.abi.ra8_dac_b_write(dac_demo_channel, code) != core.err.ok) return hw_error;
        peak = code;
        core.time.delayMs(dac_demo_step_ms);
    }
    if (peak == 0) return hw_error;
    const peak_ptr: *volatile u32 = &g_dac_waveform_last_peak;
    peak_ptr.* = peak;
    i = dac_demo_steps;
    while (i > 0) : (i -= 1) {
        const code: u16 = (i - 1) * step;
        if (hal.abi.ra8_dac_b_write(dac_demo_channel, code) != core.err.ok) return hw_error;
        core.time.delayMs(dac_demo_step_ms);
    }
    return core.err.ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const tick: *volatile u32 = &g_dac_waveform_tick;
    while (true) {
        if (oneTrianglePeriod() != core.err.ok) break;
        tick.* += 1;
    }
    panicHalt();
}
