//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bottom-half IRQ pipe-walk (`ux_dcd_ra8_usb_irq`) and per-pipe BRDY /
//! BEMP finalisers: IN streaming, OUT draining, auto-echo, and orphan capture.

const dvst = @import("dvst.zig");
const setup = @import("setup.zig");
const state = @import("state.zig");
const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const soc = state.soc;
const ux = state.ux;

var s_dcd_auto_echo_buf: [state.k_ux_dcd_ra8_usb_auto_echo_max]u8 = @splat(0);

fn recordSnapshot(intsts0: u16) void {
    const ctrt_bit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_ctrt);
    const dvst_bit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_dvst);
    const valid_bit: u16 = soc.usb.k_ra8_intsts0_mask_valid;

    if ((intsts0 & valid_bit) != 0) {
        state.volInc(u32, &state.g_intsts0_valid_count);
        state.volInc(u32, &state.g_setup_token_observed);
    }
    if ((intsts0 & ctrt_bit) != 0) {
        state.volInc(u32, &state.g_intsts0_ctrt_count);
    }
    const interesting_mask: u16 = ctrt_bit | valid_bit | dvst_bit;
    if ((intsts0 & interesting_mask) != 0) {
        const snap_cnt = state.volRead(u32, &state.g_intsts0_snapshot_count);
        const slot: usize = @intCast(snap_cnt % state.k_ra8_usb_dcd_intsts0_hist_n);
        state.volWrite(u16, &state.g_intsts0_snapshot[slot], intsts0);
        state.volWrite(u8, &state.g_ctsq_history[slot], @truncate(intsts0 & soc.usb.k_ra8_intsts0_mask_ctsq));
        state.volWrite(
            u8,
            &state.g_dvsq_history[slot],
            @truncate((intsts0 & soc.usb.k_ra8_intsts0_mask_dvsq) >> state.k_ra8_int0_dvsq_shift),
        );
        state.volWrite(u32, &state.g_intsts0_snapshot_count, snap_cnt +% 1);
    }
}

fn irqAutoEcho(i: u8) void {
    if (state.volRead(u32, &state.g_dcd_auto_echo_enable) == 0 or
        i != state.g_dcd_auto_echo_out_pipe or
        state.g_dcd.pipes[i].dir_in != 0)
    {
        return;
    }

    var len: u16 = @intCast(state.k_ux_dcd_ra8_usb_auto_echo_max);
    const qo = ra8_hal.abi.ra8_usb_queue_out(state.g_dcd.speed, i, &s_dcd_auto_echo_buf, &len, true);
    if (qo == fw_core.err.k_ra8_ok and len > 0) {
        state.volInc(u32, &state.g_dcd_auto_echo_drain_ok);
        state.volWrite(u16, &state.g_dcd_auto_echo_last_len, len);
        const out_mps = state.g_dcd.pipes[i].max_pkt;
        if (ra8_hal.abi.ra8_usb_queue_in(state.g_dcd.speed, state.g_dcd_auto_echo_in_pipe, &s_dcd_auto_echo_buf, len) == fw_core.err.k_ra8_ok) {
            state.volInc(u32, &state.g_dcd_auto_echo_tx_ok);
            if (out_mps != 0 and (len % out_mps) == 0) {
                _ = ra8_hal.abi.ra8_usb_queue_in(state.g_dcd.speed, state.g_dcd_auto_echo_in_pipe, &s_dcd_auto_echo_buf, 0);
            }
        } else {
            state.volInc(u32, &state.g_dcd_auto_echo_tx_err);
        }
    } else {
        state.volInc(u32, &state.g_dcd_auto_echo_drain_skip);
        _ = ra8_hal.abi.ra8_usb_rearm_out_pipe(state.g_dcd.speed, i);
    }
}

fn irqStageNextIn(tr: *ux.UxSlaveTransfer, i: u8) bool {
    if (tr.ux_slave_transfer_request_requested_length > 0xFFFF or tr.ux_slave_transfer_request_actual_length > 0xFFFF) return false;
    const total: u16 = @intCast(tr.ux_slave_transfer_request_requested_length);
    const sent: u16 = @intCast(tr.ux_slave_transfer_request_actual_length);
    const mps: u16 = state.g_dcd.pipes[i].max_pkt;
    if (mps == 0 or sent >= total) return false;
    const rem: u16 = total - sent;
    const chunk: u16 = if (rem > mps) mps else rem;
    const ptr = tr.ux_slave_transfer_request_data_pointer orelse return false;
    if (ra8_hal.abi.ra8_usb_queue_in(
        state.g_dcd.speed,
        i,
        ptr + sent,
        chunk,
    ) != fw_core.err.k_ra8_ok) {
        state.volInc(u32, &state.g_diag.in_stage_fail);
        return false;
    }
    tr.ux_slave_transfer_request_actual_length = @as(usize, sent) + @as(usize, chunk);
    return true;
}

