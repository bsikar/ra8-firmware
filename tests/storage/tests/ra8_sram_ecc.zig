//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ECC and runtime-control tests for the SRAM driver.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const Ra8SramEccMode = u8;
const ra8_sram_ecc_disabled: Ra8SramEccMode = 0;
const ra8_sram_ecc_no_check: Ra8SramEccMode = 1;
const ra8_sram_ecc_with_chk: Ra8SramEccMode = 2;

const Ra8SramOnError = u8;
const ra8_sram_on_error_interrupt: Ra8SramOnError = 0;
const ra8_sram_on_error_reset: Ra8SramOnError = 1;

const Ra8SramEccrgnSize = u8;
const ra8_sram_region_off: Ra8SramEccrgnSize = 0;
const ra8_sram_region_128kb: Ra8SramEccrgnSize = 1;
const ra8_sram_region_256kb: Ra8SramEccrgnSize = 2;
const ra8_sram_region_384kb: Ra8SramEccrgnSize = 3;
const ra8_sram_region_512kb: Ra8SramEccrgnSize = 4;

const Ra8SramBankCfg = extern struct {
    ecc_mode: Ra8SramEccMode = 0,
    on_error: Ra8SramOnError = 0,
    enable_1bit_latch: bool = false,
    eccrgn: Ra8SramEccrgnSize = 0,
    zero_init: bool = false,
};

const Ra8SramSecurityCfg = extern struct {
    bank_ns: [soc.sram.ra8_sram_bank_count]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    boundary_offset: [soc.sram.ra8_sram_bank_count]u32 = @splat(0),
};

const Ra8SramConfig = extern struct {
    banks: [soc.sram.ra8_sram_bank_count]Ra8SramBankCfg = @splat(.{}),
    security: Ra8SramSecurityCfg = .{},
    apply_security: bool = false,
};

const Ra8SramStatus = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    addr_1bit: [soc.sram.ra8_sram_bank_count]usize = @splat(0),
    addr_2bit: [soc.sram.ra8_sram_bank_count]usize = @splat(0),
};

const Ra8SramBankInfo = extern struct {
    bank: u8 = 0,
    data_base: usize = 0,
    data_size: u32 = 0,
    ecc_base: usize = 0,
    ecc_size: u32 = 0,
};

const t_ear_bank_first: u32 = 0x1000;
const t_ear_bank_mid: u32 = 0x2000;
const t_ear_bank_last: u32 = 0x3000;
const t_dword_fill: u64 = 0xDEADBEEFCAFEBABE;

const ra8_sram_test_bank_first: u8 = 0;
const ra8_sram_test_bank_one: u8 = 1;
const ra8_sram_test_bank_mid: u8 = 2;
const ra8_sram_test_bank_last: u8 = 3;
const ra8_sram_test_bank_bad: u8 = 4;
const ra8_sram_test_slot_bad: u8 = 2;

const ra8_sram_test_ctx_token: usize = 0xC0FFEE12;
const ra8_sram_test_bank_ctx_token: usize = 0xBEEF0001;
const ra8_sram_test_fault_addr: usize = 0x12340;

const ra8_sram_test_iclk_high: u32 = 200000000;
const ra8_sram_test_iclk_low: u32 = 100000000;
const ra8_sram_test_iclk_max: u32 = 250000000;
const ra8_sram_test_probe_off: u32 = 0x100;
const ra8_sram_test_sabar_off: u32 = 0x10000;
const ra8_sram_test_sabar_bad: u32 = 0x10001;

var cb_count: u32 = 0;
var cb_last_bank: u8 = 0;
var cb_last_2bit: bool = false;
var cb_last_addr: usize = 0;
var cb_last_ctx: ?*anyopaque = null;

var bank_cb_count: u32 = 0;
var bank_cb_last_bank: u8 = 0;
var bank_cb_last_2bit: bool = false;
var bank_cb_last_addr: usize = 0;
var bank_cb_last_ctx: ?*anyopaque = null;

