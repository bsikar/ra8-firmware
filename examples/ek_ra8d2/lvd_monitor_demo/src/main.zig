//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Safe LVD / PVD VCC-monitor demo for the EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = u16;
const ra8_ok: Ra8Err = 0;
const ra8_board_bringup_led1: u32 = 0x1;
const ra8_board_bringup_led2: u32 = 0x2;
const ra8_board_led1: u8 = 0;
const ra8_board_led2: u8 = 1;

const ra8_prcr_addr: usize = 0x4001_E3FA;
const ra8_prcr_unlock_pvd: u16 = 0xA508;
const ra8_prcr_lock_all: u16 = 0xA500;

const ra8_lvd_ch1: u8 = 1;
const ra8_lvd_pvdlvl_2_80v: u8 = 9;
const ra8_lvd_edge_both: u8 = 2;
const ra8_lvd_irq_maskable: u8 = 1;
const ra8_lvd_response_none: u8 = 0;
const ra8_lvd_negate_after_voltage: u8 = 0;
const ra8_lvd_hysteresis_lvd: u8 = 0;
const ra8_lvd_loco_div_8: u8 = 2;

const lvd_demo_baud: u32 = 115200;
const lvd_demo_period_ms: u32 = 1000;
const lvd_demo_stab_ms: u32 = 1;

const Ra8BoardBringupCfg = board.bringup.Cfg;
const Ra8BoardBringupOut = board.bringup.Rates;
const Ra8LvdCfg = extern struct {
    threshold: u8,
    edge: u8,
    irq_type: u8,
    response: u8,
    negate: u8,
    hysteresis: u8,
    filter_div: u8,
    filter_en: bool,
    irq_enable: bool,
    clear_status: bool,
};
const Ra8LvdStatus = extern struct {
    crossed: bool = false,
    above: bool = false,
};

comptime {
    if (@sizeOf(Ra8LvdCfg) != 10) @compileError("Ra8LvdCfg size mismatch");
    if (@sizeOf(Ra8LvdStatus) != 2) @compileError("Ra8LvdStatus size mismatch");
}

fn ra8_lvd_channel_init(channel: u8, cfg: *const Ra8LvdCfg) Ra8Err {
    return hal.abi.ra8_lvd_channel_init(channel, cfg);
}
fn ra8_lvd_get_status(channel: u8, out_status: *Ra8LvdStatus) Ra8Err {
    return hal.abi.ra8_lvd_get_status(channel, out_status);
}
fn ra8_lvd_clear_status(channel: u8) Ra8Err {
    return hal.abi.ra8_lvd_clear_status(channel);
}

pub export var g_lvd_ok: u32 = 0;
pub export var g_lvd_mon_above: u32 = 0;
pub export var g_lvd_det: u32 = 0;
pub export var g_lvd_cfg_err: u32 = 0;
pub export var g_lvd_heartbeat: u32 = 0;

const lvd_demo_ok_msg = "lvd: pvd1 thr=2.80V mon=above det=0 ok=Y\r\n";
const lvd_demo_bad_msg = "lvd: pvd1 thr=2.80V mon=below ok=N\r\n";

fn writeVol(ptr: *u32, val: u32) void {
    @as(*volatile u32, @ptrCast(ptr)).* = val;
}

fn readVol(ptr: *const u32) u32 {
    return @as(*const volatile u32, @ptrCast(ptr)).*;
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: Ra8BoardBringupCfg = .{
        .console_baud = lvd_demo_baud,
        .leds_mask = ra8_board_bringup_led1 | ra8_board_bringup_led2,
    };
    var out: Ra8BoardBringupOut = .{};
    if (board.bringup.run(&cfg, &out) != ra8_ok) panicHalt();
}

fn configure() Ra8Err {
    const cfg: Ra8LvdCfg = .{
        .threshold = ra8_lvd_pvdlvl_2_80v,
        .edge = ra8_lvd_edge_both,
        .irq_type = ra8_lvd_irq_maskable,
        .response = ra8_lvd_response_none,
        .negate = ra8_lvd_negate_after_voltage,
        .hysteresis = ra8_lvd_hysteresis_lvd,
        .filter_div = ra8_lvd_loco_div_8,
        .filter_en = false,
        .irq_enable = false,
        .clear_status = true,
    };
    const prcr: *volatile u16 = @ptrFromInt(ra8_prcr_addr);
    prcr.* = ra8_prcr_unlock_pvd;
    const err = ra8_lvd_channel_init(ra8_lvd_ch1, &cfg);
    prcr.* = ra8_prcr_lock_all;
    writeVol(&g_lvd_cfg_err, if (err == ra8_ok) 0 else err);
    return err;
}

fn clearStartupDet() Ra8Err {
    const prcr: *volatile u16 = @ptrFromInt(ra8_prcr_addr);
    prcr.* = ra8_prcr_unlock_pvd;
    const err = ra8_lvd_clear_status(ra8_lvd_ch1);
    prcr.* = ra8_prcr_lock_all;
    asm volatile ("dsb 0xf" ::: .{ .memory = true });
    return err;
}

fn sample(out_ok: *bool) Ra8Err {
    var st: Ra8LvdStatus = .{};
    const err = ra8_lvd_get_status(ra8_lvd_ch1, &st);
    if (err != ra8_ok) return err;
    writeVol(&g_lvd_mon_above, if (st.above) 1 else 0);
    writeVol(&g_lvd_det, if (st.crossed) 1 else 0);
    out_ok.* = st.above and !st.crossed;
    return ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (configure() != ra8_ok) panicHalt();
    core.time.delayMs(lvd_demo_stab_ms);
    if (clearStartupDet() != ra8_ok) panicHalt();

    while (true) {
        var ok = false;
        const err = sample(&ok);
        const good = err == ra8_ok and ok;
        writeVol(&g_lvd_ok, if (good) 1 else 0);
        if (good) {
            _ = board.console.write(lvd_demo_ok_msg);
            _ = board.leds.toggle(ra8_board_led1);
        } else {
            _ = board.console.write(lvd_demo_bad_msg);
            _ = board.leds.toggle(ra8_board_led2);
        }
        writeVol(&g_lvd_heartbeat, readVol(&g_lvd_heartbeat) + 1);
        core.time.delayMs(lvd_demo_period_ms);
    }
}
