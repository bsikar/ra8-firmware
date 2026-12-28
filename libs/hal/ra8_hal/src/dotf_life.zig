//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_dotf_init / ra8_dotf_deinit (RA8FW-838). The sequencing is
//! in internal/dotf_life.zig; the state table and handler are defined in
//! dotf_state.zig and dotf_handler.zig.

const common = @import("hal_common.zig");
const handler = @import("internal/dotf_handler.zig");
const life = @import("internal/dotf_life.zig");
const power = @import("internal/dotf_power.zig");
const state = @import("internal/dotf_state.zig");
const status = @import("internal/dotf_status.zig");

const tag = "DOTF";
const off_convareast: usize = 0x0;
const off_convaread: usize = 0x4;

extern var ra8_dotf_state: [power.channel_count]state.ChanState;
extern var ra8_dotf_fn: ?handler.EventFn;
extern var ra8_dotf_ctx: ?*anyopaque;

fn word(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

const Hw = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn channelReset(_: Hw, ch: u8) void {
        const base = status.base + @as(usize, ch) * status.stride;
        word(base + off_convareast).* = 0;
        word(base + off_convaread).* = 0;
        word(status.reg00(ch)).* = state.reg00_disable;
    }
    pub fn disable(_: Hw, ch: u8) void {
        word(status.reg00(ch)).* = state.reg00_disable;
    }
    pub fn stateReset(_: Hw, ch: u8) void {
        state.reset(&ra8_dotf_state[ch]);
    }
    pub fn clearHandler(_: Hw) void {
        ra8_dotf_fn = null;
        ra8_dotf_ctx = null;
    }
    pub fn fail(_: Hw, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
    pub const info = common.Log(tag).info;
};

export fn ra8_dotf_init() u16 {
    return life.init(Hw{});
}

export fn ra8_dotf_deinit() u16 {
    life.deinit(Hw{});
    return common.ok;
}