fn stubErrorCb(ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void {
    cb_count += 1;
    cb_last_bank = bank;
    cb_last_2bit = is_2bit;
    cb_last_addr = err_addr;
    cb_last_ctx = ctx;
}

fn stubBankErrorCb(ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void {
    bank_cb_count += 1;
    bank_cb_last_bank = bank;
    bank_cb_last_2bit = is_2bit;
    bank_cb_last_addr = err_addr;
    bank_cb_last_ctx = ctx;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    cb_count = 0;
    cb_last_bank = 0;
    cb_last_2bit = false;
    cb_last_addr = 0;
    cb_last_ctx = null;
    bank_cb_count = 0;
    bank_cb_last_bank = 0;
    bank_cb_last_2bit = false;
    bank_cb_last_addr = 0;
    bank_cb_last_ctx = null;
}

fn makeDefaultCfg() Ra8SramConfig {
    var cfg: Ra8SramConfig = .{};
    for (0..soc.sram.ra8_sram_bank_count) |i| {
        cfg.banks[i].ecc_mode = ra8_sram_ecc_disabled;
        cfg.banks[i].on_error = ra8_sram_on_error_interrupt;
        cfg.banks[i].enable_1bit_latch = false;
        cfg.banks[i].eccrgn = ra8_sram_region_off;
        cfg.banks[i].zero_init = false;
    }
    cfg.apply_security = false;
    return cfg;
}

test "sram set_mode reprograms one bank" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));

    const bank_cfg: Ra8SramBankCfg = .{
        .ecc_mode = ra8_sram_ecc_with_chk,
        .on_error = ra8_sram_on_error_reset,
        .enable_1bit_latch = true,
        .eccrgn = ra8_sram_region_256kb,
        .zero_init = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_mode(ra8_sram_test_bank_mid, &bank_cfg));

    const regs = soc.sram.ra8_sram_regs();
    const cr = soc.sram.ra8_sram_cr_ptr(regs, ra8_sram_test_bank_mid).*;
    const want: u8 = soc.sram.ra8_sram_eccmod_with_chk | soc.sram.ra8_sram_cr_mask_oad | soc.sram.ra8_sram_cr_mask_e1stsen;
    try std.testing.expectEqual(want, cr);
    try std.testing.expectEqual(
        @as(u8, soc.sram.ra8_sram_eccrgn_256kb),
        soc.sram.ra8_sram_eccrgn_ptr(regs, ra8_sram_test_bank_mid).*,
    );
}

test "sram set_mode bad bank" {
    prep();
    const bank_cfg: Ra8SramBankCfg = .{
        .ecc_mode = ra8_sram_ecc_no_check,
        .on_error = ra8_sram_on_error_interrupt,
        .enable_1bit_latch = false,
        .eccrgn = ra8_sram_region_off,
        .zero_init = false,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_mode(ra8_sram_test_bank_bad, &bank_cfg));
}

test "sram set_mode null cfg" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_sram_set_mode(ra8_sram_test_bank_first, null));
}

test "sram set_eccrgn updates SRAMECCRGNn only" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_eccrgn(ra8_sram_test_bank_one, ra8_sram_region_384kb));
    const regs = soc.sram.ra8_sram_regs();
    try std.testing.expectEqual(
        @as(u8, soc.sram.ra8_sram_eccrgn_384kb),
        soc.sram.ra8_sram_eccrgn_ptr(regs, ra8_sram_test_bank_one).*,
    );
}

test "sram set_eccrgn bank3 over 128 KB rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_eccrgn(ra8_sram_test_bank_last, ra8_sram_region_256kb));
}

