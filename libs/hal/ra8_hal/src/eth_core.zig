//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the RA8D2 ESWM / NIC facade (RA8FW-1528).
//! Note: ra8_eth_rgmii_select stays in eth.zig; ra8_eth_link_status stays
//! in eth_link.zig; ra8_eth_exit_stop stays in exit_stop.zig.

const common = @import("hal_common.zig");
const hw_mode = @import("hw_eth_gwca_mode.zig");
const eth = @import("internal/eth.zig");

const tag: [:0]const u8 = "ETH";
const ok = common.ok;
const hosted = common.hosted;

const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

inline fn ra8_etha_set_mode(_p0: u8, _p1: u8) u16 {
    const target = @import("etha_life.zig").ra8_etha_set_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_rmac_set_mac_address(_p0: u8, _p1: *const [6]u8) u16 {
    const target = @import("rmac.zig").ra8_rmac_set_mac_address;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_rmac_deinit(_p0: u8) u16 {
    const target = @import("rmac.zig").ra8_rmac_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_eth_mfwd_set_forwarding_masks(_p0: *const [3]u8) u16 {
    const target = @import("eth_mfwd.zig").ra8_eth_mfwd_set_forwarding_masks;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_eth_mfwd_route_queue(_p0: u8, _p1: u8) u16 {
    const target = @import("eth_mfwd.zig").ra8_eth_mfwd_route_queue;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_eth_gwca_default_open(_p0: *eth.GwcaDefaultState) u16 {
    const target = @import("eth_gwca_open.zig").ra8_eth_gwca_default_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_eth_gwca_default_send(_p0: *eth.GwcaDefaultState, _p1: [*]const u8, _p2: u32) u16 {
    const target = @import("eth_gwca_send.zig").ra8_eth_gwca_default_send;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_eth_gwca_default_recv(_p0: *eth.GwcaDefaultState, _p1: [*]u8, _p2: u32, _p3: *u32) u16 {
    const target = @import("eth_gwca_recv.zig").ra8_eth_gwca_default_recv;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_eth_gwca_deinit() u16 {
    const target = @import("eth_gwca_life.zig").ra8_eth_gwca_deinit;
    return common.coerceRet(u16, target());
}
inline fn ra8_eth_link_status(_p0: *eth.Link) u16 {
    const target = @import("eth_link.zig").ra8_eth_link_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
extern fn ra8_delay_ms(ms: u32) void;

pub const eth_fn_slot = common.SharedVar(?EventFn, "__ra8_hal_eth_core_eth_fn", null);
pub const eth_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_eth_core_eth_ctx", null);

pub const linkfix_storage_slot = common.SharedVar(eth.LinkfixStorage, "__ra8_hal_eth_core_linkfix_storage", .{});
pub const rx_chain_storage_slot = common.SharedVar(eth.RxChainStorage, "__ra8_hal_eth_core_rx_chain_storage", .{});
pub const tx_chain_storage_slot = common.SharedVar(eth.TxChainStorage, "__ra8_hal_eth_core_tx_chain_storage", .{});

pub const rx_pool_storage_slot = common.SharedVarAligned(if (!hosted) [eth.num_rx_desc * eth.buf_size]u8 else [0]u8, eth.dcache_line_bytes, "__ra8_hal_eth_core_rx_pool_storage", if (!hosted) @splat(0) else .{});
pub const tx_pool_storage_slot = common.SharedVarAligned(if (!hosted) [eth.num_tx_desc * eth.buf_size]u8 else [0]u8, eth.dcache_line_bytes, "__ra8_hal_eth_core_tx_pool_storage", if (!hosted) @splat(0) else .{});

pub const gwca_state_slot = common.SharedVar(eth.GwcaDefaultState, "__ra8_hal_eth_core_gwca_state", .{});

pub const ra8_eth_state_slot = common.SharedVar(eth.State, "__ra8_hal_eth_core_ra8_eth_state", .{});
pub const ra8_eth_mac_speed_resynced_slot = common.SharedVar(bool, "__ra8_hal_eth_core_ra8_eth_mac_speed_resynced", false);
pub const ra8_eth_open_step_slot = common.SharedVar(u32, "__ra8_hal_eth_core_ra8_eth_open_step", 0);

inline fn eswmReg() *volatile eth.EswmRegs {
    return @ptrFromInt(eth.eswm_base);
}

inline fn rxPoolPtr() [*]u8 {
    return if (comptime hosted) @ptrFromInt(eth.host_rx_pool_addr) else @ptrCast(&rx_pool_storage_slot.ptr().*);
}

inline fn txPoolPtr() [*]u8 {
    return if (comptime hosted) @ptrFromInt(eth.host_tx_pool_addr) else @ptrCast(&tx_pool_storage_slot.ptr().*);
}

fn logErr(err: u16, msg: [:0]const u8) u16 {
    common.logError(tag, msg);
    common.logErrorVal(tag, "Error", err);
    return err;
}

fn bringUpRmac(cfg: *const eth.Cfg) u16 {
    const rmac_port = eth.channelToPort(cfg.channel);
    const etha_port: u8 = if (cfg.channel == 0) 0 else 1;

    var mac_copy: [eth.mac_len]u8 = cfg.mac_address;
    var err = ra8_etha_set_mode(etha_port, eth.etha_opc_disable);
    if (err != ok) return err;
    err = ra8_etha_set_mode(etha_port, eth.etha_opc_config);
    if (err != ok) return err;

    const mac_err = ra8_rmac_set_mac_address(rmac_port, &mac_copy);
    const dis_err = ra8_etha_set_mode(etha_port, eth.etha_opc_disable);
    const op_err = ra8_etha_set_mode(etha_port, eth.etha_opc_operation);
    if (op_err == ok) ra8_delay_ms(eth.etha_op_settle_ms);
    if (mac_err != ok) return mac_err;
    if (dis_err != ok) return dis_err;
    return op_err;
}

fn populateGwcaState(cfg: *const eth.Cfg) void {
    gwca_state_slot.ptr().* = .{
        .linkfix_table = &linkfix_storage_slot.ptr().*.items,
        .linkfix_count = eth.linkfix_count,
        .rx_chain = &rx_chain_storage_slot.ptr().*.items,
        .rx_depth = eth.rx_ring_depth,
        .rx_pool = rxPoolPtr(),
        .rx_slot_bytes = eth.buf_size,
        .rx_queue_index = eth.def_rx_q_idx,
        .rx_head = 0,
        .tx_chain = &tx_chain_storage_slot.ptr().*.items,
        .tx_depth = eth.tx_ring_depth,
        .tx_pool = txPoolPtr(),
        .tx_slot_bytes = eth.buf_size,
        .tx_queue_index = eth.def_tx_q_idx,
        .tx_tail = 0,
        .mac_port = cfg.channel,
    };
}

fn openPrep(cfg: *const eth.Cfg) u16 {
    if (cfg.channel > 1) {
        common.logError(tag, "open: channel out of range");
        return common.err_invalid_arg;
    }
    if (eth.resolveSizes(cfg) == null) return common.err_invalid_arg;
    const mst_err = common.ra8_mstp_enable(eth.mstp_eswm);
    if (mst_err != ok) return mst_err;
    return bringUpRmac(cfg);
}

fn openGwcaPath() u16 {
    const masks = [3]u8{ eth.fwpbfc_mask, eth.fwpbfc_mask, eth.fwpbfc_mask };
    const fwd_err = ra8_eth_mfwd_set_forwarding_masks(&masks);
    if (fwd_err != ok) {
        @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_fail_3;
        return fwd_err;
    }
    const err = ra8_eth_gwca_default_open(&gwca_state_slot.ptr().*);
    if (err != ok) {
        @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_fail_3;
        return err;
    }
    @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_ok_3;
    const mfwd_err = ra8_eth_mfwd_route_queue(gwca_state_slot.ptr().*.mac_port, @truncate(gwca_state_slot.ptr().*.rx_queue_index));
    if (mfwd_err != ok) {
        @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_fail_4;
        return mfwd_err;
    }
    @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_ok_4;
    return ok;
}

pub fn ra8_eth_init() u16 {
    const mst_err = common.ra8_mstp_enable(eth.mstp_eswm);
    if (mst_err != ok) return logErr(mst_err, "eth_init: mstp enable");
    const reg = eswmReg();
    reg.ESWM_CTRL = 0;
    reg.ESWM_STS = 0;
    reg.ESWM_IE = 0;
    reg.ESWM_ICLR = 0;
    common.logInfo(tag, "eth_init (ESWM)");
    return ok;
}

pub fn ra8_eth_deinit() u16 {
    const reg = eswmReg();
    reg.ESWM_CTRL = 0;
    reg.ESWM_IE = 0;
    eth_fn_slot.ptr().* = null;
    eth_ctx_slot.ptr().* = null;
    return common.ra8_mstp_disable(eth.mstp_eswm);
}

pub fn ra8_eth_get_status(out_opt: ?*u32) u16 {
    const out = out_opt orelse return common.nullPtr(tag, "out_mask must not be nullptr");
    out.* = eswmReg().ESWM_STS;
    return ok;
}

pub fn ra8_eth_clear_status(mask: u32) u16 {
    const reg = eswmReg();
    reg.ESWM_ICLR = mask;
    reg.ESWM_STS = reg.ESWM_STS & ~mask;
    return ok;
}

pub fn ra8_eth_attach_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) void {
    eth_fn_slot.ptr().* = fn_ptr;
    eth_ctx_slot.ptr().* = ctx;
}

pub fn ra8_eth_dispatch() void {
    const reg = eswmReg();
    const mask = reg.ESWM_STS;
    const cb = eth_fn_slot.ptr().*;
    const ctx = eth_ctx_slot.ptr().*;
    reg.ESWM_ICLR = mask;
    reg.ESWM_STS = 0;
    if (cb) |f| f(ctx, mask);
}

pub fn ra8_eth_enter_stop() u16 {
    eswmReg().ESWM_CTRL = 0;
    return common.ra8_mstp_disable(eth.mstp_eswm);
}

pub fn ra8_eth_open(cfg_opt: ?*const eth.Cfg) u16 {
    const cfg = cfg_opt orelse return common.nullPtr(tag, "open: cfg must not be nullptr");
    @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = 0;
    const prep_rc = openPrep(cfg);
    if (prep_rc != ok) {
        @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_fail_1;
        return prep_rc;
    }
    @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_ok_1;
    populateGwcaState(cfg);
    @as(*volatile u32, &ra8_eth_open_step_slot.ptr().*).* = eth.step_ok_2;
    const bring_up_rc = openGwcaPath();
    if (bring_up_rc != ok) return bring_up_rc;

    ra8_eth_mac_speed_resynced_slot.ptr().* = false;
    ra8_eth_state_slot.ptr().*.opened = 1;
    ra8_eth_state_slot.ptr().*.cfg = cfg.*;
    ra8_eth_state_slot.ptr().*.stats = .{};
    var link: eth.Link = .{};
    _ = ra8_eth_link_status(&link);
    common.logInfo(tag, "eth_open: gwca rings ready");
    return ok;
}

pub fn ra8_eth_close() u16 {
    if (ra8_eth_state_slot.ptr().*.opened == 0) return common.err_not_initialized;
    const mode_err = hw_mode.setOperationMode(eth.gwmc_opc_disable);
    const rmac_err = ra8_rmac_deinit(eth.channelToPort(ra8_eth_state_slot.ptr().*.cfg.channel));
    const gwca_err = ra8_eth_gwca_deinit();
    ra8_eth_state_slot.ptr().*.opened = 0;
    ra8_eth_mac_speed_resynced_slot.ptr().* = false;
    const mstp_err = common.ra8_mstp_disable(eth.mstp_eswm);
    if (mode_err != ok) return mode_err;
    if (rmac_err != ok) return rmac_err;
    if (gwca_err != ok) return gwca_err;
    return mstp_err;
}

pub fn ra8_eth_write(buf_opt: ?[*]const u8, len: u32) u16 {
    const buf = buf_opt orelse return common.nullPtr(tag, "write: buf must not be nullptr");
    if (ra8_eth_state_slot.ptr().*.opened == 0) return common.err_not_initialized;
    if (len < eth.min_frame or len > eth.max_frame) {
        common.logError(tag, "write: frame length out of range");
        return common.err_invalid_arg;
    }
    const err = ra8_eth_gwca_default_send(&gwca_state_slot.ptr().*, buf, len);
    if (err == ok) {
        eth.statInc(&ra8_eth_state_slot.ptr().*.stats.tx_ok);
        return ok;
    }
    eth.statInc(&ra8_eth_state_slot.ptr().*.stats.tx_err);
    return err;
}

pub fn ra8_eth_read(buf_opt: ?[*]u8, max_len: u32, got_len_opt: ?*u32) u16 {
    const buf = buf_opt orelse return common.nullPtr(tag, "read: buf must not be nullptr");
    const got_len = got_len_opt orelse return common.nullPtr(tag, "read: got_len must not be nullptr");
    if (ra8_eth_state_slot.ptr().*.opened == 0) return common.err_not_initialized;
    if (max_len == 0) return common.err_invalid_arg;
    const err = ra8_eth_gwca_default_recv(&gwca_state_slot.ptr().*, buf, max_len, got_len);
    if (err == ok) {
        eth.statInc(&ra8_eth_state_slot.ptr().*.stats.rx_ok);
        return ok;
    }
    eth.statInc(&ra8_eth_state_slot.ptr().*.stats.rx_err);
    if (err == common.err_no_data) {
        got_len.* = 0;
        return common.err_no_data;
    }
    return err;
}

pub fn ra8_eth_get_stats(out_opt: ?*eth.Stats) u16 {
    const out = out_opt orelse return common.nullPtr(tag, "get_stats: out must not be nullptr");
    if (ra8_eth_state_slot.ptr().*.opened == 0) return common.err_not_initialized;
    out.* = ra8_eth_state_slot.ptr().*.stats;
    return ok;
}

pub fn testInjectRx(payload_opt: ?[*]const u8, len: u32) u16 {
    const payload = payload_opt orelse return common.nullPtr(tag, "test_inject_rx: payload nullptr");
    if (ra8_eth_state_slot.ptr().*.opened == 0) return common.err_not_initialized;
    const slot = eth.testRxSlot(gwca_state_slot.ptr().*.rx_head, gwca_state_slot.ptr().*.rx_depth);
    const copy_len = @min(len, eth.buf_size);
    const pool_slot = rxPoolPtr() + @as(usize, slot) * @as(usize, eth.buf_size);
    for (0..copy_len) |i| pool_slot[i] = payload[i];
    eth.stampBasicDescFsingle(&rx_chain_storage_slot.ptr().*.items[slot], copy_len);
    return ok;
}
