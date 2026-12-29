//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SRAM ECC bring-up + error-status monitor demo (EK-RA8D2).
//! [Ring 6 / APP] {World: S}

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_ok: u16 = 0;
const not_initialized: u16 = 0x0501;
const ra8_board_led1: u8 = 0;
const ra8_board_led2: u8 = 1;
const ra8_board_bringup_led1: u32 = 0x1;
const ra8_board_bringup_led2: u32 = 0x2;
const ra8_sram_ecc_with_chk: u8 = 2;
const ra8_sram_on_error_interrupt: u8 = 0;
const ra8_sram_region_128kb: u8 = 1;

const ecc_demo_baud: u32 = 115200;
const ecc_demo_period_ms: u32 = 1000;
const ecc_demo_pat_xor: u32 = 0x5A5A5A5A;
const ecc_demo_bank: usize = 2;
const ecc_demo_test_words: u32 = 64;

const ecc_demo_ok_msg = "ecc: sram2 ecc=on rw=ok ok=Y\r\n";
const ecc_demo_bad_msg = "ecc: sram2 rw=BAD ok=N\r\n";

const Ra8BoardBringupCfg = board.bringup.Cfg;

const Ra8BoardBringupOut = board.bringup.Rates;

const Ra8SramBankCfg = extern struct {
    ecc_mode: u8 = 0,
    on_error: u8 = 0,
    enable_1bit_latch: bool = false,
    eccrgn: u8 = 0,
    zero_init: bool = false,
};

const Ra8SramSecurityCfg = extern struct {
    bank_ns: [4]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    _pad: [2]u8 = @splat(0),
    boundary_offset: [4]u32 = @splat(0),
};

const Ra8SramConfig = extern struct {
    banks: [4]Ra8SramBankCfg = @splat(.{}),
    security: Ra8SramSecurityCfg = .{},
    apply_security: bool = false,
};

const Ra8SramBankInfo = extern struct {
    bank: u8 = 0,
    data_base: usize = 0,
    _rest: [12]u8 = @splat(0),
};

const Ra8SramStatus = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    _addrs: [32]u8 = @splat(0),
};

comptime {
    if (@sizeOf(Ra8SramConfig) != 48) @compileError("Ra8SramConfig");
    if (@sizeOf(Ra8SramBankInfo) != 20 or @offsetOf(Ra8SramBankInfo, "data_base") != 4) @compileError("Ra8SramBankInfo");
    if (@sizeOf(Ra8SramStatus) != 36 or @offsetOf(Ra8SramStatus, "one_bit_mask") != 2 or @offsetOf(Ra8SramStatus, "two_bit_mask") != 3) @compileError("Ra8SramStatus");
}

pub export var g_ecc_ok: u32 = 0;
pub export var g_ecc_rw_ok: u32 = 0;
pub export var g_ecc_esr: u32 = 0;
pub export var g_ecc_1bit: u32 = 0;
pub export var g_ecc_2bit: u32 = 0;
pub export var g_ecc_heartbeat: u32 = 0;

var ecc_buf: ?[*]volatile u32 = null;

fn ra8_sram_init(cfg: ?*const Ra8SramConfig) u16 {
    return hal.abi.ra8_sram_init(cfg);
}
fn ra8_sram_get_bank_info(bank: u8, out_info: ?*Ra8SramBankInfo) u16 {
    return hal.abi.ra8_sram_get_bank_info(bank, out_info);
}
fn ra8_sram_get_status(out_status: ?*Ra8SramStatus) u16 {
    return hal.abi.ra8_sram_get_status(out_status);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn pattern(i: u32) u32 {
    return (i *% i) ^ ecc_demo_pat_xor;
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = ecc_demo_baud,
        .leds_mask = ra8_board_bringup_led1 | ra8_board_bringup_led2,
    };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(&cfg, &out) != ra8_ok) panicHalt();
}

fn configure() u16 {
    var cfg = Ra8SramConfig{};
    cfg.banks[ecc_demo_bank].ecc_mode = ra8_sram_ecc_with_chk;
    cfg.banks[ecc_demo_bank].on_error = ra8_sram_on_error_interrupt;
    cfg.banks[ecc_demo_bank].enable_1bit_latch = true;
    cfg.banks[ecc_demo_bank].eccrgn = ra8_sram_region_128kb;
    cfg.banks[ecc_demo_bank].zero_init = true;

    const ierr = ra8_sram_init(&cfg);
    if (ierr != ra8_ok) return ierr;

    var info = Ra8SramBankInfo{};
    const berr = ra8_sram_get_bank_info(@intCast(ecc_demo_bank), &info);
    if (berr != ra8_ok) return berr;
    ecc_buf = @ptrFromInt(info.data_base);
    return ra8_ok;
}

fn sample(out_ok: *bool) u16 {
    const buf = ecc_buf orelse return not_initialized;
    for (0..ecc_demo_test_words) |i| {
        buf[i] = pattern(@intCast(i));
    }
    var rw = true;
    for (0..ecc_demo_test_words) |i| {
        if (buf[i] != pattern(@intCast(i))) rw = false;
    }
    @as(*volatile u32, @ptrCast(&g_ecc_rw_ok)).* = if (rw) 1 else 0;

    var st = Ra8SramStatus{};
    const err = ra8_sram_get_status(&st);
    if (err != ra8_ok) return err;

    @as(*volatile u32, @ptrCast(&g_ecc_esr)).* = st.raw_esr;
    @as(*volatile u32, @ptrCast(&g_ecc_1bit)).* = st.one_bit_mask;
    @as(*volatile u32, @ptrCast(&g_ecc_2bit)).* = st.two_bit_mask;
    out_ok.* = rw;
    return ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (configure() != ra8_ok) panicHalt();

    while (true) {
        var ok = false;
        const err = sample(&ok);
        const good = err == ra8_ok and ok;
        @as(*volatile u32, @ptrCast(&g_ecc_ok)).* = if (good) 1 else 0;
        if (good) {
            _ = board.console.write(ecc_demo_ok_msg);
            _ = board.leds.toggle(ra8_board_led1);
        } else {
            _ = board.console.write(ecc_demo_bad_msg);
            _ = board.leds.toggle(ra8_board_led2);
        }
        const hb: *volatile u32 = @ptrCast(&g_ecc_heartbeat);
        hb.* +%= 1;
        core.time.delayMs(ecc_demo_period_ms);
    }
}
