//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the RA8D2 SDHI driver (RA8FW-1529), replacing ra8_sdhi.c.

const options = @import("ra8_hal_options");
const common = @import("abi_common.zig");
const alias = @import("internal/periph_alias.zig");
const sdhi = @import("internal/sdhi.zig");

const tag: [*:0]const u8 = "SDHI";
const ok = common.k_ra8_ok;
const hosted = common.hosted;

const EventFn = *const fn (ctx: ?*anyopaque, instance: u8, status_mask: u32) callconv(.c) void;

const seam = struct {
    extern fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;
};

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

var event_fn: ?EventFn = null;
var event_ctx: ?*anyopaque = null;

fn nullPtr(msg: [*:0]const u8) u16 {
    common.ra8_log_emit_error(tag, msg);
    return common.k_ra8_err_null_ptr;
}

fn logErr(err: u16, msg: [*:0]const u8) u16 {
    common.ra8_log_emit_error(tag, msg);
    common.ra8_log_emit_error_val(tag, "Error", err);
    return err;
}

fn regPtr(instance: u8) ?*volatile sdhi.Regs {
    if (instance >= sdhi.instance_count) return null;
    const base = alias.of(sdhi.base_secure, options.periph_ns_alias);
    return @ptrFromInt(base + @as(usize, instance) * sdhi.stride);
}

fn pollBit(reg: *const volatile u32, mask: u32, budget: u32) bool {
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        const cond = (reg.* & mask) != 0;
        if (if (hosted) seam.ra8_fake_mmio_poll(reg, i, cond) else cond) return true;
    }
    return false;
}

fn sendDataCmd(reg: *volatile sdhi.Regs, cmd: u32, arg: u32) u16 {
    reg.SD_ARG = arg;
    reg.SD_CMD = cmd;
    if (!pollBit(&reg.SD_INFO1, sdhi.info1_rspend_mask, sdhi.cmd_spin)) {
        return common.k_ra8_err_hw_timeout;
    }
    reg.SD_INFO1 = reg.SD_INFO1 & ~sdhi.info1_rspend_mask;
    return ok;
}

fn setupXfer(reg: *volatile sdhi.Regs, block_count: u32) void {
    if (block_count > 1) {
        reg.SD_STOP = sdhi.stop_seccnt_en;
        reg.SD_SECCNT = block_count;
    } else {
        reg.SD_STOP = 0;
    }
    reg.SD_SIZE = sdhi.block_bytes;
}

fn finishXfer(reg: *volatile sdhi.Regs, block_count: u32) u16 {
    if (block_count > 1) {
        const stop_err = sendDataCmd(reg, sdhi.cmd_stop_transmission, 0);
        if (stop_err != ok) return logErr(stop_err, "block_xfer: CMD12 timeout");
    }
    reg.SD_INFO1 = 0;
    reg.SD_INFO2 = 0;
    return ok;
}

export fn ra8_sdhi_init(instance: u8) u16 {
    const reg = regPtr(instance) orelse return nullPtr("instance out of range");
    const mstp_id = sdhi.mstpId(instance) orelse return common.k_ra8_err_invalid_arg;
    const mst_err = ra8_mstp_enable(mstp_id);
    if (mst_err != ok) return logErr(mst_err, "sdhi_init: mstp enable");

    reg.SD_INFO1 = 0;
    reg.SOFT_RST = sdhi.soft_rst_assert;
    reg.SOFT_RST = sdhi.soft_rst_release;
    reg.SD_CLK_CTRL = sdhi.clk_ctrl_default;
    reg.SDIO_MODE = 0;
    reg.SD_DMAEN = 0;
    reg.SDIF_MODE = 0;
    reg.EXT_SWAP = 0;
    reg.SD_OPTION = sdhi.option_bus_1bit;
    reg.SD_INFO1_MASK = 0;
    reg.SD_INFO2_MASK = 0;
    reg.SD_INFO2 = 0;

    common.ra8_log_emit_info_val(tag, "sdhi_init inst", @as(u32, instance));
    return ok;
}

