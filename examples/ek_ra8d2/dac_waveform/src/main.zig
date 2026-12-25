const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_hw_error: u16 = 0x204;
const k_ra8_dac_b_vref_normal: u8 = 0;
const k_ra8_dac_b_format_right: u8 = 0;

const k_dac_demo_channel: u8 = 0;
const k_dac_demo_steps: u16 = 64;
const k_dac_demo_step_ms: u32 = 1;
const k_dac_demo_max_code: u16 = 4095;

const Ra8DacBCfg = extern struct {
    vref: u8,
    data_format: u8,
    internal_output_enabled: bool = false,
    enable_channel0: bool = false,
    enable_channel1: bool = false,
};

extern fn ra8_dac_b_init_configured(cfg: *const Ra8DacBCfg) callconv(.c) u16;

pub export var g_dac_waveform_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{};
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    const cfg: Ra8DacBCfg = .{
        .vref = k_ra8_dac_b_vref_normal,
        .data_format = k_ra8_dac_b_format_right,
        .internal_output_enabled = false,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    if (ra8_dac_b_init_configured(&cfg) != k_ra8_ok) panicHalt();
}

fn oneTrianglePeriod() u16 {
    const step: u16 = k_dac_demo_max_code / k_dac_demo_steps;
    var i: u16 = 0;
    while (i < k_dac_demo_steps) : (i += 1) {
        const code: u16 = i * step;
        if (hal.abi.ra8_dac_b_write(k_dac_demo_channel, code) != k_ra8_ok) return k_ra8_err_hw_error;
        core.time.delayMs(k_dac_demo_step_ms);
    }
    i = k_dac_demo_steps;
    while (i > 0) : (i -= 1) {
        const code: u16 = (i - 1) * step;
        if (hal.abi.ra8_dac_b_write(k_dac_demo_channel, code) != k_ra8_ok) return k_ra8_err_hw_error;
        core.time.delayMs(k_dac_demo_step_ms);
    }
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const tick: *volatile u32 = &g_dac_waveform_tick;
    while (true) {
        if (oneTrianglePeriod() != k_ra8_ok) break;
        tick.* += 1;
    }
    panicHalt();
}
