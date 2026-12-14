//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` BLE host-test loopback helpers.

const ble_mod = @import("../internal/ble.zig");

pub const adv_data_max: u8 = ble_mod.adv_data_max;
pub const Config = ble_mod.Config;
pub const Transport = ble_mod.Transport;

pub extern fn ra8_ble_test_bind_loopback() callconv(.c) u16;
pub extern fn ra8_ble_test_reset_capture() callconv(.c) void;
pub extern fn ra8_ble_test_inject_rx(bytes: ?[*]const u8, len: u16) callconv(.c) void;
pub extern fn ra8_ble_test_tx_capture(out_len: ?*u16) callconv(.c) [*]const u8;
