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
