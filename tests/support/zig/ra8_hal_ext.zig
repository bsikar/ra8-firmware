// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Umbrella Zig ABI bindings for retired `libs/hal/ra8_hal/inc/ra8_[k-z]*.h` headers.

pub const mpc = @import("ra8_mpc_api.zig").forC;
pub const rsip_ext = @import("ra8_rsip_ext_api.zig").forC;
pub const rtc = @import("ra8_rtc_api.zig").forC;
pub const usb_ext = @import("ra8_usb_ext_api.zig").forC;
pub const vin = @import("ra8_vin_api.zig").forC;
pub const vreg = @import("ra8_vreg_api.zig").forC;