test "sram init/deinit never touch SRAMWTSC" {
    prep();
    const regs = soc.sram.ra8_sram_regs();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_wait_state_for_clock(ra8_sram_test_iclk_high, ra8_sram_test_iclk_max));
    try std.testing.expectEqual(@as(u8, soc.sram.ra8_sram_wtsc_wten), regs.*.SRAMWTSC);

    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));
    try std.testing.expectEqual(@as(u8, soc.sram.ra8_sram_wtsc_wten), regs.*.SRAMWTSC);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_deinit());
    try std.testing.expectEqual(@as(u8, soc.sram.ra8_sram_wtsc_wten), regs.*.SRAMWTSC);
}

test "sram set_wait_state_for_clock follows HUM threshold" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_wait_state_for_clock(ra8_sram_test_iclk_high, ra8_sram_test_iclk_max));
    const regs = soc.sram.ra8_sram_regs();
    try std.testing.expectEqual(@as(u8, soc.sram.ra8_sram_wtsc_wten), regs.*.SRAMWTSC);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_wait_state_for_clock(ra8_sram_test_iclk_low, ra8_sram_test_iclk_max));
    try std.testing.expectEqual(@as(u8, 0), regs.*.SRAMWTSC);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_wait_state_for_clock(0, ra8_sram_test_iclk_max));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_wait_state_for_clock(ra8_sram_test_iclk_high, 0));
}

test "sram status decodes per-bank flags" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));

    const regs = soc.sram.ra8_sram_regs();
    regs.*.SRAMESR = soc.sram.ra8_sram_err_bank0_1bit | soc.sram.ra8_sram_err_bank3_2bit;
    regs.*.SRAMEAR[ra8_sram_test_bank_first][0] = ra8_sram_test_fault_addr;
    regs.*.SRAMEAR[ra8_sram_test_bank_last][1] = ra8_sram_test_fault_addr;

    var out: Ra8SramStatus = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_get_status(&out));
    try std.testing.expectEqual(@as(u16, soc.sram.ra8_sram_err_bank0_1bit | soc.sram.ra8_sram_err_bank3_2bit), out.raw_esr);
    try std.testing.expectEqual(@as(u8, 0x01), out.one_bit_mask);
    try std.testing.expectEqual(@as(u8, 0x08), out.two_bit_mask);
    const want_abs: usize = soc.sram.ra8_sram_data_base_addr + ra8_sram_test_fault_addr;
    try std.testing.expectEqual(want_abs, out.addr_1bit[ra8_sram_test_bank_first]);
    try std.testing.expectEqual(want_abs, out.addr_2bit[ra8_sram_test_bank_last]);
}

test "sram status null out" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_sram_get_status(null));
}

test "sram clear_status writes ESCLR" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_clear_status(soc.sram.ra8_sram_err_bank2_2bit));
    try std.testing.expectEqual(@as(u16, soc.sram.ra8_sram_err_bank2_2bit), soc.sram.ra8_sram_regs().*.SRAMESCLR);
}

test "sram clear_status rejects reserved bits" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_clear_status(0x0100));
}

test "sram clear_address writes single ESCLR bit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_clear_address(ra8_sram_test_bank_one, soc.sram.ra8_sram_ear_slot_2bit));
    try std.testing.expectEqual(@as(u16, soc.sram.ra8_sram_err_bank1_2bit), soc.sram.ra8_sram_regs().*.SRAMESCLR);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_clear_address(ra8_sram_test_bank_bad, soc.sram.ra8_sram_ear_slot_1bit));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_clear_address(ra8_sram_test_bank_first, ra8_sram_test_slot_bad));
}

test "sram zero_init_bank writes 64-bit zero across the bank" {
    prep();
    const dst: [*]volatile u64 = @ptrCast(soc.sram.ra8_sram_bank_data_ptr(ra8_sram_test_bank_last));
    const bytes = soc.sram.ra8_sram_bank_size_bytes(ra8_sram_test_bank_last);
    const words = bytes >> @intCast(soc.sram.ra8_sram_ecc_word_shift);
    for (0..words) |i| {
        dst[i] = t_dword_fill;
    }

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_zero_init_bank(ra8_sram_test_bank_last));
    for (0..words) |i| {
        try std.testing.expectEqual(@as(u64, 0), dst[i]);
    }
    try std.testing.expectEqual(@as(u8, 0), soc.sram.ra8_sram_cr_ptr(soc.sram.ra8_sram_regs(), ra8_sram_test_bank_last).*);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_zero_init_bank(ra8_sram_test_bank_bad));
}

