//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the RA8D2 SDHI driver (RA8FW-1529).

pub fn WithNs(comptime periph_ns_alias: bool) type {
    return struct {
        const Self = @This();
        const std = @import("std");
        const common = @import("../hal_common.zig");
        const alias = @import("../internal/periph_alias.zig");
        const dmac = @import("dmac.zig");
        const periph_dma = @import("../internal/periph_dma.zig");
        const sdhi = @import("../internal/sdhi.zig");

        const DmaHw = struct {
            pub fn writePeriph32(_: DmaHw, addr: usize, val: u32) void {
                common.AbsMmio.write32(.{}, addr, val);
            }
            pub fn configureAndStartDmac(_: DmaHw, plan: periph_dma.TransferPlan) u16 {
                const cfg = periph_dma.toDmacConfig(plan);
                return dmac.ra8_dmac_any_start_triggered(plan.dmac_channel, &cfg, plan.elc_event);
            }
        };

        const tag: [:0]const u8 = "SDHI";
        const ok = common.ok;
        const hosted = common.hosted;
        /// W0C flag bits in SD_INFO1 (HUM Ch 47.2.10 p 3129-3130, R01UH1065EJ):
        /// RSPEND (0), ACEND (2), SDCDRM (3), SDCDIN (4), SDD3RM (8), SDD3IN (9).
        /// Reserved bits must be written 0; un-cleared W0C flags must be written 1.
        const info1_acend_mask: u32 = 0x0000_0004;
        const info1_w0c_mask: u32 = 0x0000_031D;

        const EventFn = *const fn (ctx: ?*anyopaque, instance: u8, status_mask: u32) void;

        var event_fn: ?EventFn = null;
        var event_ctx: ?*anyopaque = null;

        fn logErr(err: u16, msg: [:0]const u8) u16 {
            common.logError(tag, msg);
            common.logErrorVal(tag, "Error", err);
            return err;
        }

        fn regPtr(instance: u8) ?*volatile sdhi.Regs {
            if (instance >= sdhi.instance_count) return null;
            const base = alias.of(sdhi.base_secure, periph_ns_alias);
            return @ptrFromInt(base + @as(usize, instance) * sdhi.stride);
        }

        fn pollBit(reg: *const volatile u32, mask: u32, budget: u32) bool {
            var i: u32 = 0;
            while (i < budget) : (i += 1) {
                const cond = (reg.* & mask) != 0;
                if (common.mmioPoll(reg, i, cond)) return true;
            }
            return false;
        }

        fn sendDataCmd(reg: *volatile sdhi.Regs, cmd: u32, arg: u32) u16 {
            reg.SD_ARG = arg;
            reg.SD_CMD = cmd;
            if (!pollBit(&reg.SD_INFO1, sdhi.info1_rspend_mask, sdhi.cmd_spin)) {
                return common.err_hw_timeout;
            }
            reg.SD_INFO1 = info1_w0c_mask & ~sdhi.info1_rspend_mask;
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
            reg.SD_INFO1 = info1_w0c_mask & ~(sdhi.info1_rspend_mask | info1_acend_mask);
            reg.SD_INFO2 = 0;
            return ok;
        }

        pub fn ra8_sdhi_init(instance: u8) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "instance out of range");
            const mstp_id = sdhi.mstpId(instance) orelse return common.err_invalid_arg;
            const mst_err = common.ra8_mstp_enable(mstp_id);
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
            // Mask all SDHI interrupts (1 = masked in SD_INFO1_MASK / SD_INFO2_MASK, RA8FW-2460).
            reg.SD_INFO1_MASK = sdhi.info1_mask_all;
            reg.SD_INFO2_MASK = sdhi.info2_mask_all;
            reg.SD_INFO2 = 0;

            common.logInfoVal(tag, "sdhi_init inst", @as(u32, instance));
            return ok;
        }

        pub fn ra8_sdhi_deinit(instance: u8) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "instance out of range");
            const mstp_id = sdhi.mstpId(instance) orelse return common.err_invalid_arg;

            reg.SOFT_RST = sdhi.soft_rst_assert;
            reg.SD_INFO1 = 0;
            reg.SD_INFO2 = 0;
            reg.SD_INFO1_MASK = sdhi.info1_mask_all;
            reg.SD_INFO2_MASK = sdhi.info2_mask_all;
            reg.SD_CLK_CTRL = 0;
            return common.ra8_mstp_disable(mstp_id);
        }

        pub fn ra8_sdhi_send_command(instance: u8, cmd: u32, arg: u32, out_rsp_opt: ?[*]u32) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "instance out of range");
            reg.SD_ARG = arg;
            reg.SD_CMD = cmd;

            if (!pollBit(&reg.SD_INFO1, sdhi.info1_rspend_mask, sdhi.cmd_spin)) {
                return common.err_hw_timeout;
            }
            if (out_rsp_opt) |out_rsp| {
                out_rsp[0] = reg.SD_RSP10;
                out_rsp[1] = reg.SD_RSP32;
                out_rsp[2] = reg.SD_RSP54;
                out_rsp[3] = reg.SD_RSP76;
            }
            reg.SD_INFO1 = info1_w0c_mask & ~sdhi.info1_rspend_mask;
            return ok;
        }

        pub fn ra8_sdhi_set_clock(instance: u8, divider: u32) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "instance out of range");
            // HUM Ch 47.2.14: SD_CLK_CTRL.CLKSEL/CLKEN cannot be written while SD_INFO2.SD_CLK_CTRLEN == 0.
            if (!pollBit(&reg.SD_INFO2, sdhi.info2_clk_ctrlen_mask, sdhi.cmd_spin)) {
                return common.err_hw_timeout;
            }
            reg.SD_CLK_CTRL = sdhi.clockControlWord(reg.SD_CLK_CTRL, divider);
            return ok;
        }

        pub fn ra8_sdhi_set_bus_width(instance: u8, width: u8) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "set_bus_width: instance out of range");
            const word = sdhi.busWidthOption(reg.SD_OPTION, width) orelse return common.err_invalid_arg;
            reg.SD_OPTION = word;
            return ok;
        }

        pub fn ra8_sdhi_set_bus_width_4bit(instance: u8, rca: u16) u16 {
            if (regPtr(instance) == null) return common.nullPtr(tag, "set_bus_width_4bit: instance out of range");

            var rsp: [4]u32 = @splat(0);
            const cmd55_arg = @as(u32, rca) << sdhi.rca_arg_shift;
            const e55 = Self.ra8_sdhi_send_command(instance, sdhi.cmd_app_cmd, cmd55_arg, &rsp);
            if (e55 != ok) return logErr(e55, "acmd6: CMD55 timeout");
            const cmd55_rsp = rsp[0];

            const e6 = Self.ra8_sdhi_send_command(instance, sdhi.cmd_set_bus_width, sdhi.acmd6_arg_4bit, &rsp);
            if (e6 != ok) return logErr(e6, "acmd6: ACMD6 timeout");
            const acmd6_rsp = rsp[0];

            if (!sdhi.acmd6Accepted(cmd55_rsp, acmd6_rsp)) {
                return common.err_not_supported;
            }
            return Self.ra8_sdhi_set_bus_width(instance, sdhi.bus_width_4bit);
        }

        pub fn ra8_sdhi_set_bus_width_8bit(instance: u8) u16 {
            if (regPtr(instance) == null) return common.nullPtr(tag, "set_bus_width_8bit: instance out of range");

            var rsp: [4]u32 = @splat(0);
            const e6 = Self.ra8_sdhi_send_command(instance, sdhi.cmd_emmc_switch, sdhi.cmd6_arg_8bit, &rsp);
            if (e6 != ok) return logErr(e6, "switch8: CMD6 timeout");

            if ((rsp[0] & sdhi.r1_error_mask) != 0) {
                return common.err_not_supported;
            }
            return Self.ra8_sdhi_set_bus_width(instance, sdhi.bus_width_8bit);
        }

        pub fn ra8_sdhi_get_status(instance: u8, out_mask_opt: ?*u32) u16 {
            const out_mask = out_mask_opt orelse return common.nullPtr(tag, "out_mask must not be nullptr");
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "instance out of range");
            out_mask.* = reg.SD_INFO1;
            return ok;
        }

        pub fn ra8_sdhi_clear_status(instance: u8, mask: u32) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "instance out of range");
            reg.SD_INFO1 = info1_w0c_mask & ~mask;
            return ok;
        }

        pub fn ra8_sdhi_attach_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) u16 {
            const irq = common.irqSave();
            defer common.irqRestore(irq);
            event_ctx = ctx;
            event_fn = fn_ptr;
            return ok;
        }

        pub fn ra8_sdhi_dispatch(instance: u8) void {
            const reg = regPtr(instance) orelse return;
            const mask = reg.SD_INFO1;
            const cb = event_fn;
            const ctx = event_ctx;
            reg.SD_INFO1 = info1_w0c_mask & ~mask;
            if (cb) |f| f(ctx, instance, mask);
        }

        pub fn ra8_sdhi_enter_stop(instance: u8) u16 {
            const mstp_id = sdhi.mstpId(instance) orelse return common.err_invalid_arg;
            return common.ra8_mstp_disable(mstp_id);
        }

        pub fn ra8_sdhi_exit_stop(instance: u8) u16 {
            const mstp_id = sdhi.mstpId(instance) orelse return common.err_invalid_arg;
            return common.ra8_mstp_enable(mstp_id);
        }

        pub fn ra8_sdhi_read_block(instance: u8, lba: u32, buf_opt: ?[*]u8, block_count: u32) u16 {
            const buf = buf_opt orelse return common.nullPtr(tag, "read_block: buf must not be nullptr");
            const total_words = sdhi.transferWords(block_count) orelse return common.err_invalid_arg;
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "read_block: instance out of range");

            setupXfer(reg, block_count);
            const cmd = if (block_count > 1) sdhi.cmd_read_multi_block else sdhi.cmd_read_single_block;
            const cmd_err = sendDataCmd(reg, cmd, lba);
            if (cmd_err != ok) return logErr(cmd_err, "read_block: RSPEND timeout");
            var w: u32 = 0;
            while (w < total_words) : (w += 1) {
                if (!pollBit(&reg.SD_INFO2, sdhi.info2_bre_mask, sdhi.fifo_spin)) {
                    return logErr(common.err_hw_timeout, "read_block: BRE timeout");
                }
                const off = @as(usize, w) * sdhi.fifo_word_bytes;
                sdhi.unpackFifoWord(reg.SD_BUF0, @ptrCast(buf + off));
            }
            return finishXfer(reg, block_count);
        }

        pub fn ra8_sdhi_write_block(instance: u8, lba: u32, buf_opt: ?[*]const u8, block_count: u32) u16 {
            const buf = buf_opt orelse return common.nullPtr(tag, "write_block: buf must not be nullptr");
            const total_words = sdhi.transferWords(block_count) orelse return common.err_invalid_arg;
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "write_block: instance out of range");

            setupXfer(reg, block_count);
            const cmd = if (block_count > 1) sdhi.cmd_write_multi_block else sdhi.cmd_write_single_block;
            const cmd_err = sendDataCmd(reg, cmd, lba);
            if (cmd_err != ok) return logErr(cmd_err, "write_block: RSPEND timeout");
            var w: u32 = 0;
            while (w < total_words) : (w += 1) {
                if (!pollBit(&reg.SD_INFO2, sdhi.info2_bwe_mask, sdhi.fifo_spin)) {
                    return logErr(common.err_hw_timeout, "write_block: BWE timeout");
                }
                const off = @as(usize, w) * sdhi.fifo_word_bytes;
                reg.SD_BUF0 = sdhi.packFifoWord(@ptrCast(buf + off));
            }
            return finishXfer(reg, block_count);
        }

        pub fn ra8_sdhi_attach_dma(instance: u8, enable: u8) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "attach_dma: instance out of range");
            if (enable != 0) {
                reg.SD_INFO2_MASK |= sdhi.info2_brem_bwem;
                reg.SD_DMAEN = sdhi.dmaen_set;
            } else {
                reg.SD_DMAEN = 0;
                reg.SD_INFO2_MASK &= ~sdhi.info2_brem_bwem;
            }
            return ok;
        }

        fn dmaEndpoint(instance: u8, is_write: bool) ?periph_dma.Peripheral {
            return switch (instance) {
                0 => if (is_write) .sdhi0_tx else .sdhi0_rx,
                1 => if (is_write) .sdhi1_tx else .sdhi1_rx,
                else => null,
            };
        }

        pub fn planBlockDma(instance: u8, is_write: bool, dmac_channel: u8, buf_addr: usize, block_count: u32) ?periph_dma.TransferPlan {
            const ep = dmaEndpoint(instance, is_write) orelse return null;
            const total_words = sdhi.transferWords(block_count) orelse return null;
            if (total_words > std.math.maxInt(u16)) return null;
            const plan = periph_dma.buildPlan(ep, dmac_channel, buf_addr, @intCast(total_words)) catch return null;
            return periph_dma.applyNsAlias(plan, periph_ns_alias);
        }

        fn blockXferDma(instance: u8, is_write: bool, dmac_channel: u8, lba: u32, buf_addr: usize, block_count: u32) u16 {
            const reg = regPtr(instance) orelse return common.nullPtr(tag, "block_dma: instance out of range");
            const plan = Self.planBlockDma(instance, is_write, dmac_channel, buf_addr, block_count) orelse return common.err_invalid_arg;

            reg.SD_INFO2_MASK |= sdhi.info2_brem_bwem;
            setupXfer(reg, block_count);
            const dma_err = periph_dma.startTransfer(DmaHw{}, plan);
            if (dma_err != ok) {
                reg.SD_DMAEN = 0;
                return logErr(dma_err, "block_dma: dmac start");
            }
            const cmd = if (is_write)
                (if (block_count > 1) sdhi.cmd_write_multi_block else sdhi.cmd_write_single_block)
            else
                (if (block_count > 1) sdhi.cmd_read_multi_block else sdhi.cmd_read_single_block);
            const cmd_err = sendDataCmd(reg, cmd, lba);
            if (cmd_err != ok) {
                _ = dmac.ra8_dmac_any_stop(dmac_channel);
                reg.SD_DMAEN = 0;
                return logErr(cmd_err, "block_dma: RSPEND timeout");
            }
            const wait_err = dmac.ra8_dmac_any_wait_idle(dmac_channel, sdhi.fifo_spin);
            if (wait_err != ok) {
                _ = dmac.ra8_dmac_any_stop(dmac_channel);
                reg.SD_DMAEN = 0;
                return logErr(wait_err, "block_dma: dmac wait timeout");
            }
            reg.SD_DMAEN = 0;
            return finishXfer(reg, block_count);
        }

        pub fn ra8_sdhi_read_block_dma(instance: u8, dmac_channel: u8, lba: u32, buf_opt: ?[*]u8, block_count: u32) u16 {
            const buf = buf_opt orelse return common.nullPtr(tag, "read_block_dma: buf must not be nullptr");
            return blockXferDma(instance, false, dmac_channel, lba, @intFromPtr(buf), block_count);
        }

        pub fn ra8_sdhi_write_block_dma(instance: u8, dmac_channel: u8, lba: u32, buf_opt: ?[*]const u8, block_count: u32) u16 {
            const buf = buf_opt orelse return common.nullPtr(tag, "write_block_dma: buf must not be nullptr");
            return blockXferDma(instance, true, dmac_channel, lba, @intFromPtr(buf), block_count);
        }
    };
}

