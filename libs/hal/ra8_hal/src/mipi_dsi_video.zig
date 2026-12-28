//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the MIPI DSI-2 video-mode surface,
//! RA8FW-652, replacing that block of ra8_mipi_dsi_dispatch. Struct
//! layouts are asserted against the C sizes at comptime; the bounded
//! status poll is the shared priv_ra8_mipi_dsi_internal_wait_eq.

const std = @import("std");
const common = @import("hal_common.zig");
const vd = @import("internal/mipi_dsi_video.zig");

const tag = "MIPI_DSI";
const base_addr: usize = 0x40346000;

comptime {
    std.debug.assert(@sizeOf(vd.VideoCfg) == 26);
    std.debug.assert(@offsetOf(vd.VideoCfg, "hsync_active_high") == 7);
    std.debug.assert(@offsetOf(vd.VideoCfg, "vertical_sync_lines") == 8);
    std.debug.assert(@offsetOf(vd.VideoCfg, "video_mode_delay") == 24);
    std.debug.assert(@sizeOf(vd.VideoTiming) == 16);
}

const dsi_lanes_mod = @import("internal/mipi_dsi_lanes.zig");
fn mipi_dsi_internal_wait_eq(reg: *const volatile u32, mask: u32, expect: u32) u16 {
    const PtrReader = struct {
        reg: *const volatile u32,
        pub fn read(r: @This()) u32 {
            return r.reg.*;
        }
    };
    return dsi_lanes_mod.waitEq(PtrReader{ .reg = reg }, mask, expect);
}

fn regPtr(off: u16) *volatile u32 {
    return @ptrFromInt(base_addr + off);
}

const Dsi = struct {
    pub const write32 = common.FixedMmio(base_addr).write32;
    pub fn waitEq(_: Dsi, off: u16, mask: u32, expect: u32) u16 {
        return mipi_dsi_internal_wait_eq(regPtr(off), mask, expect);
    }
    /// RA8_CHECK_NULL_PTR's single log line.
    pub const err = common.Log(tag).err;
};

const dsi = Dsi{};

export fn ra8_mipi_dsi_video_configure(vcfg: ?*const vd.VideoCfg) u16 {
    return vd.configure(dsi, vcfg);
}

export fn ra8_mipi_dsi_video_start(vcfg: ?*const vd.VideoCfg) u16 {
    return vd.start(dsi, vcfg);
}

export fn ra8_mipi_dsi_video_stop() u16 {
    return vd.stop(dsi);
}

export fn ra8_mipi_dsi_set_video_timing(timing: ?*const vd.VideoTiming) u16 {
    return vd.setVideoTiming(dsi, timing);
}
