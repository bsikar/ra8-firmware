//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the RA8D2 per-port RMAC driver (RA8FW-1528), replacing ra8_rmac.c.
//! Management counters/status stay in rmac_mgmt_abi.zig; PHY helpers stay in
//! rmac_phy_abi.zig and rmac_phy_drv_abi.zig.

const builtin = @import("builtin");
const common = @import("abi_common.zig");
const rmac = @import("internal/rmac.zig");

const tag: [*:0]const u8 = "RMAC";
const ok = common.k_ra8_ok;
const is_arm = builtin.cpu.arch.isArm() or builtin.cpu.arch.isThumb();

const EventFn = *const fn (ctx: ?*anyopaque, port: u8, err_mask: u32, m0: u32, m1: u32, m2: u32) callconv(.c) void;

const Slot = struct {
    cb: ?EventFn = null,
    ctx: ?*anyopaque = null,
    cached_filter: u32 = 0,
    in_use: bool = false,
};

extern fn ra8_mstp_enable(id: u16) u16;

var slots: [rmac.port_count]Slot = .{ .{}, .{} };

inline fn reg32(port: u8, off: usize) *volatile u32 {
    return @ptrFromInt(rmac.port_bases[port] + off);
}

fn badArg(msg: [*:0]const u8) u16 {
    common.ra8_log_emit_error(tag, msg);
    return common.k_ra8_err_invalid_arg;
}

fn nullPtr(msg: [*:0]const u8) u16 {
    common.ra8_log_emit_error(tag, msg);
    return common.k_ra8_err_null_ptr;
}

fn mdioDrain(port: u8) u16 {
    const mpsm = reg32(port, rmac.off_mpsm);
    var i: u32 = 0;
    while (i < rmac.mdio_poll_budget) : (i += 1) {
        if (common.waitEval(mpsm, i, (mpsm.* & rmac.mpsm_psme) == 0)) return ok;
    }
    return common.k_ra8_err_hw_timeout;
}

fn mdioWait(port: u8, mask: u32) u16 {
    const mpsm = reg32(port, rmac.off_mpsm);
    var i: u32 = 0;
    while (i < rmac.mdio_poll_budget) : (i += 1) {
        if (common.waitEval(mpsm, i, (mpsm.* & rmac.mpsm_psme) == 0)) {
            reg32(port, rmac.off_mmid1).* = mask;
            return ok;
        }
    }
    return common.k_ra8_err_hw_timeout;
}

fn mpsmIssue(port: u8, pda: u8, pra: u8, op: u8, prd: u16, mff: bool) void {
    reg32(port, rmac.off_mmid1).* = rmac.mask_all;
    reg32(port, rmac.off_mpsm).* = rmac.mpsmWord(pda, pra, op, prd, mff);
    if (comptime is_arm) asm volatile ("dsb 0xF" ::: .{ .memory = true });
}

export fn ra8_rmac_init(port: u8, cfg_opt: ?*const rmac.Config) u16 {
    const cfg = cfg_opt orelse return nullPtr("rmac_init: cfg must not be nullptr");
    if (!rmac.portOk(port)) return badArg("rmac_init: port out of range");
    if (!rmac.pisOk(cfg.phy_interface)) return badArg("rmac_init: phy_interface out of range");
    if (cfg.link_speed >= rmac.lsc_count) return badArg("rmac_init: link_speed out of range");

    const mst_err = ra8_mstp_enable(rmac.mstp_eswm);
    if (mst_err != ok) {
        common.ra8_log_emit_error(tag, "rmac_init: mstp enable");
        common.ra8_log_emit_error_val(tag, "Error", mst_err);
        return mst_err;
    }

    reg32(port, rmac.off_mioc).* = 0;
    reg32(port, rmac.off_mtffc).* = 0;
    reg32(port, rmac.off_mrmac0).* = 0;
    reg32(port, rmac.off_mrmac1).* = 0;
    reg32(port, rmac.off_mrgc).* = 0;
    reg32(port, rmac.off_mrafc).* = cfg.rx_filter;
    reg32(port, rmac.off_mlbc).* = 0;
    reg32(port, rmac.off_meeec).* = 0;

    const mdc_hz = if (cfg.mdc_hz != 0) cfg.mdc_hz else rmac.mdc_default_hz;
    const psmcs = rmac.calcPsmcs(cfg.eswclk_hz, mdc_hz);
    reg32(port, rmac.off_mpic).* = rmac.makeMpic(cfg.phy_interface, cfg.link_speed, cfg.duplex, psmcs) | rmac.mpic_mdio_timing;

    reg32(port, rmac.off_meid).* = rmac.mask_all;
    reg32(port, rmac.off_mmid0).* = rmac.mask_all;
    reg32(port, rmac.off_mmid1).* = rmac.mask_all;
    reg32(port, rmac.off_mmid2).* = rmac.mask_all;
    reg32(port, rmac.off_meie).* = cfg.err_irq_enable;
    reg32(port, rmac.off_mmie0).* = cfg.mon0_irq_enable;
    reg32(port, rmac.off_mmie1).* = cfg.mon1_irq_enable;
    reg32(port, rmac.off_mmie2).* = cfg.mon2_irq_enable;

    slots[port] = .{ .cb = null, .ctx = null, .cached_filter = cfg.rx_filter, .in_use = true };
    common.ra8_log_emit_info(tag, "rmac_init");
    return ok;
}

