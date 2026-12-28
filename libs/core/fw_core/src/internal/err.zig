//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical `Err` vocabulary for Zig modules.

const err_names = @import("log_err_names");

pub const Err = u16;
// Compat alias kept for external consumers (examples/*) until Phase B.
pub const ra8_err_t = Err;

pub const k_ra8_ok: Err = 0;

// Generic (0x1xx)
pub const k_ra8_fail: Err = 0x101;
pub const k_ra8_err_no_mem: Err = 0x102;
pub const k_ra8_err_invalid_arg: Err = 0x103;
pub const k_ra8_err_invalid_state: Err = 0x104;
pub const k_ra8_err_invalid_size: Err = 0x105;
pub const k_ra8_err_not_found: Err = 0x106;
pub const k_ra8_err_not_supported: Err = 0x107;
pub const k_ra8_err_timeout: Err = 0x108;
pub const k_ra8_err_busy: Err = 0x109;
pub const k_ra8_err_no_data: Err = 0x10A;
pub const k_ra8_err_would_block: Err = 0x10B;
pub const k_ra8_err_exists: Err = 0x10C;
pub const k_ra8_err_empty: Err = 0x10D;
pub const k_ra8_err_cancelled: Err = 0x10E;
pub const k_ra8_err_not_initialized: Err = 0x10F;
pub const k_ra8_err_estop: Err = 0x110;
pub const k_ra8_err_not_empty: Err = 0x111;
pub const k_ra8_err_access_denied: Err = 0x112;

// Hardware (0x2xx)
pub const k_ra8_err_hw_init_failed: Err = 0x201;
pub const k_ra8_err_hw_not_ready: Err = 0x202;
pub const k_ra8_err_hw_timeout: Err = 0x203;
pub const k_ra8_err_hw_error: Err = 0x204;
pub const k_ra8_err_gpio_conflict: Err = 0x205;
pub const k_ra8_err_gpio_invalid_port: Err = 0x206;
pub const k_ra8_err_gpio_invalid_pin: Err = 0x207;
pub const k_ra8_err_out_of_range: Err = 0x208;
pub const k_ra8_err_hw_unmapped: Err = 0x209;

// RTOS (0x3xx)
pub const k_ra8_err_rtos_error: Err = 0x301;
pub const k_ra8_err_rtos_thread_create: Err = 0x302;
pub const k_ra8_err_rtos_semaphore: Err = 0x303;
pub const k_ra8_err_rtos_mutex: Err = 0x304;
pub const k_ra8_err_rtos_queue: Err = 0x305;
pub const k_ra8_err_rtos_timer: Err = 0x306;

// Communication (0x4xx)
pub const k_ra8_err_comm_error: Err = 0x401;
pub const k_ra8_err_spi_error: Err = 0x402;
pub const k_ra8_err_uart_error: Err = 0x403;
pub const k_ra8_err_i2c_error: Err = 0x404;
pub const k_ra8_err_crc_mismatch: Err = 0x405;
pub const k_ra8_err_protocol_error: Err = 0x406;
pub const k_ra8_err_nack: Err = 0x407;
pub const k_ra8_err_conflict: Err = 0x408;
pub const k_ra8_err_retry_limit: Err = 0x409;

// Validation (0x5xx)
pub const k_ra8_err_validation_failed: Err = 0x501;
pub const k_ra8_err_checksum_mismatch: Err = 0x502;
pub const k_ra8_err_range_check_failed: Err = 0x503;
pub const k_ra8_err_null_ptr: Err = 0x504;
pub const k_ra8_err_decomp_output_cap: Err = 0x505;
pub const k_ra8_err_decomp_ratio: Err = 0x506;
pub const k_ra8_err_decomp_entries: Err = 0x507;
pub const k_ra8_err_decomp_depth: Err = 0x508;
pub const k_ra8_err_decomp_iterations: Err = 0x509;

pub inline fn isError(err: Err) bool {
    return err != k_ra8_ok;
}

pub fn toStr(err: Err) [:0]const u8 {
    return err_names.lookup(@as(i32, err));
}

// Short aliases matching zig_api.err
pub const ok = k_ra8_ok;
pub const fail = k_ra8_fail;
pub const no_mem = k_ra8_err_no_mem;
pub const invalid_arg = k_ra8_err_invalid_arg;
pub const invalid_state = k_ra8_err_invalid_state;
pub const invalid_size = k_ra8_err_invalid_size;
pub const not_found = k_ra8_err_not_found;
pub const not_supported = k_ra8_err_not_supported;
pub const timeout = k_ra8_err_timeout;
pub const busy = k_ra8_err_busy;
pub const not_initialized = k_ra8_err_not_initialized;
pub const hw_init_failed = k_ra8_err_hw_init_failed;
pub const hw_timeout = k_ra8_err_hw_timeout;
pub const gpio_conflict = k_ra8_err_gpio_conflict;
pub const crc_mismatch = k_ra8_err_crc_mismatch;
pub const nack = k_ra8_err_nack;
pub const validation_failed = k_ra8_err_validation_failed;
pub const null_ptr = k_ra8_err_null_ptr;