fn irqRecoverInNak(tr: *ux.UxSlaveTransfer, i: u8, reg: *volatile soc.usb.r_usb_regs_t) bool {
    if (tr.ux_slave_transfer_request_requested_length > 0xFFFF or tr.ux_slave_transfer_request_actual_length > 0xFFFF) return false;
    const pipe_bit: u16 = @as(u16, 1) << @intCast(i);
    const total: u16 = @intCast(tr.ux_slave_transfer_request_requested_length);
    const sent: u16 = @intCast(tr.ux_slave_transfer_request_actual_length);
    const ctr: u16 = reg.PIPECTR[i - 1];
    if ((ctr & soc.usb.k_ra8_pipectr_pid_mask) != soc.usb.k_ra8_pid_nak) {
        return false;
    }
    if ((ctr & soc.usb.k_ra8_pipectr_inbufm) != 0) {
        state.volInc(u32, &state.g_diag.in_rearm_nak);
        _ = ra8_hal.abi.ra8_usb_rearm_out_pipe(state.g_dcd.speed, i);
        return true;
    }
    if ((reg.BEMPSTS & pipe_bit) == 0) {
        if (sent < total) {
            state.volInc(u32, &state.g_diag.in_restage_nak);
            _ = irqStageNextIn(tr, i);
            return true;
        }
    }
    return false;
}

fn irqCompleteIn(tr: *ux.UxSlaveTransfer, i: u8) void {
    const reg = state.regBlock(state.g_dcd.speed) orelse return;
    const pipe_bit: u16 = @as(u16, 1) << @intCast(i);
    if (tr.ux_slave_transfer_request_requested_length > 0xFFFF or tr.ux_slave_transfer_request_actual_length > 0xFFFF) {
        tr.ux_slave_transfer_request_completion_code = ux.UX_TRANSFER_ERROR;
        state.g_dcd.pipes[i].xfer = null;
        _ = ux._tx_semaphore_put(&tr.ux_slave_transfer_request_semaphore);
        return;
    }
    const total: u16 = @intCast(tr.ux_slave_transfer_request_requested_length);
    const sent: u16 = @intCast(tr.ux_slave_transfer_request_actual_length);

    if (irqRecoverInNak(tr, i, reg)) return;
    if ((reg.BEMPSTS & pipe_bit) == 0) return;

    if (sent < total) {
        if (irqStageNextIn(tr, i)) {
            reg.BEMPSTS = ~pipe_bit;
        }
        return;
    }
    reg.BEMPSTS = ~pipe_bit;

    if (tr.ux_slave_transfer_request_force_zlp == ux.UX_TRUE) {
        tr.ux_slave_transfer_request_force_zlp = ux.UX_FALSE;
        _ = ra8_hal.abi.ra8_usb_queue_in(state.g_dcd.speed, i, tr.ux_slave_transfer_request_data_pointer, 0);
        return;
    }

    state.traceEvent(state.k_dcd_trace_kind_in, state.k_dcd_trace_no_code, total);
    tr.ux_slave_transfer_request_completion_code = ux.UX_SUCCESS;
    state.g_dcd.pipes[i].xfer = null;
    _ = ux._tx_semaphore_put(&tr.ux_slave_transfer_request_semaphore);
}

fn irqFinishOut(tr: *ux.UxSlaveTransfer, i: u8, now: u16) void {
    _ = ra8_hal.abi.ra8_usb_park_out_pipe(state.g_dcd.speed, i);
    var trace_op: u8 = state.k_dcd_trace_no_code;
    var trace_len: u16 = now;
    if (now == state.k_dcd_trace_cbw_len) {
        if (tr.ux_slave_transfer_request_data_pointer) |ptr| {
            const cdb = ptr + state.k_dcd_trace_cbw_op_off;
            trace_op = cdb[0];
            var hi: u8 = cdb[1];
            var lo: u8 = cdb[2];
            if (cdb[0] == state.k_dcd_trace_op_read10 or cdb[0] == state.k_dcd_trace_op_write10) {
                hi = cdb[state.k_dcd_trace_cdb_lba_hi];
                lo = cdb[state.k_dcd_trace_cdb_lba_lo];
            }
            trace_len = (@as(u16, hi) << state.k_dcd_trace_byte_shift) | @as(u16, lo);
        }
    }
    state.traceEvent(state.k_dcd_trace_kind_out, trace_op, trace_len);
    tr.ux_slave_transfer_request_completion_code = ux.UX_SUCCESS;
    state.g_dcd.pipes[i].xfer = null;
    _ = ux._tx_semaphore_put(&tr.ux_slave_transfer_request_semaphore);
}

