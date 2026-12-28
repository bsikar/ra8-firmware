//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the DOTF state table and ra8_dotf_clear_status (RA8FW-835).
//! s_dotf_state is defined here under its C name; the other dotf_*.zig
//! units read and write it through an extern declaration.

const common = @import("hal_common.zig");
const power = @import("internal/dotf_power.zig");
const state = @import("internal/dotf_state.zig");
const status = @import("internal/dotf_status.zig");

/// Per-channel state, zeroed like the C static it replaces.
pub const ra8_dotf_state_slot = common.SharedVar([power.channel_count]state.ChanState, "__ra8_hal_dotf_state_ra8_dotf_state", @splat(.{}));

const Reg = struct {
    p: *volatile u32,
    pub fn write(self: Reg, v: u32) void {
        self.p.* = v;
    }
};

pub fn ra8_dotf_clear_status(channel: u8) u16 {
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    const r = Reg{ .p = @ptrFromInt(status.reg00(channel)) };
    state.clearStatus(r, &ra8_dotf_state_slot.ptr().*[channel]);
    return common.ok;
}