export fn ra8_rmac_deinit(port: u8) u16 {
    if (!rmac.portOk(port)) return badArg("rmac_deinit: port out of range");
    reg32(port, rmac.off_mrafc).* = 0;
    reg32(port, rmac.off_mrgc).* = 0;
    reg32(port, rmac.off_mtffc).* = 0;
    reg32(port, rmac.off_mlbc).* = 0;
    reg32(port, rmac.off_meeec).* = 0;
    reg32(port, rmac.off_meie).* = 0;
    reg32(port, rmac.off_mmie0).* = 0;
    reg32(port, rmac.off_mmie1).* = 0;
    reg32(port, rmac.off_mmie2).* = 0;
    slots[port].cb = null;
    slots[port].ctx = null;
    slots[port].in_use = false;
    return ok;
}

export fn ra8_rmac_enter_stop(port: u8) u16 {
    if (!rmac.portOk(port)) return badArg("rmac_enter_stop: port out of range");
    reg32(port, rmac.off_mrafc).* = 0;
    return ok;
}

export fn ra8_rmac_exit_stop(port: u8) u16 {
    if (!rmac.portOk(port)) return badArg("rmac_exit_stop: port out of range");
    reg32(port, rmac.off_mrafc).* = slots[port].cached_filter;
    return ok;
}

export fn ra8_rmac_set_mac_address(port: u8, mac_opt: ?*const [6]u8) u16 {
    const mac = mac_opt orelse return nullPtr("set_mac_address: mac must not be nullptr");
    if (!rmac.portOk(port)) return badArg("set_mac_address: port out of range");
    const words = rmac.packMacWords(mac);
    reg32(port, rmac.off_mrmac0).* = words.mrmac0;
    reg32(port, rmac.off_mrmac1).* = words.mrmac1;
    return ok;
}

export fn ra8_rmac_set_rx_filter(port: u8, filter: u32) u16 {
    if (!rmac.portOk(port)) return badArg("set_rx_filter: port out of range");
    reg32(port, rmac.off_mrafc).* = filter;
    slots[port].cached_filter = filter;
    return ok;
}

export fn ra8_rmac_set_ptp_filter(port: u8, index: u8, byte_offset: u8, value: u8, tef0: bool, tef1: bool) u16 {
    if (!rmac.portOk(port)) return badArg("set_ptp_filter: port out of range");
    if (index >= rmac.ptp_filter_count) return badArg("set_ptp_filter: index out of range");
    const te: u32 = (if (tef0) @as(u32, 1 << 16) else 0) | (if (tef1) @as(u32, 1 << 17) else 0);
    reg32(port, rmac.off_mpfc0 + @as(usize, index) * 4).* = @as(u32, byte_offset) | (@as(u32, value) << 8) | te;
    return ok;
}

