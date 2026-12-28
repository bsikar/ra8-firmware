//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified pure-Zig ESP-Hosted port module (zero internal C-ABI externs/exports).

const compat = @import("compat_exports.zig").esp_port;

pub const types = @import("esp_hosted_types.zig");
pub const tx = @import("esp_hosted_tx.zig");
pub const pins = @import("ra8_esp_hosted_pins.zig");
pub const fmt = compat.fmt;
pub const log = compat.log;
pub const osi_absent = compat.osi_absent;
pub const spi = compat.spi;
pub const gpio_edge = compat.gpio_edge;
pub const gpio = compat.gpio;
pub const rtos_pool = compat.rtos_pool;
pub const rtos_sync = compat.rtos_sync;
pub const rtos = compat.rtos;
pub const osi = compat.osi;
pub const port = compat.port;
pub const c6link = @import("ra8_esp_hosted_c6link.zig");
