//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Event Link Controller (ELC).

const impl = @import("../internal/elc.zig");
const d_elc = @import("../direct/elc.zig");

pub const Error = impl.Error;
pub const Window = impl.Window;

pub const elsr_count = impl.elsr_count;
pub const segr_count = impl.segr_count;

pub const init = d_elc.ra8_elc_init;
pub const deinit = d_elc.ra8_elc_deinit;
pub const link = d_elc.ra8_elc_link;
pub const unlink = d_elc.ra8_elc_unlink;
pub const softwareTrigger = d_elc.ra8_elc_software_trigger;
pub const isEnabled = d_elc.ra8_elc_is_enabled;