export fn ra8_sdhi_deinit(instance: u8) u16 {
    const reg = regPtr(instance) orelse return nullPtr("instance out of range");
    const mstp_id = sdhi.mstpId(instance) orelse return common.k_ra8_err_invalid_arg;

    reg.SOFT_RST = sdhi.soft_rst_assert;
    reg.SD_INFO1 = 0;
    reg.SD_INFO2 = 0;
    reg.SD_INFO1_MASK = 0;
    reg.SD_INFO2_MASK = 0;
    reg.SD_CLK_CTRL = 0;
    return ra8_mstp_disable(mstp_id);
}

export fn ra8_sdhi_send_command(instance: u8, cmd: u32, arg: u32, out_rsp_opt: ?[*]u32) u16 {
    const reg = regPtr(instance) orelse return nullPtr("instance out of range");
    reg.SD_ARG = arg;
    reg.SD_CMD = cmd;

    if (!pollBit(&reg.SD_INFO1, sdhi.info1_rspend_mask, sdhi.cmd_spin)) {
        return common.k_ra8_err_hw_timeout;
    }
    if (out_rsp_opt) |out_rsp| {
        out_rsp[0] = reg.SD_RSP10;
        out_rsp[1] = reg.SD_RSP32;
        out_rsp[2] = reg.SD_RSP54;
        out_rsp[3] = reg.SD_RSP76;
    }
    reg.SD_INFO1 = reg.SD_INFO1 & ~sdhi.info1_rspend_mask;
    return ok;
}

export fn ra8_sdhi_set_clock(instance: u8, divider: u32) u16 {
    const reg = regPtr(instance) orelse return nullPtr("instance out of range");
    reg.SD_CLK_CTRL = sdhi.clockControlWord(reg.SD_CLK_CTRL, divider);
    return ok;
}

export fn ra8_sdhi_set_bus_width(instance: u8, width: u8) u16 {
    const reg = regPtr(instance) orelse return nullPtr("set_bus_width: instance out of range");
    const word = sdhi.busWidthOption(reg.SD_OPTION, width) orelse return common.k_ra8_err_invalid_arg;
    reg.SD_OPTION = word;
    return ok;
}

export fn ra8_sdhi_set_bus_width_4bit(instance: u8, rca: u16) u16 {
    if (regPtr(instance) == null) return nullPtr("set_bus_width_4bit: instance out of range");

    var rsp: [4]u32 = @splat(0);
    const cmd55_arg = @as(u32, rca) << sdhi.rca_arg_shift;
    const e55 = ra8_sdhi_send_command(instance, sdhi.cmd_app_cmd, cmd55_arg, &rsp);
    if (e55 != ok) return logErr(e55, "acmd6: CMD55 timeout");
    const cmd55_rsp = rsp[0];

    const e6 = ra8_sdhi_send_command(instance, sdhi.cmd_set_bus_width, sdhi.acmd6_arg_4bit, &rsp);
    if (e6 != ok) return logErr(e6, "acmd6: ACMD6 timeout");
    const acmd6_rsp = rsp[0];

    if (!sdhi.acmd6Accepted(cmd55_rsp, acmd6_rsp)) {
        return common.k_ra8_err_not_supported;
    }
    return ra8_sdhi_set_bus_width(instance, sdhi.bus_width_4bit);
}

export fn ra8_sdhi_set_bus_width_8bit(instance: u8) u16 {
    if (regPtr(instance) == null) return nullPtr("set_bus_width_8bit: instance out of range");

    var rsp: [4]u32 = @splat(0);
    const e6 = ra8_sdhi_send_command(instance, sdhi.cmd_emmc_switch, sdhi.cmd6_arg_8bit, &rsp);
    if (e6 != ok) return logErr(e6, "switch8: CMD6 timeout");

    if ((rsp[0] & sdhi.r1_error_mask) != 0) {
        return common.k_ra8_err_not_supported;
    }
    return ra8_sdhi_set_bus_width(instance, sdhi.bus_width_8bit);
}

export fn ra8_sdhi_get_status(instance: u8, out_mask_opt: ?*u32) u16 {
    const out_mask = out_mask_opt orelse return nullPtr("out_mask must not be nullptr");
    const reg = regPtr(instance) orelse return nullPtr("instance out of range");
    out_mask.* = reg.SD_INFO1;
    return ok;
}