pub const default = WithNs(@import("ra8_hal_options").periph_ns_alias);
pub const ra8_sdhi_init = default.ra8_sdhi_init;
pub const ra8_sdhi_deinit = default.ra8_sdhi_deinit;
pub const ra8_sdhi_send_command = default.ra8_sdhi_send_command;
pub const ra8_sdhi_set_clock = default.ra8_sdhi_set_clock;
pub const ra8_sdhi_set_bus_width = default.ra8_sdhi_set_bus_width;
pub const ra8_sdhi_set_bus_width_4bit = default.ra8_sdhi_set_bus_width_4bit;
pub const ra8_sdhi_set_bus_width_8bit = default.ra8_sdhi_set_bus_width_8bit;
pub const ra8_sdhi_get_status = default.ra8_sdhi_get_status;
pub const ra8_sdhi_clear_status = default.ra8_sdhi_clear_status;
pub const ra8_sdhi_attach_handler = default.ra8_sdhi_attach_handler;
pub const ra8_sdhi_dispatch = default.ra8_sdhi_dispatch;
pub const ra8_sdhi_enter_stop = default.ra8_sdhi_enter_stop;
pub const ra8_sdhi_exit_stop = default.ra8_sdhi_exit_stop;
pub const ra8_sdhi_read_block = default.ra8_sdhi_read_block;
pub const ra8_sdhi_write_block = default.ra8_sdhi_write_block;
pub const ra8_sdhi_attach_dma = default.ra8_sdhi_attach_dma;
pub const planBlockDma = default.planBlockDma;
pub const ra8_sdhi_read_block_dma = default.ra8_sdhi_read_block_dma;
pub const ra8_sdhi_write_block_dma = default.ra8_sdhi_write_block_dma;

