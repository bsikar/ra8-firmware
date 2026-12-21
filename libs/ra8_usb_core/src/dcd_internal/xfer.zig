//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Task-context USBX transfer submission (EP0 control, bulk/intr IN/OUT,
//! orphan OUT consumption, and CFIFO interrupt-mask critical section).

const state = @import("state.zig");
const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const ux = state.ux;

fn ep0Transfer(tr: *ux.UxSlaveTransfer) u32 {
    if (tr.ux_slave_transfer_request_in_transfer_length != 0 and
        tr.ux_slave_transfer_request_data_pointer != null)
    {
        if (tr.ux_slave_transfer_request_in_transfer_length > 0xFFFF) return ux.UX_TRANSFER_ERROR;
        const len: u16 = @intCast(tr.ux_slave_transfer_request_in_transfer_length);
        if (ra8_hal.abi.ra8_usb_dcp_in_data(
            state.g_dcd.speed,
            tr.ux_slave_transfer_request_data_pointer,
            len,
        ) != fw_core.err.k_ra8_ok) {
            return ux.UX_TRANSFER_ERROR;
        }
        tr.ux_slave_transfer_request_actual_length = len;
        return ux.UX_SUCCESS;
    }
    if (ra8_hal.abi.ra8_usb_control_response(state.g_dcd.speed, true) != fw_core.err.k_ra8_ok) {
        return ux.UX_TRANSFER_ERROR;
    }
    return ux.UX_SUCCESS;
}

fn waitCompletion(tr: *ux.UxSlaveTransfer, pipe: u8) u32 {
    var timeout: usize = tr.ux_slave_transfer_request_timeout;
    if (timeout == 0) {
        timeout = ux.TX_WAIT_FOREVER;
    }
    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_block);
    }
    const sem_status = ux._tx_semaphore_get(&tr.ux_slave_transfer_request_semaphore, timeout);
    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_woken);
    }
    if (sem_status != ux.TX_SUCCESS) {
        state.g_dcd.pipes[pipe].xfer = null;
        tr.ux_slave_transfer_request_completion_code = ux.UX_TRANSFER_ERROR;
        return ux.UX_TRANSFER_ERROR;
    }
    return @intCast(tr.ux_slave_transfer_request_completion_code);
}

fn submitConsumeOrphan(tr: *ux.UxSlaveTransfer, pipe: u8) u32 {
    if (tr.ux_slave_transfer_request_requested_length > 0xFFFF) {
        state.g_dcd.pipes[pipe].xfer = null;
        return ux.UX_TRANSFER_ERROR;
    }
    const req: u16 = @intCast(tr.ux_slave_transfer_request_requested_length);
    const mps: u16 = state.g_dcd.pipes[pipe].max_pkt;
    const held: u16 = state.g_orphan_len;
    const n: u16 = if (held < req) held else req;
    state.traceEvent(state.k_dcd_trace_kind_ouse, state.g_orphan_buf[0], held);
    if (n > 0) {
        const dst = tr.ux_slave_transfer_request_data_pointer orelse {
            state.g_dcd.pipes[pipe].xfer = null;
            return ux.UX_TRANSFER_ERROR;
        };
        @memcpy(dst[0..n], state.g_orphan_buf[0..n]);
    }
    state.g_orphan_len = 0;
    tr.ux_slave_transfer_request_actual_length = n;

    var done = (n >= req);
    if (held < mps) {
        done = true;
    }
    if (done) {
        tr.ux_slave_transfer_request_completion_code = ux.UX_SUCCESS;
        state.g_dcd.pipes[pipe].xfer = null;
        _ = ux._tx_semaphore_put(&tr.ux_slave_transfer_request_semaphore);
        return ux.UX_SUCCESS;
    }
    if (ra8_hal.abi.ra8_usb_rearm_out_pipe(state.g_dcd.speed, pipe) != fw_core.err.k_ra8_ok) {
        state.g_dcd.pipes[pipe].xfer = null;
        return ux.UX_TRANSFER_ERROR;
    }
    return ux.UX_SUCCESS;
}

