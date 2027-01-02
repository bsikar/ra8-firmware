//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Default `boot_options` values for standalone syntax/type checking of RA8
//! and RA4 boot units.

pub const McuVariant = enum { ra8d2, ra8p1, ra8e1, ra4t1 };

pub const trust_zone: bool = false;
pub const cache_mpu: bool = false;
pub const mpu_via_hal: bool = false;
pub const cache_via_hal: bool = false;
pub const cgc_before_tz: bool = false;
pub const ns_xip: bool = false;
pub const is_ra8p1: bool = false;
pub const is_cpu1: bool = false;
pub const mcu_variant: McuVariant = .ra8d2;
