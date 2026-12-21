//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root module for `libs/fw_board_rp2350` — generic Raspberry Pi RP2350
//! (Armv8-M Cortex-M33) board support and neutral `libs/if` HAL adapters
//! (RA8FW-1828, RA8FW-1829).

pub const startup = @import("startup.zig");
pub const context_switch = @import("context_switch.zig");
pub const mpu = @import("mpu.zig");
pub const if_gpio = @import("if_gpio.zig");
pub const if_uart = @import("if_uart.zig");
pub const if_spi = @import("if_spi.zig");
pub const if_i2c = @import("if_i2c.zig");
pub const if_flash = @import("if_flash.zig");

// --- tests ---

test {
    _ = startup;
    _ = context_switch;
    _ = mpu;
    _ = if_gpio;
    _ = if_uart;
    _ = if_spi;
    _ = if_i2c;
    _ = if_flash;
}
