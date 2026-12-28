// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig flash test fixture types and constants for `tests/misc/tests/ra8_flash*.zig`.

const err = @import("fw_core").err;
pub const Ra8Err = err.Err;

pub const Ra8FlashWorld = u8;
pub const ra8_flash_world_ns: Ra8FlashWorld = 0;
pub const ra8_flash_world_s: Ra8FlashWorld = 1;

pub const Ra8FlashIrqSrc = u8;
pub const ra8_flash_irq_code_ecc_ted: Ra8FlashIrqSrc = 0;
pub const ra8_flash_irq_code_ecc_dec: Ra8FlashIrqSrc = 1;
pub const ra8_flash_irq_extra_ecc_ted: Ra8FlashIrqSrc = 2;
pub const ra8_flash_irq_extra_ecc_dec: Ra8FlashIrqSrc = 3;
pub const ra8_flash_irq_program_err: Ra8FlashIrqSrc = 4;
pub const ra8_flash_irq_extra_err: Ra8FlashIrqSrc = 5;
pub const ra8_flash_irq_extra_cmdlk: Ra8FlashIrqSrc = 6;
pub const ra8_flash_irq_extra_ready: Ra8FlashIrqSrc = 7;
pub const ra8_flash_irq_count: Ra8FlashIrqSrc = 8;

pub const Ra8FlashStartup = u8;
pub const ra8_flash_startup_default: Ra8FlashStartup = 0;
pub const ra8_flash_startup_alternate: Ra8FlashStartup = 1;
pub const ra8_flash_startup_btflg: Ra8FlashStartup = 2;

pub const Ra8FlashArcId = u8;
pub const ra8_flash_arc_sec: Ra8FlashArcId = 0;
pub const ra8_flash_arc_oembl: Ra8FlashArcId = 1;
pub const ra8_flash_arc_nsec_0: Ra8FlashArcId = 2;
pub const ra8_flash_arc_nsec_1: Ra8FlashArcId = 3;
pub const ra8_flash_arc_nsec_2: Ra8FlashArcId = 4;
pub const ra8_flash_arc_nsec_3: Ra8FlashArcId = 5;
pub const ra8_flash_arc_count: Ra8FlashArcId = 6;

pub const Ra8FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

pub const Ra8FlashStatusExt = extern struct {
    mrcps: u8 = 0,
    mastat: u8 = 0,
    mrezs: u8 = 0,
    mcmdr: u16 = 0,
    mstatr: u32 = 0,
};

pub const Ra8FlashStatus = extern struct {
    programming_busy: bool = false,
    erase_busy: bool = false,
    illegal_command: bool = false,
    voltage_error: bool = false,
    sector_protected: bool = false,
    program_error: bool = false,
    ecc_error: bool = false,
};

pub const Ra8FlashIsrEvent = extern struct {
    src: Ra8FlashIrqSrc = 0,
    fault_addr: u32 = 0,
    status_word: u32 = 0,
    user_ctx: ?*anyopaque = null,
};

pub const Ra8FlashCallback = ?*const fn (?*const Ra8FlashIsrEvent) callconv(.c) void;

pub const Ra8FlashTestConst = u32;
pub const test_mrcfreq_mhz: Ra8FlashTestConst = 200;
pub const test_mrefreq_mhz: Ra8FlashTestConst = 100;
pub const test_bad_freq: Ra8FlashTestConst = 0xFFFF;
pub const test_bad_efreq: Ra8FlashTestConst = 0x0200;

pub const Ra8FlashTestAddr = u32;
pub const test_addr_below_mram: Ra8FlashTestAddr = 0x01FFFFF0;
pub const test_addr_in_mram: Ra8FlashTestAddr = 0x02000020;
pub const test_addr_misaligned: Ra8FlashTestAddr = 0x02000005;
pub const test_addr_above_mram: Ra8FlashTestAddr = 0x02100000;
pub const test_addr_extra_in: Ra8FlashTestAddr = 0x02C9F040;
pub const test_addr_extra_bad: Ra8FlashTestAddr = 0x03100000;

pub fn make_cfg() Ra8FlashCfg {
    return .{
        .mrcfreq_mhz = @intCast(test_mrcfreq_mhz),
        .mrefreq_mhz = @intCast(test_mrefreq_mhz),
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}
