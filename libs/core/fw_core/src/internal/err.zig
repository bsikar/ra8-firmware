//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical `Err` vocabulary for Zig modules.

const err_names = @import("log_err_names");

pub const Err = u16;

pub const ok: Err = 0;

// Generic (0x1xx)
pub const fail: Err = 0x101;
pub const no_mem: Err = 0x102;
pub const invalid_arg: Err = 0x103;
pub const invalid_state: Err = 0x104;
pub const invalid_size: Err = 0x105;
pub const not_found: Err = 0x106;
pub const not_supported: Err = 0x107;
pub const timeout: Err = 0x108;
pub const busy: Err = 0x109;
pub const no_data: Err = 0x10A;
pub const would_block: Err = 0x10B;
pub const exists: Err = 0x10C;
pub const empty: Err = 0x10D;
pub const cancelled: Err = 0x10E;
pub const not_initialized: Err = 0x10F;
pub const estop: Err = 0x110;
pub const not_empty: Err = 0x111;
pub const access_denied: Err = 0x112;

// Hardware (0x2xx)
pub const hw_init_failed: Err = 0x201;
pub const hw_not_ready: Err = 0x202;
pub const hw_timeout: Err = 0x203;
pub const hw_error: Err = 0x204;
pub const gpio_conflict: Err = 0x205;
pub const gpio_invalid_port: Err = 0x206;
pub const gpio_invalid_pin: Err = 0x207;
pub const out_of_range: Err = 0x208;
pub const hw_unmapped: Err = 0x209;

// RTOS (0x3xx)
pub const rtos_error: Err = 0x301;
pub const rtos_thread_create: Err = 0x302;
pub const rtos_semaphore: Err = 0x303;
pub const rtos_mutex: Err = 0x304;
pub const rtos_queue: Err = 0x305;
pub const rtos_timer: Err = 0x306;

// Communication (0x4xx)
pub const comm_error: Err = 0x401;
pub const spi_error: Err = 0x402;
pub const uart_error: Err = 0x403;
pub const i2c_error: Err = 0x404;
pub const crc_mismatch: Err = 0x405;
pub const protocol_error: Err = 0x406;
pub const nack: Err = 0x407;
pub const conflict: Err = 0x408;
pub const retry_limit: Err = 0x409;

// Validation (0x5xx)
pub const validation_failed: Err = 0x501;
pub const checksum_mismatch: Err = 0x502;
pub const range_check_failed: Err = 0x503;
pub const null_ptr: Err = 0x504;
pub const decomp_output_cap: Err = 0x505;
pub const decomp_ratio: Err = 0x506;
pub const decomp_entries: Err = 0x507;
pub const decomp_depth: Err = 0x508;
pub const decomp_iterations: Err = 0x509;

pub inline fn isError(err: Err) bool {
    return err != ok;
}

pub fn toStr(err: Err) [:0]const u8 {
    return err_names.lookup(@as(i32, err));
}

// COMPAT(@fw-final-integrator): legacy `k_ra8_*` aliases retained until
// downstream libraries, examples, and tests migrate to the short names above.
pub const k_ra8_ok = ok;
pub const k_ra8_fail = fail;
pub const k_ra8_err_no_mem = no_mem;
pub const k_ra8_err_invalid_arg = invalid_arg;
pub const k_ra8_err_invalid_state = invalid_state;
pub const k_ra8_err_invalid_size = invalid_size;
pub const k_ra8_err_not_found = not_found;
pub const k_ra8_err_not_supported = not_supported;
pub const k_ra8_err_timeout = timeout;
pub const k_ra8_err_busy = busy;
pub const k_ra8_err_no_data = no_data;
pub const k_ra8_err_would_block = would_block;
pub const k_ra8_err_exists = exists;
pub const k_ra8_err_empty = empty;
pub const k_ra8_err_cancelled = cancelled;
pub const k_ra8_err_not_initialized = not_initialized;
pub const k_ra8_err_estop = estop;
pub const k_ra8_err_not_empty = not_empty;
pub const k_ra8_err_access_denied = access_denied;
pub const k_ra8_err_hw_init_failed = hw_init_failed;
pub const k_ra8_err_hw_not_ready = hw_not_ready;
pub const k_ra8_err_hw_timeout = hw_timeout;
pub const k_ra8_err_hw_error = hw_error;
pub const k_ra8_err_gpio_conflict = gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = gpio_invalid_pin;
pub const k_ra8_err_out_of_range = out_of_range;
pub const k_ra8_err_hw_unmapped = hw_unmapped;
pub const k_ra8_err_rtos_error = rtos_error;
pub const k_ra8_err_rtos_thread_create = rtos_thread_create;
pub const k_ra8_err_rtos_semaphore = rtos_semaphore;
pub const k_ra8_err_rtos_mutex = rtos_mutex;
pub const k_ra8_err_rtos_queue = rtos_queue;
pub const k_ra8_err_rtos_timer = rtos_timer;
pub const k_ra8_err_comm_error = comm_error;
pub const k_ra8_err_spi_error = spi_error;
pub const k_ra8_err_uart_error = uart_error;
pub const k_ra8_err_i2c_error = i2c_error;
pub const k_ra8_err_crc_mismatch = crc_mismatch;
pub const k_ra8_err_protocol_error = protocol_error;
pub const k_ra8_err_nack = nack;
pub const k_ra8_err_conflict = conflict;
pub const k_ra8_err_retry_limit = retry_limit;
pub const k_ra8_err_validation_failed = validation_failed;
pub const k_ra8_err_checksum_mismatch = checksum_mismatch;
pub const k_ra8_err_range_check_failed = range_check_failed;
pub const k_ra8_err_null_ptr = null_ptr;
pub const k_ra8_err_decomp_output_cap = decomp_output_cap;
pub const k_ra8_err_decomp_ratio = decomp_ratio;
pub const k_ra8_err_decomp_entries = decomp_entries;
pub const k_ra8_err_decomp_depth = decomp_depth;
pub const k_ra8_err_decomp_iterations = decomp_iterations;