export fn ra8_sdhi_clear_status(instance: u8, mask: u32) u16 {
    const reg = regPtr(instance) orelse return nullPtr("instance out of range");
    reg.SD_INFO1 = reg.SD_INFO1 & ~mask;
    return ok;
}

export fn ra8_sdhi_attach_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) u16 {
    event_fn = fn_ptr;
    event_ctx = ctx;
    return ok;
}

export fn ra8_sdhi_dispatch(instance: u8) void {
    const reg = regPtr(instance) orelse return;
    const mask = reg.SD_INFO1;
    const cb = event_fn;
    const ctx = event_ctx;
    reg.SD_INFO1 = 0;
    if (cb) |f| f(ctx, instance, mask);
}

export fn ra8_sdhi_enter_stop(instance: u8) u16 {
    const mstp_id = sdhi.mstpId(instance) orelse return common.k_ra8_err_invalid_arg;
    return ra8_mstp_disable(mstp_id);
}

export fn ra8_sdhi_exit_stop(instance: u8) u16 {
    const mstp_id = sdhi.mstpId(instance) orelse return common.k_ra8_err_invalid_arg;
    return ra8_mstp_enable(mstp_id);
}

export fn ra8_sdhi_read_block(instance: u8, lba: u32, buf_opt: ?[*]u8, block_count: u32) u16 {
    const buf = buf_opt orelse return nullPtr("read_block: buf must not be nullptr");
    if (block_count == 0) return common.k_ra8_err_invalid_arg;
    const reg = regPtr(instance) orelse return nullPtr("read_block: instance out of range");

    setupXfer(reg, block_count);
    const cmd = if (block_count > 1) sdhi.cmd_read_multi_block else sdhi.cmd_read_single_block;
    const cmd_err = sendDataCmd(reg, cmd, lba);
    if (cmd_err != ok) return logErr(cmd_err, "read_block: RSPEND timeout");

    const total_words = block_count * sdhi.words_per_block;
    var w: u32 = 0;
    while (w < total_words) : (w += 1) {
        if (!pollBit(&reg.SD_INFO2, sdhi.info2_bre_mask, sdhi.fifo_spin)) {
            return logErr(common.k_ra8_err_hw_timeout, "read_block: BRE timeout");
        }
        const off = @as(usize, w) * sdhi.fifo_word_bytes;
        sdhi.unpackFifoWord(reg.SD_BUF0, @ptrCast(buf + off));
    }
    return finishXfer(reg, block_count);
}

export fn ra8_sdhi_write_block(instance: u8, lba: u32, buf_opt: ?[*]const u8, block_count: u32) u16 {
    const buf = buf_opt orelse return nullPtr("write_block: buf must not be nullptr");
    if (block_count == 0) return common.k_ra8_err_invalid_arg;
    const reg = regPtr(instance) orelse return nullPtr("write_block: instance out of range");

    setupXfer(reg, block_count);
    const cmd = if (block_count > 1) sdhi.cmd_write_multi_block else sdhi.cmd_write_single_block;
    const cmd_err = sendDataCmd(reg, cmd, lba);
    if (cmd_err != ok) return logErr(cmd_err, "write_block: RSPEND timeout");

    const total_words = block_count * sdhi.words_per_block;
    var w: u32 = 0;
    while (w < total_words) : (w += 1) {
        if (!pollBit(&reg.SD_INFO2, sdhi.info2_bwe_mask, sdhi.fifo_spin)) {
            return logErr(common.k_ra8_err_hw_timeout, "write_block: BWE timeout");
        }
        const off = @as(usize, w) * sdhi.fifo_word_bytes;
        reg.SD_BUF0 = sdhi.packFifoWord(@ptrCast(buf + off));
    }
    return finishXfer(reg, block_count);
}

export fn ra8_sdhi_attach_dma(instance: u8, enable: u8) u16 {
    const reg = regPtr(instance) orelse return nullPtr("attach_dma: instance out of range");
    if (enable != 0) {
        reg.SD_INFO2_MASK |= sdhi.info2_brem_bwem;
        reg.SD_DMAEN = sdhi.dmaen_set;
    } else {
        reg.SD_DMAEN = 0;
        reg.SD_INFO2_MASK &= ~sdhi.info2_brem_bwem;
    }
    return ok;
}