test "sram self_test reports a staged 1-bit latch as caught" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));

    const regs = soc.sram.ra8_sram_regs();
    regs.*.SRAMESR = soc.sram.ra8_sram_err_bank1_1bit;

    var caught = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_one, ra8_sram_test_probe_off, false, &caught));
    try std.testing.expect(caught);
    try std.testing.expectEqual(
        @as(u8, soc.sram.ra8_sram_cr_self_test_phase_verify),
        soc.sram.ra8_sram_cr_ptr(regs, ra8_sram_test_bank_one).*,
    );
}

test "sram self_test reports a staged 2-bit latch as caught" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));
    soc.sram.ra8_sram_regs().*.SRAMESR = soc.sram.ra8_sram_err_bank1_2bit;

    var caught = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_one, ra8_sram_test_probe_off, true, &caught));
    try std.testing.expect(caught);
}

test "sram self_test reports not-caught without the expected latch" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_init(&cfg));

    var caught = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_one, ra8_sram_test_probe_off, false, &caught));
    try std.testing.expect(!caught);

    soc.sram.ra8_sram_regs().*.SRAMESR = soc.sram.ra8_sram_err_bank1_1bit;
    caught = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_one, ra8_sram_test_probe_off, true, &caught));
    try std.testing.expect(!caught);
}

test "sram self_test rejects bad probe offset" {
    prep();
    var caught = false;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_first, 7, false, &caught));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_first, 0xFFFFFFF8, false, &caught));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_first, ra8_sram_test_probe_off, false, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_self_test(ra8_sram_test_bank_bad, ra8_sram_test_probe_off, false, &caught));
}

test "sram get_bank_info reports static layout" {
    prep();
    var info: Ra8SramBankInfo = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_get_bank_info(ra8_sram_test_bank_one, &info));
    try std.testing.expectEqual(ra8_sram_test_bank_one, info.bank);
    try std.testing.expectEqual(@as(usize, soc.sram.ra8_sram_data_base_addr + soc.sram.ra8_sram_bank1_data_off), info.data_base);
    try std.testing.expectEqual(@as(u32, soc.sram.ra8_sram_bank012_size), info.data_size);
    try std.testing.expectEqual(@as(usize, soc.sram.ra8_sram_data_base_addr + soc.sram.ra8_sram_ecc_bank1_off), info.ecc_base);
    try std.testing.expectEqual(@as(u32, soc.sram.ra8_sram_ecc_bank012_sz), info.ecc_size);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_get_bank_info(ra8_sram_test_bank_last, &info));
    try std.testing.expectEqual(@as(u32, soc.sram.ra8_sram_bank3_size), info.data_size);
    try std.testing.expectEqual(@as(u32, soc.sram.ra8_sram_ecc_bank3_sz), info.ecc_size);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_get_bank_info(ra8_sram_test_bank_bad, &info));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_sram_get_bank_info(ra8_sram_test_bank_first, null));
}

test "sram set_security writes SRAMSAR" {
    prep();
    const mask: u32 = soc.sram.ra8_sram_sar_bit_sa0 | soc.sram.ra8_sram_sar_bit_wtsa;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_security(mask));
    try std.testing.expectEqual(mask, soc.sram.ra8_sram_cpscu_regs().*.SRAMSAR);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_security(0xFFFFFFFF));
}

