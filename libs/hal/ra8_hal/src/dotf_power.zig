//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_dotf_open / close / set_region_window / enter_stop /
//! exit_stop (RA8FW-581). The DOTF primitives are in the other dotf_*.zig units.

const common = @import("hal_common.zig");
const power = @import("internal/dotf_power.zig");

const tag = "DOTF";

inline fn ra8_dotf_init() u16 {
    const target = @import("dotf_life.zig").ra8_dotf_init;
    return common.coerceRet(u16, target());
}
inline fn ra8_dotf_deinit() u16 {
    const target = @import("dotf_life.zig").ra8_dotf_deinit;
    return common.coerceRet(u16, target());
}
const dotf_ctrl = @import("dotf_ctrl.zig");
const dotf_key = @import("dotf_key.zig");
const dotf_region = @import("dotf_region.zig");
fn ra8_dotf_install_key(channel: u8, handle: *const power.KeyHandle) u16 {
    return dotf_key.ra8_dotf_install_key(channel, @ptrCast(handle));
}
fn ra8_dotf_set_iv(channel: u8, iv_words: [*]const u32) u16 {
    return dotf_key.ra8_dotf_set_iv(channel, @ptrCast(iv_words));
}
fn ra8_dotf_set_region(channel: u8, region: *const power.Region) u16 {
    return dotf_region.ra8_dotf_set_region(channel, @ptrCast(region));
}
const ra8_dotf_select_region = dotf_region.ra8_dotf_select_region;
const ra8_dotf_set_sca_level = dotf_ctrl.ra8_dotf_set_sca_level;
const ra8_dotf_enable = dotf_ctrl.ra8_dotf_enable;

/// Binds the orchestration in internal/dotf_power.zig to the C primitives.
const C = struct {
    pub fn init(_: C) u16 {
        return ra8_dotf_init();
    }
    pub fn installKey(_: C, ch: u8, key: *const power.KeyHandle) u16 {
        return ra8_dotf_install_key(ch, key);
    }
    pub fn setIv(_: C, ch: u8, iv: *const [power.iv_word_count]u32) u16 {
        return ra8_dotf_set_iv(ch, iv);
    }
    pub fn setRegion(_: C, ch: u8, region: *const power.Region) u16 {
        return ra8_dotf_set_region(ch, region);
    }
    pub fn selectRegion(_: C, ch: u8, id: u8) u16 {
        return ra8_dotf_select_region(ch, id);
    }
    pub fn setScaLevel(_: C, ch: u8, level: u8) u16 {
        return ra8_dotf_set_sca_level(ch, level);
    }
    pub fn enable(_: C, ch: u8) u16 {
        return ra8_dotf_enable(ch);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn fail(_: C, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
};

pub fn ra8_dotf_open(cfg: ?*const power.OpenCfg) u16 {
    const c = cfg orelse {
        common.logError(tag, "cfg must not be nullptr");
        return common.err_null_ptr;
    };
    return power.open(C{}, c);
}

pub fn ra8_dotf_close() u16 {
    // Symmetric companion to ra8_dotf_open. HUM Ch 45.6.1 p 3050.
    return ra8_dotf_deinit();
}

pub fn ra8_dotf_set_region_window(channel: u8, start: u32, len: u32) u16 {
    return power.setRegionWindow(C{}, channel, start, len);
}

pub fn ra8_dotf_enter_stop() u16 {
    return power.enterStop(C{});
}

pub fn ra8_dotf_exit_stop() u16 {
    return power.exitStop(C{});
}