export fn ra8_rmac_set_frame_size(port: u8, is_pframe: bool, min_size: u16, max_size: u16) u16 {
    if (!rmac.portOk(port)) return badArg("set_frame_size: port out of range");
    if (min_size > max_size) return badArg("set_frame_size: min > max");
    const v = @as(u32, max_size) | (@as(u32, min_size) << 16);
    reg32(port, if (is_pframe) rmac.off_mrfscp else rmac.off_mrfsce).* = v;
    return ok;
}

export fn ra8_rmac_set_vlan_framing(port: u8, disable_pad: bool, use_mcrc: bool) u16 {
    if (!rmac.portOk(port)) return badArg("set_vlan_framing: port out of range");
    reg32(port, rmac.off_mtffc).* = (if (disable_pad) rmac.mtffc_dpad else 0) | (if (use_mcrc) rmac.mtffc_fcm else 0);
    return ok;
}

export fn ra8_rmac_set_pause_frame(port: u8, mode: u8, pause_time: u16, retry_time: u8, retry_level: u8) u16 {
    if (!rmac.portOk(port)) return badArg("set_pause_frame: port out of range");
    const pfrlv = (@as(u32, retry_level) & 0x1F) << 27;
    reg32(port, rmac.off_mtpfc).* = @as(u32, pause_time) | (@as(u32, retry_time) << 16) | pfrlv;
    reg32(port, rmac.off_mtpfc2).* = if (mode == rmac.pause_mode_pfc) (@as(u32, 1) << 26) else 0;
    return ok;
}

export fn ra8_rmac_set_pfc_group(port: u8, group: u8, pcp_mask: u8) u16 {
    if (!rmac.portOk(port)) return badArg("set_pfc_group: port out of range");
    if (group >= rmac.pfc_group_count) return badArg("set_pfc_group: group out of range");
    reg32(port, rmac.off_mtpfc30 + @as(usize, group) * 4).* = @as(u32, pcp_mask);
    return ok;
}

export fn ra8_rmac_set_lpi(port: u8, enable: bool) u16 {
    if (!rmac.portOk(port)) return badArg("set_lpi: port out of range");
    reg32(port, rmac.off_meeec).* = if (enable) rmac.meeec_lpitr else 0;
    return ok;
}

export fn ra8_rmac_set_magic_packet(port: u8, enable: bool) u16 {
    if (!rmac.portOk(port)) return badArg("set_magic_packet: port out of range");
    const mrgc = reg32(port, rmac.off_mrgc);
    mrgc.* = if (enable) (mrgc.* | rmac.mrgc_mpde) else (mrgc.* & ~rmac.mrgc_mpde);
    return ok;
}

export fn ra8_rmac_set_loopback(port: u8, enable: bool) u16 {
    if (!rmac.portOk(port)) return badArg("set_loopback: port out of range");
    reg32(port, rmac.off_mlbc).* = if (enable) rmac.mlbc_lbme else 0;
    return ok;
}

export fn ra8_rmac_set_link(port: u8, iface: u8, speed: u8, duplex: u8) u16 {
    if (!rmac.portOk(port)) return badArg("set_link: port out of range");
    if (!rmac.pisOk(iface)) return badArg("set_link: iface out of range");
    if (speed >= rmac.lsc_count) return badArg("set_link: speed out of range");
    const cur_mpic = reg32(port, rmac.off_mpic).*;
    const existing_psmcs = (cur_mpic >> 16) & 0x7F;
    const existing_timing = cur_mpic & rmac.mpic_mdio_timing_mask;
    const timing = if (existing_timing != 0) existing_timing else rmac.mpic_mdio_timing;
    reg32(port, rmac.off_mpic).* = rmac.makeMpic(iface, speed, duplex, existing_psmcs) | timing;
    return ok;
}

export fn ra8_rmac_mdio_c22_read(port: u8, phy_addr: u8, reg_addr: u8, out_opt: ?*u16) u16 {
    const out = out_opt orelse return nullPtr("mdio_c22_read: out_value must not be nullptr");
    if (!rmac.portOk(port)) return badArg("mdio_c22_read: port out of range");
    const drain_err = mdioDrain(port);
    if (drain_err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c22_read: pre-drain timeout");
        return drain_err;
    }
    mpsmIssue(port, phy_addr, reg_addr, rmac.mdio_op_c22_read, 0, false);
    const wait_err = mdioWait(port, rmac.mmis1_pracs);
    if (wait_err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c22_read: timeout");
        return wait_err;
    }
    out.* = rmac.extractPrd(reg32(port, rmac.off_mpsm).*);
    return ok;
}