test "sram set_ecc_security writes SRAMESAR" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_ecc_security(true));
    try std.testing.expectEqual(@as(u32, soc.sram.ra8_sram_esar_bit_esa), soc.sram.ra8_sram_cpscu_regs().*.SRAMESAR);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_ecc_security(false));
    try std.testing.expectEqual(@as(u32, 0), soc.sram.ra8_sram_cpscu_regs().*.SRAMESAR);
}

test "sram set_boundary writes SRAMSABARn" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_boundary(ra8_sram_test_bank_mid, ra8_sram_test_sabar_off));
    try std.testing.expectEqual(ra8_sram_test_sabar_off, soc.sram.ra8_sram_cpscu_regs().*.SRAMSABAR[ra8_sram_test_bank_mid]);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_boundary(ra8_sram_test_bank_mid, ra8_sram_test_sabar_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_boundary(ra8_sram_test_bank_bad, ra8_sram_test_sabar_off));
}

test "sram attach rejects null fn" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_sram_attach_handler(null, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_sram_attach_bank_handler(ra8_sram_test_bank_first, null, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_attach_bank_handler(ra8_sram_test_bank_bad, stubBankErrorCb, null));
}

test "sram dispatch fires global + bank callbacks" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_attach_handler(stubErrorCb, @ptrFromInt(ra8_sram_test_ctx_token)));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_sram_attach_bank_handler(ra8_sram_test_bank_mid, stubBankErrorCb, @ptrFromInt(ra8_sram_test_bank_ctx_token)),
    );

    hal.abi.ra8_sram_dispatch(ra8_sram_test_bank_mid, true, ra8_sram_test_fault_addr);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(ra8_sram_test_bank_mid, cb_last_bank);
    try std.testing.expect(cb_last_2bit);
    try std.testing.expectEqual(ra8_sram_test_fault_addr, cb_last_addr);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrFromInt(ra8_sram_test_ctx_token)), cb_last_ctx);

    try std.testing.expectEqual(@as(u32, 1), bank_cb_count);
    try std.testing.expectEqual(ra8_sram_test_bank_mid, bank_cb_last_bank);
    try std.testing.expect(bank_cb_last_2bit);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrFromInt(ra8_sram_test_bank_ctx_token)), bank_cb_last_ctx);

    hal.abi.ra8_sram_dispatch(ra8_sram_test_bank_bad, false, ra8_sram_test_fault_addr);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(@as(u32, 1), bank_cb_count);
}

test "sram dispatch_from_esr fans every set bit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_attach_handler(stubErrorCb, @ptrFromInt(ra8_sram_test_ctx_token)));

    const regs = soc.sram.ra8_sram_regs();
    regs.*.SRAMESR = soc.sram.ra8_sram_err_bank0_1bit | soc.sram.ra8_sram_err_bank2_2bit | soc.sram.ra8_sram_err_bank3_1bit;
    regs.*.SRAMEAR[ra8_sram_test_bank_first][0] = t_ear_bank_first;
    regs.*.SRAMEAR[ra8_sram_test_bank_mid][1] = t_ear_bank_mid;
    regs.*.SRAMEAR[ra8_sram_test_bank_last][0] = t_ear_bank_last;

    var snapshot: Ra8SramStatus = .{};
    const fired = hal.abi.ra8_sram_dispatch_from_esr(&snapshot);
    const want: u16 = soc.sram.ra8_sram_err_bank0_1bit | soc.sram.ra8_sram_err_bank2_2bit | soc.sram.ra8_sram_err_bank3_1bit;
    try std.testing.expectEqual(want, fired);
    try std.testing.expectEqual(@as(u32, 3), cb_count);
    try std.testing.expectEqual(fired, snapshot.raw_esr);
}

test "sram MC/DC: set_wait_state_for_clock 2-cond decision" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_sram_set_wait_state_for_clock(ra8_sram_test_iclk_high, ra8_sram_test_iclk_max));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_wait_state_for_clock(0, ra8_sram_test_iclk_max));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_sram_set_wait_state_for_clock(ra8_sram_test_iclk_high, 0));
}
