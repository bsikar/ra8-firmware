//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_gwca_init, deinit and enter_stop (RA8FW-851). Logic
//! lives in internal/eth_gwca_life.zig. s_gwca_fn/ctx are defined in
//! eth_gwca_events.zig and cleared here through extern declarations.

const common = @import("hal_common.zig");
const events = @import("internal/eth_gwca_events.zig");
const life = @import("internal/eth_gwca_life.zig");

const tag = "ETHGWC";
/// `k_ra8_gwca0_base_addr` and `k_ra8_mfwd_base_addr`.
const gwca0_base: usize = 0x403CE000;
const mfwd_base: usize = 0x403C0000;
/// FWPC10 (GWCA agent), FWPC11 (ETHA0), FWPC12 (ETHA1).
const off_fwpc = [3]usize{ 0x104, 0x114, 0x124 };
/// `Ra8Mstp` k_ra8_mstp_eswm: (k_ra8_mstp_reg_c << 8) | 30.
const mstp_eswm: u16 = (2 << 8) | 30;

inline fn ra8_gwca_fn_ptr() *?events.EventFn {
    return @ptrCast(@alignCast(@import("eth_gwca_events.zig").ra8_gwca_fn_slot.ptr()));
}
inline fn ra8_gwca_ctx_ptr() *?*anyopaque {
    return @ptrCast(@alignCast(@import("eth_gwca_events.zig").ra8_gwca_ctx_slot.ptr()));
}

const Ops = struct {
    pub fn mstpEnable(_: Ops) u16 {
        return common.ra8_mstp_enable(mstp_eswm);
    }
    pub fn mstpDisable(_: Ops) u16 {
        return common.ra8_mstp_disable(mstp_eswm);
    }
    pub fn fail(_: Ops, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
    pub const info = common.Log(tag).info;
    pub fn clearHandler(_: Ops) void {
        ra8_gwca_fn_ptr().* = null;
        ra8_gwca_ctx_ptr().* = null;
    }
};

fn view() life.View {
    return .{
        .gwca = @ptrFromInt(gwca0_base),
        .fwpc = .{
            @ptrFromInt(mfwd_base + off_fwpc[0]),
            @ptrFromInt(mfwd_base + off_fwpc[1]),
            @ptrFromInt(mfwd_base + off_fwpc[2]),
        },
    };
}

pub fn ra8_eth_gwca_init() u16 {
    return life.init(Ops{}, view());
}

pub fn ra8_eth_gwca_deinit() u16 {
    return life.deinit(Ops{}, view());
}

pub fn ra8_eth_gwca_enter_stop() u16 {
    return life.enterStop(Ops{}, view());
}
