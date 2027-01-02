//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Reset Cause and Software Reset control.

const impl = @import("../internal/reset.zig");
const d_rst = @import("../direct/reset.zig");

pub const Raw = impl.Raw;

pub const init = d_rst.ra8_reset_init;
pub const getCause = d_rst.ra8_reset_get_cause;
pub const getRaw = d_rst.ra8_reset_get_raw;
pub const clearCause = d_rst.ra8_reset_clear_cause;
pub const getAttribution = d_rst.ra8_reset_get_attribution;
pub const softwareReset = d_rst.ra8_reset_software_reset;
pub const setSourceMask = d_rst.ra8_reset_set_source_mask;
pub const getSourceMask = d_rst.ra8_reset_get_source_mask;
pub const testOnlyResetState = d_rst.ra8_reset_test_only_reset_state;
