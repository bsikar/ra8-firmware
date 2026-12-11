//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_err_t` codes used by the RA8 RNG adapter (`libs/ra8_core/inc/ra8_err.h`).

pub const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const not_supported: u16 = 0x107;
};
