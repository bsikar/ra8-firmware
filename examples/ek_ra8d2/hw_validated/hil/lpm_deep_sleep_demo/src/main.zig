//! Deep-Sleep mode (LPMD=0, SCR.SLEEPDEEP=1) one-shot entry demo.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;
const k_ra8_sleep_mode_deep_sleep: u8 = 2;
const k_lpm_deep_park_blink_ms: u32 = 500;
const k_lpm_deep_baud: u32 = 115200;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;
const LpmConfig = extern struct { io_port_keep: bool = false, opa_bus_keep: bool = false, sscr_fast_return: bool = false, dcdc_softstart: u8 = 0, sscr_low_power: u8 = 0 };

comptime {
    if (@sizeOf(LpmConfig) != 5) @compileError("LpmConfig size mismatch");
}

const s_msg_boot = "lpm_deep: boot\r\n";
const s_msg_woke = "lpm_deep: woke\r\n";

export var g_lpm_deep_pre_count: u32 = 0;
export var g_lpm_deep_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = k_lpm_deep_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
    const lpm_cfg = LpmConfig{ .io_port_keep = false, .opa_bus_keep = true, .sscr_fast_return = false, .dcdc_softstart = k_ra8_lpm_dcssmode_128us, .sscr_low_power = k_ra8_lpm_ss2lp_default };
    if (hal.abi.ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const lpm_err = hal.abi.ra8_lpm_init(&lpm_cfg);
    if (hal.abi.ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(s_msg_boot);
    const pre: *volatile u32 = &g_lpm_deep_pre_count;
    pre.* += 1;
    if (hal.abi.ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const sleep_err = hal.abi.ra8_lpm_enter_sleep(k_ra8_sleep_mode_deep_sleep);
    if (hal.abi.ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (sleep_err != k_ra8_ok) panicHalt();
    const wake: *volatile u32 = &g_lpm_deep_wake_count;
    wake.* += 1;
    _ = board.console.write(s_msg_woke);
    while (true) {
        _ = board.leds.toggle(k_ra8_board_led1);
        core.time.delayMs(k_lpm_deep_park_blink_ms);
    }
}
