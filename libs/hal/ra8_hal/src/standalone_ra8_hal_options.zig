//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Default `ra8_hal_options` values for standalone syntax/type checking.

pub const McuVariant = enum { ra8d2, ra8p1, ra8e1, ra4t1 };

pub const periph_ns_alias: bool = false;
pub const mcu_variant: McuVariant = .ra8d2;
pub const ofs1: u32 = 0xFFFFFFFF;
pub const ofs1_sec: u32 = 0xFFFFFFFF;
pub const off_target: bool = false;
pub const insecure_stub_crypto: bool = false;
