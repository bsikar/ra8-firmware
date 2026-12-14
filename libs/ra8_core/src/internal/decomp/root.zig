//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig decompression policy and budget module.

pub const policy = @import("decomp_policy");
pub const ratio = @import("decomp_ratio");
pub const budget = @import("decomp_budget");
pub const zip_eocd = @import("decomp_zip_eocd");
const err = @import("err");

pub const Limits = policy.Limits;
pub const Budget = budget.Budget;
pub const Breach = budget.Breach;
pub const defaults = policy.defaults;

pub fn defaultLimits() Limits {
    return policy.default();
}

pub fn checkDeclared(limits: Limits, comp_size: u64, out_size: u64) Breach!void {
    return budget.checkDeclared(limits, comp_size, out_size);
}

pub fn breachToCode(breach: Breach) err.ra8_err_t {
    return switch (breach) {
        .OutputCap => err.k_ra8_err_decomp_output_cap,
        .Ratio => err.k_ra8_err_decomp_ratio,
        .Entries => err.k_ra8_err_decomp_entries,
        .Iterations => err.k_ra8_err_decomp_iterations,
        .Depth => err.k_ra8_err_decomp_depth,
    };
}
