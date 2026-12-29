//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical error codes for `ra8_io`: imports directly from `fw_core.err`
//! when built in the workspace (`io_options.has_io_platform == true`) and
//! from `fw_if.err_mod` in standalone package tests.

const io_options = @import("io_options");

pub const Err = u16;

const src = if (io_options.has_io_platform) @import("fw_core").err else struct {
    const if_err = @import("fw_if").err_mod;

    pub const ok: Err = if_err.code_ok;
    pub const fail: Err = if_err.code_fail;
    pub const no_mem: Err = if_err.code_no_mem;
    pub const invalid_arg: Err = if_err.code_invalid_arg;
    pub const invalid_state: Err = if_err.code_invalid_state;
    pub const invalid_size: Err = if_err.code_invalid_size;
    pub const not_found: Err = if_err.code_not_found;
    pub const not_supported: Err = if_err.code_not_supported;
    pub const timeout: Err = if_err.code_timeout;
    pub const busy: Err = if_err.code_busy;
    pub const no_data: Err = if_err.code_no_data;
    pub const would_block: Err = if_err.code_would_block;
    pub const exists: Err = if_err.code_exists;
    pub const not_initialized: Err = if_err.code_not_initialized;
    pub const not_empty: Err = if_err.code_not_empty;
    pub const access_denied: Err = if_err.code_access_denied;
    pub const hw_error: Err = if_err.code_hw_error;
    pub const out_of_range: Err = if_err.code_out_of_range;
    pub const comm_error: Err = if_err.code_comm_error;
    pub const protocol_error: Err = if_err.code_protocol_error;
    pub const validation_failed: Err = if_err.code_validation_failed;
    pub const null_ptr: Err = if_err.code_null_ptr;
};

pub const ok: Err = src.ok;
pub const fail: Err = src.fail;
pub const no_mem: Err = src.no_mem;
pub const invalid_arg: Err = src.invalid_arg;
pub const invalid_state: Err = src.invalid_state;
pub const invalid_size: Err = src.invalid_size;
pub const not_found: Err = src.not_found;
pub const not_supported: Err = src.not_supported;
pub const timeout: Err = src.timeout;
pub const busy: Err = src.busy;
pub const no_data: Err = src.no_data;
pub const would_block: Err = src.would_block;
pub const exists: Err = src.exists;
pub const not_initialized: Err = src.not_initialized;
pub const not_empty: Err = src.not_empty;
pub const access_denied: Err = src.access_denied;
pub const hw_error: Err = src.hw_error;
pub const out_of_range: Err = src.out_of_range;
pub const comm_error: Err = src.comm_error;
pub const protocol_error: Err = src.protocol_error;
pub const validation_failed: Err = src.validation_failed;
pub const null_ptr: Err = src.null_ptr;
