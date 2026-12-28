const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u32 = 0;
const k_ra8_err_null_ptr: u32 = 0x504;

const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_4: u8 = 1;

const k_ra8_poeg_status_ssf: u32 = 8;
const k_ra8_poeg_status_st: u32 = 65536;

const poeg_demo_baud: u32 = 115200;
const poeg_demo_period_ms: u32 = 1000;
const poeg_demo_settle_ms: u32 = 2;
const poeg_demo_gpt_prd: u32 = 0x0000FFFF;
const poeg_demo_gpt_duty: u32 = 0x00008000;
const poeg_demo_gpt_channel: u8 = 0;
const poeg_demo_group: u8 = 0;

const Ra8BoardBringupCfg = board.bringup.Cfg;

const Ra8BoardBringupOut = board.bringup.Rates;

const Ra8GptCfg = hal.gpt.Cfg;

const Ra8PoegCfg = extern struct {
    enable_pin: bool,
    enable_ioc: bool,
    enable_osc_stop: bool,
    invert_input: bool,
};

extern fn ra8_poeg_init(group: u8, cfg: *const Ra8PoegCfg) callconv(.c) u16;
extern fn ra8_poeg_trigger_stop(group: u8) callconv(.c) u16;
extern fn ra8_poeg_get_status(group: u8, out_status: *u32) callconv(.c) u16;
extern fn ra8_poeg_clear_status(group: u8, mask: u32) callconv(.c) u16;

pub export var g_poeg_shutoffs: u32 = 0;
pub export var g_poeg_last_status: u32 = 0;
pub export var g_poeg_heartbeat: u32 = 0;
pub export var g_poeg_mismatch: u32 = 0;

const poeg_demo_ok_msg = "poeg: pwm=run shutoff=highZ reenable=on ok=Y\r\n";
const poeg_demo_bad_msg = "poeg: pwm=? shutoff=? reenable=? ok=N\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = poeg_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn armGpt() u32 {
    const cfg = Ra8GptCfg{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_4,
        .period = poeg_demo_gpt_prd,
        .duty_a = poeg_demo_gpt_duty,
        .duty_b = poeg_demo_gpt_duty,
        .auto_start = true,
    };
    return hal.abi.ra8_gpt_init(poeg_demo_gpt_channel, &cfg);
}

fn armPoeg() u32 {
    const cfg = Ra8PoegCfg{
        .enable_pin = false,
        .enable_ioc = false,
        .enable_osc_stop = false,
        .invert_input = false,
    };
    return ra8_poeg_init(poeg_demo_group, &cfg);
}

fn poegDemoCycle(out_ok: *bool) u32 {
    out_ok.* = false;

    var before: u32 = 0;
    const rd0 = hal.abi.ra8_gpt_read(poeg_demo_gpt_channel, &before);
    if (rd0 != k_ra8_ok) return rd0;

    const terr = ra8_poeg_trigger_stop(poeg_demo_group);
    if (terr != k_ra8_ok) return terr;

    var asserted: u32 = 0;
    const serr = ra8_poeg_get_status(poeg_demo_group, &asserted);
    if (serr != k_ra8_ok) return serr;

    const last_ptr: *volatile u32 = &g_poeg_last_status;
    last_ptr.* = asserted;
    const shutoff = (asserted & k_ra8_poeg_status_ssf) != 0;

    core.time.delayMs(poeg_demo_settle_ms);

    const cerr = ra8_poeg_clear_status(poeg_demo_group, k_ra8_poeg_status_ssf);
    if (cerr != k_ra8_ok) return cerr;

    var cleared: u32 = 0;
    const cs = ra8_poeg_get_status(poeg_demo_group, &cleared);
    if (cs != k_ra8_ok) return cs;

    const reenabled = (cleared & k_ra8_poeg_status_ssf) == 0;

    var after: u32 = 0;
    const rd1 = hal.abi.ra8_gpt_read(poeg_demo_gpt_channel, &after);
    if (rd1 != k_ra8_ok) return rd1;

    const running = after != before;
    out_ok.* = shutoff and reenabled and running;
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    if (armGpt() != k_ra8_ok) panicHalt();
    if (armPoeg() != k_ra8_ok) panicHalt();

    while (true) {
        var ok = false;
        const err = poegDemoCycle(&ok);
        const good = err == k_ra8_ok and ok;
        if (good) {
            _ = board.console.write(poeg_demo_ok_msg);
            _ = board.leds.toggle(k_ra8_board_led1);
            const p: *volatile u32 = &g_poeg_shutoffs;
            p.* = p.* + 1;
        } else {
            _ = board.console.write(poeg_demo_bad_msg);
            _ = board.leds.toggle(k_ra8_board_led2);
            const p: *volatile u32 = &g_poeg_mismatch;
            p.* = p.* + 1;
        }
        const hb: *volatile u32 = &g_poeg_heartbeat;
        hb.* = hb.* + 1;
        core.time.delayMs(poeg_demo_period_ms);
    }
}