export fn ra8_rmac_mdio_c22_write(port: u8, phy_addr: u8, reg_addr: u8, value: u16) u16 {
    if (!rmac.portOk(port)) return badArg("mdio_c22_write: port out of range");
    const drain_err = mdioDrain(port);
    if (drain_err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c22_write: pre-drain timeout");
        return drain_err;
    }
    mpsmIssue(port, phy_addr, reg_addr, rmac.mdio_op_c22_write, value, false);
    return mdioWait(port, rmac.mmis1_pwacs);
}

export fn ra8_rmac_mdio_c45_read(port: u8, phy_addr: u8, dev_addr: u8, reg_addr: u16, out_opt: ?*u16) u16 {
    const out = out_opt orelse return nullPtr("mdio_c45_read: out_value must not be nullptr");
    if (!rmac.portOk(port)) return badArg("mdio_c45_read: port out of range");
    var err = mdioDrain(port);
    if (err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c45_read: addr pre-drain timeout");
        return err;
    }
    mpsmIssue(port, phy_addr, dev_addr, rmac.mdio_op_c45_address, reg_addr, true);
    err = mdioWait(port, rmac.mmis1_paacs);
    if (err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c45_read: address timeout");
        return err;
    }
    err = mdioDrain(port);
    if (err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c45_read: read pre-drain timeout");
        return err;
    }
    mpsmIssue(port, phy_addr, dev_addr, rmac.mdio_op_c45_read, 0, true);
    err = mdioWait(port, rmac.mmis1_pracs);
    if (err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c45_read: read timeout");
        return err;
    }
    out.* = rmac.extractPrd(reg32(port, rmac.off_mpsm).*);
    return ok;
}

export fn ra8_rmac_mdio_c45_write(port: u8, phy_addr: u8, dev_addr: u8, reg_addr: u16, value: u16) u16 {
    if (!rmac.portOk(port)) return badArg("mdio_c45_write: port out of range");
    var err = mdioDrain(port);
    if (err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c45_write: addr pre-drain timeout");
        return err;
    }
    mpsmIssue(port, phy_addr, dev_addr, rmac.mdio_op_c45_address, reg_addr, true);
    err = mdioWait(port, rmac.mmis1_paacs);
    if (err != ok) {
        common.ra8_log_emit_error(tag, "mdio_c45_write: address timeout");
        return err;
    }
    err = mdioDrain(port);
    if (err != ok) {
        common.ra8_log_emit_error(tag, "write pre-drain timeout");
        return err;
    }
    mpsmIssue(port, phy_addr, dev_addr, rmac.mdio_op_c45_write, value, true);
    return mdioWait(port, rmac.mmis1_pwacs);
}

export fn ra8_rmac_attach_handler(port: u8, cb: ?EventFn, ctx: ?*anyopaque) u16 {
    if (!rmac.portOk(port)) return badArg("attach_handler: port out of range");
    slots[port].cb = cb;
    slots[port].ctx = ctx;
    return ok;
}

export fn ra8_rmac_dispatch(port: u8) void {
    if (!rmac.portOk(port)) return;
    const err_val = reg32(port, rmac.off_meis).*;
    const m0 = reg32(port, rmac.off_mmis0).*;
    const m1 = reg32(port, rmac.off_mmis1).*;
    const m2 = reg32(port, rmac.off_mmis2).*;
    const cb = slots[port].cb;
    const ctx = slots[port].ctx;
    reg32(port, rmac.off_meid).* = err_val;
    reg32(port, rmac.off_mmid0).* = m0;
    reg32(port, rmac.off_mmid1).* = m1;
    reg32(port, rmac.off_mmid2).* = m2;
    reg32(port, rmac.off_meis).* = 0;
    reg32(port, rmac.off_mmis0).* = 0;
    reg32(port, rmac.off_mmis1).* = 0;
    reg32(port, rmac.off_mmis2).* = 0;
    if (cb) |f| f(ctx, port, err_val, m0, m1, m2);
}
