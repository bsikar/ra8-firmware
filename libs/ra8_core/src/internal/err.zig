//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical `ra8_err_t` vocabulary for Zig modules, matching `inc/ra8_err.h`.

const err_names = @import("log_err_names");

pub const ra8_err_t = u16;

pub const k_ra8_ok: ra8_err_t = 0;

// Generic (0x1xx)
pub const k_ra8_fail: ra8_err_t = 0x101;
pub const k_ra8_err_no_mem: ra8_err_t = 0x102;
pub const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
pub const k_ra8_err_invalid_state: ra8_err_t = 0x104;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x105;
pub const k_ra8_err_not_found: ra8_err_t = 0x106;
pub const k_ra8_err_not_supported: ra8_err_t = 0x107;
pub const k_ra8_err_timeout: ra8_err_t = 0x108;
pub const k_ra8_err_busy: ra8_err_t = 0x109;
pub const k_ra8_err_no_data: ra8_err_t = 0x10A;
pub const k_ra8_err_would_block: ra8_err_t = 0x10B;
pub const k_ra8_err_exists: ra8_err_t = 0x10C;
pub const k_ra8_err_empty: ra8_err_t = 0x10D;
pub const k_ra8_err_cancelled: ra8_err_t = 0x10E;
pub const k_ra8_err_not_initialized: ra8_err_t = 0x10F;
pub const k_ra8_err_estop: ra8_err_t = 0x110;
pub const k_ra8_err_not_empty: ra8_err_t = 0x111;
pub const k_ra8_err_access_denied: ra8_err_t = 0x112;

// Hardware (0x2xx)
pub const k_ra8_err_hw_init_failed: ra8_err_t = 0x201;
pub const k_ra8_err_hw_not_ready: ra8_err_t = 0x202;
pub const k_ra8_err_hw_timeout: ra8_err_t = 0x203;
pub const k_ra8_err_hw_error: ra8_err_t = 0x204;
pub const k_ra8_err_gpio_conflict: ra8_err_t = 0x205;
pub const k_ra8_err_gpio_invalid_port: ra8_err_t = 0x206;
pub const k_ra8_err_gpio_invalid_pin: ra8_err_t = 0x207;
pub const k_ra8_err_out_of_range: ra8_err_t = 0x208;
pub const k_ra8_err_hw_unmapped: ra8_err_t = 0x209;

// RTOS (0x3xx)
pub const k_ra8_err_rtos_error: ra8_err_t = 0x301;
pub const k_ra8_err_rtos_thread_create: ra8_err_t = 0x302;
pub const k_ra8_err_rtos_semaphore: ra8_err_t = 0x303;
pub const k_ra8_err_rtos_mutex: ra8_err_t = 0x304;
pub const k_ra8_err_rtos_queue: ra8_err_t = 0x305;
pub const k_ra8_err_rtos_timer: ra8_err_t = 0x306;

// Communication (0x4xx)
pub const k_ra8_err_comm_error: ra8_err_t = 0x401;
pub const k_ra8_err_spi_error: ra8_err_t = 0x402;
pub const k_ra8_err_uart_error: ra8_err_t = 0x403;
pub const k_ra8_err_i2c_error: ra8_err_t = 0x404;
pub const k_ra8_err_crc_mismatch: ra8_err_t = 0x405;
pub const k_ra8_err_protocol_error: ra8_err_t = 0x406;
pub const k_ra8_err_nack: ra8_err_t = 0x407;
pub const k_ra8_err_conflict: ra8_err_t = 0x408;
pub const k_ra8_err_retry_limit: ra8_err_t = 0x409;

// Validation (0x5xx)
pub const k_ra8_err_validation_failed: ra8_err_t = 0x501;
pub const k_ra8_err_checksum_mismatch: ra8_err_t = 0x502;
pub const k_ra8_err_range_check_failed: ra8_err_t = 0x503;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;
pub const k_ra8_err_decomp_output_cap: ra8_err_t = 0x505;
pub const k_ra8_err_decomp_ratio: ra8_err_t = 0x506;
pub const k_ra8_err_decomp_entries: ra8_err_t = 0x507;
pub const k_ra8_err_decomp_depth: ra8_err_t = 0x508;
pub const k_ra8_err_decomp_iterations: ra8_err_t = 0x509;

pub inline fn isError(err: ra8_err_t) bool {
    return err != k_ra8_ok;
}

pub fn toStr(err: ra8_err_t) [:0]const u8 {
    return err_names.lookup(@as(c_int, err));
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
