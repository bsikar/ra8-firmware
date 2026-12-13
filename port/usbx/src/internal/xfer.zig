//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Task-context USBX transfer submission (EP0 control, bulk/intr IN/OUT,
//! orphan OUT consumption, and CFIFO interrupt-mask critical section).

const state = @import("state.zig");
const c = state.c;

const is_standalone = @hasDecl(c, "UX_DEVICE_STANDALONE");

fn ep0Transfer(tr: [*c]c.UX_SLAVE_TRANSFER) c_uint {
    if (tr.*.ux_slave_transfer_request_in_transfer_length != 0 and
        tr.*.ux_slave_transfer_request_data_pointer != null)
    {
        const len: u16 = @intCast(tr.*.ux_slave_transfer_request_in_transfer_length);
        if (c.ra8_usb_dcp_in_data(
            state.g_dcd.speed,
            tr.*.ux_slave_transfer_request_data_pointer,
            len,
        ) != c.k_ra8_ok) {
            return c.UX_TRANSFER_ERROR;
        }
        tr.*.ux_slave_transfer_request_actual_length = len;
        return c.UX_SUCCESS;
    }
    if (c.ra8_usb_control_response(state.g_dcd.speed, true) != c.k_ra8_ok) {
        return c.UX_TRANSFER_ERROR;
    }
    return c.UX_SUCCESS;
}

fn waitCompletion(tr: [*c]c.UX_SLAVE_TRANSFER, pipe: u8) c_uint {
    var timeout: c.ULONG = tr.*.ux_slave_transfer_request_timeout;
    if (timeout == 0) {
        timeout = c.TX_WAIT_FOREVER;
    }
    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_block);
    }
    const sem_status = c.tx_semaphore_get(&tr.*.ux_slave_transfer_request_semaphore, timeout);
    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_woken);
    }
    if (sem_status != c.TX_SUCCESS) {
        state.g_dcd.pipes[pipe].xfer = null;
        tr.*.ux_slave_transfer_request_completion_code = c.UX_TRANSFER_ERROR;
        return c.UX_TRANSFER_ERROR;
    }
    return @intCast(tr.*.ux_slave_transfer_request_completion_code);
}

fn submitConsumeOrphan(tr: [*c]c.UX_SLAVE_TRANSFER, pipe: u8) c_uint {
    const req: u16 = @intCast(tr.*.ux_slave_transfer_request_requested_length);
    const mps: u16 = state.g_dcd.pipes[pipe].max_pkt;
    const held: u16 = state.g_orphan_len;
    const n: u16 = if (held < req) held else req;
    state.traceEvent(@intCast(c.k_dcd_trace_kind_ouse), state.g_orphan_buf[0], held);
    if (n > 0) {
        @memcpy(tr.*.ux_slave_transfer_request_data_pointer[0..n], state.g_orphan_buf[0..n]);
    }
    state.g_orphan_len = 0;
    tr.*.ux_slave_transfer_request_actual_length = n;

    var done = (n >= req);
    if (held < mps) {
        done = true;
    }
    if (done) {
        tr.*.ux_slave_transfer_request_completion_code = c.UX_SUCCESS;
        state.g_dcd.pipes[pipe].xfer = null;
        if (comptime !is_standalone) {
            _ = c.tx_semaphore_put(&tr.*.ux_slave_transfer_request_semaphore);
        }
        return c.UX_SUCCESS;
    }
    if (c.ra8_usb_rearm_out_pipe(state.g_dcd.speed, pipe) != c.k_ra8_ok) {
        state.g_dcd.pipes[pipe].xfer = null;
        return c.UX_TRANSFER_ERROR;
    }
    return c.UX_SUCCESS;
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

fn submitInPipe(tr: [*c]c.UX_SLAVE_TRANSFER, pipe: u8) c_uint {
    const total: u16 = @intCast(tr.*.ux_slave_transfer_request_requested_length);
    const mps: u16 = state.g_dcd.pipes[pipe].max_pkt;
    const chunk: u16 = if (total > mps) mps else total;
    const primask = fifoLock();
    if (c.ra8_usb_queue_in(
        state.g_dcd.speed,
        pipe,
        tr.*.ux_slave_transfer_request_data_pointer,
        chunk,
    ) != c.k_ra8_ok) {
        fifoUnlock(primask);
        state.g_dcd.pipes[pipe].xfer = null;
        return c.UX_TRANSFER_ERROR;
    }
    tr.*.ux_slave_transfer_request_actual_length = chunk;
    fifoUnlock(primask);
    return c.UX_SUCCESS;
}

fn submitPipe(tr: [*c]c.UX_SLAVE_TRANSFER, pipe: u8, ep_addr: u8) c_uint {
    if ((ep_addr & c.k_ra8_usb_ep_addr_dir_in_bit) != 0) {
        return submitInPipe(tr, pipe);
    }
    if (state.g_orphan_len != 0) {
        if (state.g_orphan_pipe == pipe) {
            return submitConsumeOrphan(tr, pipe);
        }
    }
    if (c.ra8_usb_rearm_out_pipe(state.g_dcd.speed, pipe) != c.k_ra8_ok) {
        state.g_dcd.pipes[pipe].xfer = null;
        return c.UX_TRANSFER_ERROR;
    }
    return c.UX_SUCCESS;
}

/// Dispatch USBX UX_DCD_TRANSFER_REQUEST onto EP0 or a data pipe.
pub fn transferRequest(tr: [*c]c.UX_SLAVE_TRANSFER) c_uint {
    state.volInc(u32, &state.g_diag.xfer_req_total);
    if (tr == null) {
        state.volInc(u32, &state.g_diag.xfer_req_null_arg);
        return c.UX_TRANSFER_ERROR;
    }
    if (tr.*.ux_slave_transfer_request_endpoint == null) {
        state.volInc(u32, &state.g_diag.xfer_req_null_arg);
        return c.UX_TRANSFER_ERROR;
    }

    const ep: [*c]c.UX_SLAVE_ENDPOINT = tr.*.ux_slave_transfer_request_endpoint;
    const ep_addr: u8 = @intCast(ep.*.ux_slave_endpoint_descriptor.bEndpointAddress);
    const pipe = state.epToPipe(ep_addr);
    if (pipe >= c.k_ux_dcd_ra8_usb_max_pipes) {
        state.volInc(u32, &state.g_diag.xfer_req_bad_pipe);
        return c.UX_TRANSFER_ERROR;
    }
    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_in);
        if ((ep_addr & c.k_ra8_usb_ep_addr_dir_in_bit) == 0) {
            state.volInc(u32, &state.g_diag.xfer_req_pipe2_out_dir);
        }
    }

    if (pipe == 0) {
        return ep0Transfer(tr);
    }

    state.g_dcd.pipes[pipe].xfer = tr;
    state.g_dcd.pipes[pipe].ep_addr = ep_addr;
    state.g_dcd.pipes[pipe].dir_in = if ((ep_addr & c.k_ra8_usb_ep_addr_dir_in_bit) != 0) 1 else 0;
    state.g_dcd.pipes[pipe].max_pkt = @intCast(ep.*.ux_slave_endpoint_descriptor.wMaxPacketSize);
    if (pipe == 2) {
        state.volInc(u32, &state.g_diag.xfer_req_pipe2_stashed);
    }

    const submit = submitPipe(tr, pipe, ep_addr);
    if (submit != c.UX_SUCCESS) {
        return submit;
    }

    if (comptime !is_standalone) {
        return waitCompletion(tr, pipe);
    }
    return c.UX_SUCCESS;
}