fn fifoLock() u32 {
    if (comptime state.is_thumb) {
        const primask = asm volatile ("mrs %[out], primask"
            : [out] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return primask;
    }
    return 0;
}

fn fifoUnlock(primask: u32) void {
    if (comptime state.is_thumb) {
        if ((primask & 1) == 0) {
            asm volatile ("cpsie i" ::: .{ .memory = true });
        }
    }
}

fn submitInPipe(tr: *ux.UxSlaveTransfer, pipe: u8) u32 {
    if (tr.ux_slave_transfer_request_requested_length > 0xFFFF) {
        state.g_dcd.pipes[pipe].xfer = null;
        return ux.UX_TRANSFER_ERROR;
    }
    const total: u16 = @intCast(tr.ux_slave_transfer_request_requested_length);
    const mps: u16 = state.g_dcd.pipes[pipe].max_pkt;
    if (mps == 0) {
        state.g_dcd.pipes[pipe].xfer = null;
        return ux.UX_TRANSFER_ERROR;
    }
    const chunk: u16 = if (total > mps) mps else total;
    const primask = fifoLock();
    state.g_dcd.pipes[pipe].dir_in = 1;
    state.g_dcd.pipes[pipe].xfer = tr;
    if (ra8_hal.abi.ra8_usb_queue_in(
        state.g_dcd.speed,
        pipe,
        tr.ux_slave_transfer_request_data_pointer,
        chunk,
    ) != fw_core.err.k_ra8_ok) {
        state.g_dcd.pipes[pipe].xfer = null;
        fifoUnlock(primask);
        return ux.UX_TRANSFER_ERROR;
    }
    tr.ux_slave_transfer_request_actual_length = chunk;
    fifoUnlock(primask);
    return ux.UX_SUCCESS;
}

fn submitPipe(tr: *ux.UxSlaveTransfer, pipe: u8, ep_addr: u8) u32 {
    if ((ep_addr & state.k_ra8_usb_ep_addr_dir_in_bit) != 0) {
        return submitInPipe(tr, pipe);
    }
    const primask = fifoLock();
    defer fifoUnlock(primask);
    state.g_dcd.pipes[pipe].dir_in = 0;
    state.g_dcd.pipes[pipe].xfer = tr;
    if (state.g_orphan_len != 0 and state.g_orphan_pipe == pipe) {
        return submitConsumeOrphan(tr, pipe);
    }
    if (ra8_hal.abi.ra8_usb_rearm_out_pipe(state.g_dcd.speed, pipe) != fw_core.err.k_ra8_ok) {
        state.g_dcd.pipes[pipe].xfer = null;
        return ux.UX_TRANSFER_ERROR;
    }
    return ux.UX_SUCCESS;
}

/// Dispatch USBX UX_DCD_TRANSFER_REQUEST onto EP0 or a data pipe.
pub fn transferRequest(tr_opt: ?*ux.UxSlaveTransfer) u32 {
    state.volInc(u32, &state.g_diag.xfer_req_total);
    const tr = tr_opt orelse {
        state.volInc(u32, &state.g_diag.xfer_req_null_arg);
        return ux.UX_ERROR;
    };
    const ep = tr.ux_slave_transfer_request_endpoint orelse {
        state.volInc(u32, &state.g_diag.xfer_req_null_arg);
        return ux.UX_ERROR;
    };

    const ep_addr: u8 = ep.ux_slave_endpoint_descriptor.bEndpointAddress;
    const pipe = state.epToPipe(ep_addr);
    if (pipe == 0) {
        return ep0Transfer(tr);
    }
    if (pipe >= state.k_ux_dcd_ra8_usb_max_pipes) {
        state.volInc(u32, &state.g_diag.xfer_req_bad_pipe);
        return ux.UX_ERROR;
    }

    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_in);
        if ((ep_addr & state.k_ra8_usb_ep_addr_dir_in_bit) == 0) {
            state.volInc(u32, &state.g_diag.xfer_req_pipe2_out_dir);
        }
    }

    if (tr.ux_slave_transfer_request_requested_length > 0xFFFF or state.g_dcd.pipes[pipe].max_pkt == 0) {
        return ux.UX_TRANSFER_ERROR;
    }
    tr.ux_slave_transfer_request_actual_length = 0;
    tr.ux_slave_transfer_request_completion_code = ux.UX_TRANSFER_ERROR;
    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_stashed);
    }

    const submit_rc = submitPipe(tr, pipe, ep_addr);
    if (submit_rc != ux.UX_SUCCESS) {
        return submit_rc;
    }
    return waitCompletion(tr, pipe);
}
