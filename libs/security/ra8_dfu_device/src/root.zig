//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig module root for `ra8_dfu_device` (native `ra8_usb_core` DFU device class glue).

pub const device = @import("device_api");
pub const abi = device;

pub const setTarget = device.ra8_dfu_device_set_target;
pub const start = device.ra8_dfu_device_start;
pub const workerStep = device.ra8_dfu_device_worker_step;
pub const imageLen = device.ra8_dfu_device_image_len;
pub const blockWrites = device.ra8_dfu_device_block_writes;
pub const manifested = device.ra8_dfu_device_manifested;
pub const lastError = device.ra8_dfu_device_last_error;
pub const committed = device.ra8_dfu_device_committed;

test {
    _ = @import("device");
}
