//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Octo-SPI flash journal demo for EK-RA8D2.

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

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_io_expander_set_octospi_active() u16 {
    const Abi = struct {
        extern fn ra8_board_io_expander_set_octospi_active() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_io_expander_set_octospi_active());
}
inline fn ra8_board_xspi_pins_init() u16 {
    const Abi = struct {
        extern fn ra8_board_xspi_pins_init() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_xspi_pins_init());
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_xspi_init(instance: u8, mode: u16) u16;
extern fn ra8_xspi_flash_read_id(instance: u8, out_id: *u32) u16;
extern fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) u16;
extern fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: [*]const u8, len: u32) u16;
extern fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: [*]u8, len: u32) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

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

    if (ra8_xspi_flash_erase_sector(k_journal_xspi_instance, k_journal_record_addr) != k_ra8_ok) {
        @as(*volatile u32, &g_fj_last_step).* = k_fj_step_erase_failed;
        return k_ra8_err_hw_error;
    }
    @as(*volatile u32, &g_fj_last_step).* = k_fj_step_erase_ok;

    if (ra8_xspi_flash_program(k_journal_xspi_instance, k_journal_record_addr, &rec, k_journal_record_bytes) != k_ra8_ok) {
        @as(*volatile u32, &g_fj_last_step).* = k_fj_step_program_failed;
        return k_ra8_err_hw_error;
    }
    @as(*volatile u32, &g_fj_last_step).* = k_fj_step_program_ok;

    if (ra8_xspi_flash_read(k_journal_xspi_instance, k_journal_record_addr, &back, k_journal_record_bytes) != k_ra8_ok) {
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
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();

    const exp_err = ra8_board_io_expander_set_octospi_active();
    @as(*volatile u32, &g_fj_expander_err).* = exp_err;

    if (ra8_board_xspi_pins_init() != k_ra8_ok) panicHalt();
    if (ra8_xspi_init(k_journal_xspi_instance, k_ra8_xspi_lio_1s1s1s) != k_ra8_ok) panicHalt();

    var jedec_id: u32 = 0;
    _ = ra8_xspi_flash_read_id(k_journal_xspi_instance, &jedec_id);
    @as(*volatile u32, &g_fj_jedec_id).* = jedec_id;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    var counter: u32 = 0;
    while (true) {
        var echoed: u32 = 0;
        const err = roundTrip(counter, &echoed);
        if (err == k_ra8_ok and echoed == counter) {
            _ = ra8_board_led_toggle(k_ra8_board_led1);
            @as(*volatile u32, &g_fj_match).* += 1;
            @as(*volatile u32, &g_fj_last_step).* = k_fj_step_compare_ok;
        } else {
            _ = ra8_board_led_toggle(k_ra8_board_led2);
            @as(*volatile u32, &g_fj_mismatch).* += 1;
            if (err == k_ra8_ok) {
                @as(*volatile u32, &g_fj_last_step).* = k_fj_step_compare_mismatch;
            }
        }
        counter +%= 1;
        ra8_delay_ms(k_journal_period_ms);
    }
}
