//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_gwca_default_open (RA8FW-859). Logic lives in
//! internal/eth_gwca_open.zig; it calls the GWCA exports below and writes
//! the J-Link step globals defined in eth_gwca_bringup.zig.

const common = @import("hal_common.zig");
const hw_cache = @import("hw_cache.zig");
const hw_mode = @import("hw_eth_gwca_mode.zig");
const o = @import("internal/eth_gwca_open.zig");
const q = @import("internal/eth_gwca_queue.zig");
const recv = @import("internal/eth_gwca_recv.zig");

const tag = "ETHGWC";

inline fn ra8_eth_gwca_init() u16 {
    const target = @import("eth_gwca_life.zig").ra8_eth_gwca_init;
    return common.coerceRet(u16, target());
}
const gwca_q = @import("eth_gwca_queue.zig");
const ra8_eth_gwca_init_ring = gwca_q.ra8_eth_gwca_init_ring;
const ra8_eth_gwca_attach_buffers = gwca_q.ra8_eth_gwca_attach_buffers;
inline fn ra8_eth_gwca_bring_up(_p0: ?[*]volatile q.Desc, _p1: u32) u16 {
    const target = @import("eth_gwca_bringup.zig").ra8_eth_gwca_bring_up;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
const ra8_cache_dcache_clean_by_addr = @import("direct/cache.zig").ra8_cache_dcache_clean_by_addr;
const ra8_eth_gwca_configure_queue = gwca_q.ra8_eth_gwca_configure_queue;
const ra8_eth_gwca_reload_queue = gwca_q.ra8_eth_gwca_reload_queue;
inline fn g_ra8_eth_gwca_open_step_ptr() *u32 {
    return @ptrCast(@alignCast(@import("eth_gwca_bringup.zig").g_ra8_eth_gwca_open_step_slot.ptr()));
}
inline fn g_ra8_eth_gwca_pre_step_ptr() *u32 {
    return @ptrCast(@alignCast(@import("eth_gwca_bringup.zig").g_ra8_eth_gwca_pre_step_slot.ptr()));
}

const Hw = struct {
    pub fn init(_: Hw) u16 {
        return ra8_eth_gwca_init();
    }
    pub fn initRing(_: Hw, chain: ?[*]volatile q.Desc, depth: u32, slot: u32) u16 {
        return ra8_eth_gwca_init_ring(chain, depth, slot);
    }
    pub fn attachBuffers(_: Hw, chain: ?[*]volatile q.Desc, depth: u32, slot: u32, pool: ?[*]u8) u16 {
        return ra8_eth_gwca_attach_buffers(chain, depth, slot, pool);
    }
    pub fn bringUp(_: Hw, table: ?[*]volatile q.Desc, count: u32) u16 {
        return ra8_eth_gwca_bring_up(table, count);
    }
    pub fn setMode(_: Hw, opc: u32) u16 {
        return hw_mode.setOperationMode(opc);
    }
    pub fn configureQueue(_: Hw, table: ?[*]volatile q.Desc, qi: u32, cfg: *const q.QueueCfg) u16 {
        return ra8_eth_gwca_configure_queue(table, qi, cfg);
    }
    pub fn reloadQueue(_: Hw, qi: u32) u16 {
        return ra8_eth_gwca_reload_queue(qi);
    }
    pub fn dcacheClean(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub fn dcacheCleanInvalidate(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return hw_cache.dcacheCleanInvalidateByAddr(addr, size);
    }
    pub const dsb = common.Ops("").dsb;
    pub fn setPreStep(_: Hw, v: u32) void {
        const p: *volatile u32 = &g_ra8_eth_gwca_pre_step_ptr().*;
        p.* = v;
    }
    pub fn setOpenStep(_: Hw, v: u32) void {
        const p: *volatile u32 = &g_ra8_eth_gwca_open_step_ptr().*;
        p.* = v;
    }
    pub const nullPtr = common.Log(tag).nullPtr;
    pub fn fail(_: Hw, msg: [:0]const u8, code: u16) u16 {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
        return code;
    }
};

pub fn ra8_eth_gwca_default_open(state: ?*recv.DefaultState) u16 {
    return o.open(Hw{}, state);
}
