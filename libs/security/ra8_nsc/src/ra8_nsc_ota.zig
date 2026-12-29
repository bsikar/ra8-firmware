//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers: OTA bank-commit + flash-bank-config write.

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const ra8_ota_bank_a: u8 = 0;
const ra8_ota_bank_b: u8 = 1;

const sa_abi = @import("fw_secure_app").abi;
const fw_ota_commit_swap_bank = sa_abi.fw_ota_commit_swap_bank;
const fw_ota_commit_set_bank_config = sa_abi.fw_ota_commit_set_bank_config;

// Permanent TrustZone CMSE NSC entry veneer(s) (AAPCS across SG gateway).
pub fn otaCommit(target_bank: u8) callconv(.c) abi.Err {
    if (target_bank != ra8_ota_bank_a and target_bank != ra8_ota_bank_b) {
        return abi.invalid_arg;
    }
    return fw_ota_commit_swap_bank(target_bank);
}

pub fn flashBankConfig(raw_value: u32) callconv(.c) abi.Err {
    return fw_ota_commit_set_bank_config(raw_value);
}

comptime {
    cmse.exportVeneer("ra8_nsc_ota_commit", &otaCommit, .u16_err);
    cmse.exportVeneer("ra8_nsc_flash_bank_config", &flashBankConfig, .u16_err);
}
