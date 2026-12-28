//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_dotf_enable / disable / set_sca_level / set_key_size
//! (RA8FW-840). The logic is in internal/dotf_ctrl.zig; the state table is
//! defined in dotf_state.zig.

const common = @import("hal_common.zig");
const ctrl = @import("internal/dotf_ctrl.zig");
const power = @import("internal/dotf_power.zig");
const state = @import("internal/dotf_state.zig");
const Regs = @import("dotf_regs.zig").Regs;

const tag = "DOTF";

inline fn ra8_dotf_state_ptr() *[power.channel_count]state.ChanState {
    return @ptrCast(@alignCast(@import("dotf_state.zig").ra8_dotf_state_slot.ptr()));
}

pub fn ra8_dotf_enable(channel: u8) u16 {
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    ctrl.enable(&ra8_dotf_state_ptr().*[channel], Regs.of(channel));
    common.logInfoVal(tag, "enable channel", channel);
    return common.ok;
}

pub fn ra8_dotf_disable(channel: u8) u16 {
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    ctrl.disable(&ra8_dotf_state_ptr().*[channel], Regs.of(channel));
    return common.ok;
}

pub fn ra8_dotf_set_sca_level(channel: u8, level: u8) u16 {
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    return ctrl.setSca(&ra8_dotf_state_ptr().*[channel], Regs.of(channel), level);
}

pub fn ra8_dotf_set_key_size(channel: u8, size: u32) u16 {
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    return ctrl.setKeySize(&ra8_dotf_state_ptr().*[channel], Regs.of(channel), size);
}
