//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-only stub clock profile with fixed synthetic rates.

/// Numeric `fw_clock_module_kind_t` values (pinned against `fw_if_clock.h`).
pub const core_kind: u8 = 1; // k_fw_clock_module_core
pub const uart_kind: u8 = 2; // k_fw_clock_module_uart
pub const spi_kind: u8 = 3; // k_fw_clock_module_spi

pub const Entry = struct {
    kind: u8,
    index: u8,
    rate_hz: u32,
};

pub const entries = [_]Entry{
    .{ .kind = core_kind, .index = 0, .rate_hz = 48_000_000 },
    .{ .kind = uart_kind, .index = 0, .rate_hz = 24_000_000 },
    .{ .kind = spi_kind, .index = 0, .rate_hz = 48_000_000 },
};

pub fn resolve(kind: u8, index: u8) ?u32 {
    if (index != 0) return null;

    for (entries) |e| {
        if (e.kind == kind) return e.rate_hz;
    }

    return null;
}
