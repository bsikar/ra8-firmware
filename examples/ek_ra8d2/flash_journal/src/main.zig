//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Octo-SPI flash journal demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led2: u32 = 2;
const k_ra8_xspi_lio_1s1s1s: u16 = 0;

const k_journal_period_ms: u32 = 1000;
const k_journal_record_bytes: usize = 16;
const k_journal_record_addr: u32 = 0;
const k_journal_xspi_instance: u8 = 0;
const k_journal_counter_bytes: usize = 4;

const k_fj_step_init: u32 = 0;
const k_fj_step_erase_ok: u32 = 1;
const k_fj_step_program_ok: u32 = 2;
const k_fj_step_read_ok: u32 = 3;
const k_fj_step_compare_ok: u32 = 4;
const k_fj_step_erase_failed: u32 = 5;
const k_fj_step_program_failed: u32 = 6;
const k_fj_step_read_failed: u32 = 7;
const k_fj_step_compare_mismatch: u32 = 8;
const k_fj_err_none: u32 = 0xFFFF_FFFF;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

export var g_fj_match: u32 = 0;
export var g_fj_mismatch: u32 = 0;
export var g_fj_last_step: u32 = k_fj_step_init;
export var g_fj_last_counter: u32 = 0;
export var g_fj_last_echoed: u32 = 0;
export var g_fj_jedec_id: u32 = 0;
export var g_fj_expander_err: u32 = k_fj_err_none;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn packRecord(counter: u32, rec: *[k_journal_record_bytes]u8) void {
    var i: usize = 0;
    while (i < k_journal_counter_bytes) : (i += 1) {
        const shift: u5 = @intCast(8 * i);
        rec[i] = @truncate(counter >> shift);
    }
    while (i < k_journal_record_bytes) : (i += 1) {
        rec[i] = @intCast(i);
    }
}

fn unpackRecord(rec: *const [k_journal_record_bytes]u8) u32 {
    var v: u32 = 0;
    var i: usize = 0;
    while (i < k_journal_counter_bytes) : (i += 1) {
        const shift: u5 = @intCast(8 * i);
        v |= @as(u32, rec[i]) << shift;
    }
    return v;
}

fn roundTrip(counter: u32, echoed: *u32) u16 {
    var rec: [k_journal_record_bytes]u8 = undefined;
    var back: [k_journal_record_bytes]u8 = undefined;
    @as(*volatile u32, &g_fj_last_counter).* = counter;
    packRecord(counter, &rec);

    if (hal.abi.ra8_xspi_flash_erase_sector(k_journal_xspi_instance, k_journal_record_addr) != k_ra8_ok) {
        @as(*volatile u32, &g_fj_last_step).* = k_fj_step_erase_failed;
        return k_ra8_err_hw_error;
    }
    @as(*volatile u32, &g_fj_last_step).* = k_fj_step_erase_ok;

    if (hal.abi.ra8_xspi_flash_program(k_journal_xspi_instance, k_journal_record_addr, &rec, k_journal_record_bytes) != k_ra8_ok) {
        @as(*volatile u32, &g_fj_last_step).* = k_fj_step_program_failed;
        return k_ra8_err_hw_error;
    }
    @as(*volatile u32, &g_fj_last_step).* = k_fj_step_program_ok;

    if (hal.abi.ra8_xspi_flash_read(k_journal_xspi_instance, k_journal_record_addr, &back, k_journal_record_bytes) != k_ra8_ok) {
        @as(*volatile u32, &g_fj_last_step).* = k_fj_step_read_failed;
        return k_ra8_err_hw_error;
    }
    @as(*volatile u32, &g_fj_last_step).* = k_fj_step_read_ok;
    echoed.* = unpackRecord(&back);
    @as(*volatile u32, &g_fj_last_echoed).* = echoed.*;
    return k_ra8_ok;
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();

    const exp_err = board.io_expander.setOctospiActive();
    @as(*volatile u32, &g_fj_expander_err).* = exp_err;

    if (board.pins.xspiInit() != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_xspi_init(k_journal_xspi_instance, k_ra8_xspi_lio_1s1s1s) != k_ra8_ok) panicHalt();

    var jedec_id: u32 = 0;
    _ = hal.abi.ra8_xspi_flash_read_id(k_journal_xspi_instance, &jedec_id);
    @as(*volatile u32, &g_fj_jedec_id).* = jedec_id;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    var counter: u32 = 0;
    while (true) {
        var echoed: u32 = 0;
        const err = roundTrip(counter, &echoed);
        if (err == k_ra8_ok and echoed == counter) {
            _ = board.leds.toggle(k_ra8_board_led1);
            @as(*volatile u32, &g_fj_match).* += 1;
            @as(*volatile u32, &g_fj_last_step).* = k_fj_step_compare_ok;
        } else {
            _ = board.leds.toggle(k_ra8_board_led2);
            @as(*volatile u32, &g_fj_mismatch).* += 1;
            if (err == k_ra8_ok) {
                @as(*volatile u32, &g_fj_last_step).* = k_fj_step_compare_mismatch;
            }
        }
        counter +%= 1;
        core.time.delayMs(k_journal_period_ms);
    }
}
