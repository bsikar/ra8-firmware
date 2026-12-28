//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_i2c error-status helpers (RA8FW-694), moved out of
//! ra8_i2c_config. Init and deinit moved to i2c_config.zig (RA8FW-702).

const common = @import("../hal_common.zig");
const st = @import("../internal/i2c_status.zig");

/// Owned by i2c_xfer.zig, declared in ra8_i2c_internal.
const tag: [:0]const u8 = "I2C";

fn icsr2(channel: u8) ?*volatile u8 {
    const addr = st.icsr2Addr(channel) orelse return null;
    return @ptrFromInt(addr);
}

pub fn ra8_i2c_get_errors(channel: u8, out_mask: ?*u8) u16 {
    const out = out_mask orelse {
        common.logError(tag, "i2c_get_errors: out_mask");
        return common.err_null_ptr;
    };
    const reg = icsr2(channel) orelse return common.err_invalid_arg;
    out.* = st.decode(reg.*);
    return common.ok;
}

pub fn ra8_i2c_clear_errors(channel: u8) u16 {
    const reg = icsr2(channel) orelse return common.err_invalid_arg;
    st.clear(reg);
    return common.ok;
}
