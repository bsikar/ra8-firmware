//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_dotf_set_region / select_region / get_active_region
//! (RA8FW-839). The logic is in internal/dotf_region.zig; the state table is
//! defined in dotf_state.zig.

const common = @import("hal_common.zig");
const power = @import("internal/dotf_power.zig");
const region = @import("internal/dotf_region.zig");
const state = @import("internal/dotf_state.zig");
const status = @import("internal/dotf_status.zig");

const tag = "DOTF";
const off_convareast: usize = 0x0;
const off_convaread: usize = 0x4;

inline fn ra8_dotf_state_ptr() *[power.channel_count]state.ChanState {
    return @ptrCast(@alignCast(@import("dotf_state.zig").ra8_dotf_state_slot.ptr()));
}

const Regs = struct {
    base: usize,
    fn word(self: Regs, off: usize) *volatile u32 {
        return @ptrFromInt(self.base + off);
    }
    pub fn writeEnd(self: Regs, v: u32) void {
        self.word(off_convaread).* = v;
    }
    pub fn writeStart(self: Regs, v: u32) void {
        self.word(off_convareast).* = v;
    }
};

pub fn ra8_dotf_set_region(channel: u8, r: ?*const state.Region) u16 {
    const reg = r orelse return common.nullPtr(tag, "region must not be nullptr");
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    const err = region.set(&ra8_dotf_state_ptr().*, channel, reg);
    if (err == region.conflict) common.logWarnVal(tag, "set_region overlaps other channel", channel);
    if (err == common.ok) common.logInfoVal(tag, "set_region staged channel", channel);
    return err;
}

pub fn ra8_dotf_select_region(channel: u8, region_id: u8) u16 {
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    const regs = Regs{ .base = status.base + @as(usize, channel) * status.stride };
    return region.select(&ra8_dotf_state_ptr().*[channel], region_id, regs);
}

pub fn ra8_dotf_get_active_region(channel: u8, out: ?*state.Region) u16 {
    const dst = out orelse return common.nullPtr(tag, "region must not be nullptr");
    if (!power.channelInRange(channel)) return common.err_invalid_arg;
    dst.* = region.active(&ra8_dotf_state_ptr().*[channel]) orelse return common.err_invalid_state;
    return common.ok;
}
