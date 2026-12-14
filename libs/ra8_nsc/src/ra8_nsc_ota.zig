//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers: OTA bank-commit + flash-bank-config write.

const abi = @import("internal/abi.zig");
const cmse = @import("internal/cmse.zig");

const k_ra8_ota_bank_a: u8 = 0;
const k_ra8_ota_bank_b: u8 = 1;

const sa_abi = @import("ra8_secure_app").abi;
const ra8_ota_commit_swap_bank = sa_abi.ra8_ota_commit_swap_bank;
const ra8_ota_commit_set_bank_config = sa_abi.ra8_ota_commit_set_bank_config;

fn otaCommit(target_bank: u8) callconv(.c) abi.Err {
    if (target_bank != k_ra8_ota_bank_a and target_bank != k_ra8_ota_bank_b) {
        return abi.k_ra8_err_invalid_arg;
    }
    return ra8_ota_commit_swap_bank(target_bank);
}

fn flashBankConfig(raw_value: u32) callconv(.c) abi.Err {
    return ra8_ota_commit_set_bank_config(raw_value);
}

comptime {
    cmse.exportVeneer("ra8_nsc_ota_commit", &otaCommit, .u16_err);
    cmse.exportVeneer("ra8_nsc_flash_bank_config", &flashBankConfig, .u16_err);
}