fn irqCompleteOut(tr: *ux.UxSlaveTransfer, i: u8) void {
    if (tr.ux_slave_transfer_request_requested_length > 0xFFFF or tr.ux_slave_transfer_request_actual_length > 0xFFFF) {
        tr.ux_slave_transfer_request_completion_code = ux.UX_TRANSFER_ERROR;
        state.g_dcd.pipes[i].xfer = null;
        _ = ux._tx_semaphore_put(&tr.ux_slave_transfer_request_semaphore);
        return;
    }
    const total: u16 = @intCast(tr.ux_slave_transfer_request_requested_length);
    const mps: u16 = state.g_dcd.pipes[i].max_pkt;
    if (mps == 0) {
        tr.ux_slave_transfer_request_completion_code = ux.UX_TRANSFER_ERROR;
        state.g_dcd.pipes[i].xfer = null;
        _ = ux._tx_semaphore_put(&tr.ux_slave_transfer_request_semaphore);
        return;
    }
    const ptr = tr.ux_slave_transfer_request_data_pointer orelse return;

    var pass: u32 = 0;
    while (pass < state.k_dcd_out_drain_max) : (pass += 1) {
        const got: u16 = @intCast(tr.ux_slave_transfer_request_actual_length);
        if (got >= total) {
            irqFinishOut(tr, i, got);
            return;
        }
        var want: u16 = total - got;
        if (want > mps) {
            want = mps;
        }
        var len: u16 = want;
        const qo_err = ra8_hal.abi.ra8_usb_queue_out(
            state.g_dcd.speed,
            i,
            ptr + got,
            &len,
            false,
        );
        if (qo_err != fw_core.err.k_ra8_ok) {
            if (i == 2) {
                state.volInc(u32, &state.g_diag.irq_walk_pipe2_no_data);
            }
            break;
        }
        if (i == 2) {
            state.volInc(u32, &state.g_diag.irq_walk_pipe2_complete);
        }
        const now: u16 = got +| len;
        tr.ux_slave_transfer_request_actual_length = now;
        if (now >= total or len < mps) {
            irqFinishOut(tr, i, now);
            return;
        }
    }
    _ = ra8_hal.abi.ra8_usb_rearm_out_pipe(state.g_dcd.speed, i);
}

fn irqDrainOrphanOut(i: u8) void {
    if (state.g_dcd.pipes[i].dir_in != 0) return;
    if (state.g_dcd.pipes[i].ep_addr == 0) return;
    if (state.volRead(u32, &state.g_dcd_auto_echo_enable) != 0) {
        if (i == state.g_dcd_auto_echo_out_pipe) return;
    }
    if (state.g_orphan_len != 0) return;

    var len: u16 = state.k_ra8_usb_orphan_bytes;
    if (ra8_hal.abi.ra8_usb_queue_out(state.g_dcd.speed, i, &state.g_orphan_buf, &len, false) == fw_core.err.k_ra8_ok) {
        if (len != 0) {
            state.g_orphan_pipe = i;
            state.g_orphan_len = len;
            state.traceEvent(state.k_dcd_trace_kind_ocap, state.g_orphan_buf[0], len);
            _ = ra8_hal.abi.ra8_usb_park_out_pipe(state.g_dcd.speed, i);
        }
    }
}

fn irqWalkPipe(i: u8) void {
    state.volInc(u32, &state.g_diag.irq_walk_total);
    const tr = state.g_dcd.pipes[i].xfer orelse {
        irqAutoEcho(i);
        irqDrainOrphanOut(i);
        return;
    };
    if (i == 2) {
        state.volInc(u32, &state.g_diag.irq_walk_pipe2_seen);
    }
    if (state.g_dcd.pipes[i].dir_in != 0) {
        irqCompleteIn(tr, i);
        return;
    }
    irqCompleteOut(tr, i);
}

/// Bottom-half USB ISR dispatcher invoked via `ra8_usb_attach_handler`.
pub export fn ux_dcd_ra8_usb_irq(speed: u8, intsts0: u16) callconv(.c) void {
    if (state.g_dcd.state == state.k_ux_dcd_ra8_usb_state_uninit) {
        return;
    }

    state.volWrite(u16, &state.g_intsts0_last_dispatch, intsts0);
    state.volOr(u16, &state.g_intsts0_observed_or, intsts0);
    recordSnapshot(intsts0);

    const ctrt_bit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_ctrt);
    const dvst_bit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_dvst);
    const valid_bit: u16 = soc.usb.k_ra8_intsts0_mask_valid;

    if ((intsts0 & dvst_bit) != 0) {
        dvst.irqDvstPrelude(speed, intsts0);
    }
    if ((intsts0 & (ctrt_bit | valid_bit)) != 0) {
        state.volInc(u32, &state.g_ctrt_irq_count);
        setup.handleCtrt(speed, intsts0);
    }
    setup.handleCtrlOutData(speed);

    var i: u8 = 1;
    while (i < state.k_ux_dcd_ra8_usb_max_pipes) : (i += 1) {
        irqWalkPipe(i);
    }
}
