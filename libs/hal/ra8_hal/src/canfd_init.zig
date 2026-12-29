//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_canfd_init / ra8_canfd_deinit (RA8FW-864). Logic lives in
//! internal/canfd_init.zig; mode handshakes and open_channel live in
//! canfd_mode.zig.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const ini = @import("internal/canfd_init.zig");
const tdc = @import("internal/canfd_tdc.zig");

const tag = "CANFD";
const sys_base: usize = 0x4001_E000;
const off_prcr: usize = 0x3FA;
const off_ckdivcr: usize = 0x06E;
const off_ckcr: usize = 0x076;
/// Channel reset mode (CHMDC = reset).
const chmdc_reset: u32 = 1;

const canfd_mode = @import("canfd_mode.zig");
const canfd_internal_open_channel = canfd_mode.openChannel;
const canfd_internal_set_channel_mode = canfd_mode.setChannelMode;

/// Static C flag `s_canfd_clock_inited`: the clock block runs once per boot.
var clock_inited: bool = false;

fn sys8(off: usize) *volatile u8 {
    return @ptrFromInt(sys_base + off);
}

fn chan(channel: u8) *volatile anyopaque {
    return @ptrFromInt(tdc.channel_bases[channel]);
}

const Hw = struct {
    pub fn prcr(_: Hw, value: u16) void {
        @as(*volatile u16, @ptrFromInt(sys_base + off_prcr)).* = value;
    }
    pub fn writeDivcr(_: Hw, v: u8) void {
        sys8(off_ckdivcr).* = v;
    }
    pub fn writeCkcr(_: Hw, v: u8) void {
        sys8(off_ckcr).* = v;
    }
    pub fn waitSrdy(_: Hw, set: bool) bool {
        const reg = sys8(off_ckcr);
        var i: u32 = 0;
        while (i < ini.ckcr_spin) : (i += 1) {
            const cond = ((reg.* & ini.srdy) != 0) == set;
            if (common.waitEval(reg, i, cond)) return true;
        }
        return false;
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    /// Bounded poll waiting for CFDGSTS.GRAMINIT (bit 3) to clear
    /// (HUM Ch 41 p 2730, R01UH1065EJ).
    pub fn waitGramInit(_: Hw, channel: u8) bool {
        const gsts: *volatile u32 = @ptrFromInt(tdc.channel_bases[channel] + ini.off_gsts);
        var i: u32 = 0;
        while (i < ini.graminit_spin) : (i += 1) {
            const cond = (gsts.* & ini.graminit) == 0;
            if (common.waitEval(gsts, i, cond)) return true;
        }
        return false;
    }
    pub fn openChannel(_: Hw, channel: u8) u16 {
        return canfd_internal_open_channel(chan(channel));
    }
    pub fn channelReset(_: Hw, channel: u8) u16 {
        return canfd_internal_set_channel_mode(chan(channel), chmdc_reset);
    }
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub fn fail(_: Hw, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_canfd_init(channel: u8) u16 {
    return ini.init(Hw{}, channel, &clock_inited);
}

pub fn ra8_canfd_deinit(channel: u8) u16 {
    return ini.deinit(Hw{}, channel);
}
