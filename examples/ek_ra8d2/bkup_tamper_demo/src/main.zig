//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 VBATT backup tamper detection HAL demo (HUM Ch 12.3.7.4).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const err_ok: u16 = core.err.ok;
const err_invalid_arg: u16 = 0x103;
const err_null_ptr: u16 = 0x504;

const demo_baud: u32 = 115200;
const demo_period_ms: u32 = 1000;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &rates) != err_ok) panicHalt();
}

fn runSelfTest() bool {
    if (hal.bkup.tamperInit(null) != err_null_ptr) return false;

    const bad_nc = hal.bkup.TamperConfig{ .nc_width = 8 };
    if (hal.bkup.tamperInit(&bad_nc) != err_invalid_arg) return false;

    var bad_edge = hal.bkup.TamperConfig{};
    bad_edge.channels[0].edge = 2;
    if (hal.bkup.tamperInit(&bad_edge) != err_invalid_arg) return false;

    var bad_cap = hal.bkup.TamperConfig{};
    bad_cap.channels[1].capture_src = 2;
    if (hal.bkup.tamperInit(&bad_cap) != err_invalid_arg) return false;

    var cfg = hal.bkup.TamperConfig{ .nc_width = 2 };
    cfg.channels[0] = .{
        .input_enable = true,
        .noise_canceller_en = true,
        .edge = 1,
        .irq_enable = false,
        .clear_backup = false,
        .zeroize_huk = false,
        .capture_src = 0,
    };
    if (hal.bkup.tamperInit(&cfg) != err_ok) return false;

    if (hal.bkup.ra8_bkup_set_input_enable(3, true) != err_invalid_arg) return false;
    if (hal.bkup.ra8_bkup_set_input_enable(1, true) != err_ok) return false;
    if (hal.bkup.ra8_bkup_set_input_enable(1, false) != err_ok) return false;

    var high: bool = false;
    if (hal.bkup.ra8_bkup_read_input(0, null) != err_null_ptr) return false;
    if (hal.bkup.ra8_bkup_read_input(3, &high) != err_invalid_arg) return false;
    var ch: u8 = 0;
    while (ch < 3) : (ch += 1) {
        if (hal.bkup.ra8_bkup_read_input(ch, &high) != err_ok) return false;
    }

    if (hal.bkup.tamperDisable() != err_ok) return false;
    return true;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const ok = runSelfTest();
    while (true) {
        if (ok) {
            _ = board.console.write("bkup_tamper: init=ok io=ok disable=ok PASS\r\n");
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write("bkup_tamper: selftest FAIL\r\n");
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(demo_period_ms);
    }
}
