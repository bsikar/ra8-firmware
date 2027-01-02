//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` SRAM ECC, wait-state, and security control.

const impl = @import("../internal/sram.zig");
const sec_impl = @import("../internal/sram_security.zig");
const unit = @import("../sram.zig");
const sec_unit = @import("../sram_security.zig");

pub const bank_count = impl.bank_count;
pub const BankCfg = impl.BankCfg;
pub const Config = impl.Config;
pub const BankInfo = impl.BankInfo;
pub const Status = sec_impl.Status;
pub const ErrFn = *const fn (ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) void;

pub const bankOk = impl.bankOk;
pub const bankSize = impl.bankSize;
pub const eccSize = impl.eccSize;
pub const wtscFor = impl.wtscFor;

pub const init = unit.ra8_sram_init;
pub const deinit = unit.ra8_sram_deinit;
pub const enterStop = unit.ra8_sram_enter_stop;
pub const exitStop = unit.ra8_sram_exit_stop;
pub const setMode = unit.ra8_sram_set_mode;
pub const setEccrgn = unit.ra8_sram_set_eccrgn;
pub const setWaitStateForClock = unit.ra8_sram_set_wait_state_for_clock;
pub const getStatus = unit.ra8_sram_get_status;
pub const clearStatus = unit.ra8_sram_clear_status;
pub const clearAddress = unit.ra8_sram_clear_address;
pub const zeroInitBank = unit.ra8_sram_zero_init_bank;
pub const selfTest = unit.ra8_sram_self_test;
pub const getBankInfo = unit.ra8_sram_get_bank_info;

pub const setSecurity = sec_unit.ra8_sram_set_security;
pub const setEccSecurity = sec_unit.ra8_sram_set_ecc_security;
pub const setBoundary = sec_unit.ra8_sram_set_boundary;
pub const attachHandler = sec_unit.ra8_sram_attach_handler;
pub const attachBankHandler = sec_unit.ra8_sram_attach_bank_handler;
pub const dispatch = sec_unit.ra8_sram_dispatch;
pub const dispatchFromEsr = sec_unit.ra8_sram_dispatch_from_esr;