test "sdhi DMA planner wires SDHI0/1 RX/TX across DMAC0/1 and honors NS alias" {
    const std = @import("std");
    const Secure = WithNs(false);
    const NonSecure = WithNs(true);

    const rx0 = Secure.planBlockDma(0, false, 2, 0x2200_1000, 1).?;
    try std.testing.expectEqual(@as(usize, 0x4025_2030), rx0.src_addr);
    try std.testing.expectEqual(@as(usize, 0x2200_1000), rx0.dst_addr);
    try std.testing.expectEqual(@as(usize, 0x4025_20D8), rx0.dma_en_addr);
    try std.testing.expectEqual(@as(u16, 128), rx0.count);

    const tx1 = NonSecure.planBlockDma(1, true, 10, 0x2200_2000, 2).?;
    try std.testing.expectEqual(@as(usize, 0x2200_2000), tx1.src_addr);
    try std.testing.expectEqual(@as(usize, 0x5025_2430), tx1.dst_addr);
    try std.testing.expectEqual(@as(usize, 0x5025_24D8), tx1.dma_en_addr);
    try std.testing.expectEqual(@as(u16, 256), tx1.count);

    try std.testing.expectEqual(@as(?@TypeOf(rx0), null), Secure.planBlockDma(2, false, 0, 0x2200_1000, 1));
    try std.testing.expectEqual(@as(?@TypeOf(rx0), null), Secure.planBlockDma(0, false, 16, 0x2200_1000, 1));
    try std.testing.expectEqual(@as(?@TypeOf(rx0), null), Secure.planBlockDma(0, false, 0, 0x2200_1002, 1));
}
