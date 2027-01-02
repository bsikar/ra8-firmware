//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Task-context ra8_usb_core transfer submission (EP0 control, bulk/intr IN/OUT,
//! orphan OUT consumption, and CFIFO interrupt-mask critical section).

const state = @import("state.zig");
const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const usb_types = state.usb_types;

fn ep0Transfer(tr: *usb_types.Transfer) u32 {
    if (tr.in_transfer_len != 0 and
        tr.data_ptr != null)
    {
        if (tr.in_transfer_len > 0xFFFF) return usb_types.status_transfer_error;
        const len: u16 = @intCast(tr.in_transfer_len);
        if (ra8_hal.abi.ra8_usb_dcp_in_data(
            state.dcd.speed,
            tr.data_ptr,
            len,
        ) != fw_core.err.ok) {
            return usb_types.status_transfer_error;
        }
        tr.actual_len = len;
        return usb_types.status_ok;
    }
    if (ra8_hal.abi.ra8_usb_control_response(state.dcd.speed, true) != fw_core.err.ok) {
        return usb_types.status_transfer_error;
    }
    return usb_types.status_ok;
}

fn waitCompletion(tr: *usb_types.Transfer, pipe: u8) u32 {
    var timeout: usize = tr.timeout;
    if (timeout == 0) {
        timeout = usb_types.wait_forever;
    }
    if (pipe == 2) {
        state.volInc(u32, &state.diag.xfer_req_pipe2_block);
    }
    const sem_status = usb_types.semTake(&tr.semaphore, timeout);
    if (pipe == 2) {
        state.volInc(u32, &state.diag.xfer_req_pipe2_woken);
    }
    if (sem_status != usb_types.rtos_ok) {
        state.dcd.pipes[pipe].xfer = null;
        tr.completion_code = usb_types.status_transfer_error;
        return usb_types.status_transfer_error;
    }
    return @intCast(tr.completion_code);
}

fn submitConsumeOrphan(tr: *usb_types.Transfer, pipe: u8) u32 {
    if (tr.requested_len > 0xFFFF) {
        state.dcd.pipes[pipe].xfer = null;
        return usb_types.status_transfer_error;
    }
    const req: u16 = @intCast(tr.requested_len);
    const mps: u16 = state.dcd.pipes[pipe].max_pkt;
    const held: u16 = state.orphan_len;
    const n: u16 = if (held < req) held else req;
    state.traceEvent(state.dcd_trace_kind_ouse, state.orphan_buf[0], held);
    if (n > 0) {
        const dst = tr.data_ptr orelse {
            state.dcd.pipes[pipe].xfer = null;
            return usb_types.status_transfer_error;
        };
        @memcpy(dst[0..n], state.orphan_buf[0..n]);
    }
    state.orphan_len = 0;
    tr.actual_len = n;

    var done = (n >= req);
    if (held < mps) {
        done = true;
    }
    if (done) {
        tr.completion_code = usb_types.status_ok;
        state.dcd.pipes[pipe].xfer = null;
        _ = usb_types.semGive(&tr.semaphore);
        return usb_types.status_ok;
    }
    if (ra8_hal.abi.ra8_usb_rearm_out_pipe(state.dcd.speed, pipe) != fw_core.err.ok) {
        state.dcd.pipes[pipe].xfer = null;
        return usb_types.status_transfer_error;
    }
    return usb_types.status_ok;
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

fn submitInPipe(tr: *usb_types.Transfer, pipe: u8) u32 {
    if (tr.requested_len > 0xFFFF) {
        state.dcd.pipes[pipe].xfer = null;
        return usb_types.status_transfer_error;
    }
    const total: u16 = @intCast(tr.requested_len);
    const mps: u16 = state.dcd.pipes[pipe].max_pkt;
    if (mps == 0) {
        state.dcd.pipes[pipe].xfer = null;
        return usb_types.status_transfer_error;
    }
    const chunk: u16 = if (total > mps) mps else total;
    const primask = fifoLock();
    state.dcd.pipes[pipe].dir_in = 1;
    state.dcd.pipes[pipe].xfer = tr;
    if (ra8_hal.abi.ra8_usb_queue_in(
        state.dcd.speed,
        pipe,
        tr.data_ptr,
        chunk,
    ) != fw_core.err.ok) {
        state.dcd.pipes[pipe].xfer = null;
        fifoUnlock(primask);
        return usb_types.status_transfer_error;
    }
    tr.actual_len = chunk;
    fifoUnlock(primask);
    return usb_types.status_ok;
}

fn submitPipe(tr: *usb_types.Transfer, pipe: u8, ep_addr: u8) u32 {
    if ((ep_addr & state.ra8_usb_ep_addr_dir_in_bit) != 0) {
        return submitInPipe(tr, pipe);
    }
    const primask = fifoLock();
    defer fifoUnlock(primask);
    state.dcd.pipes[pipe].dir_in = 0;
    state.dcd.pipes[pipe].xfer = tr;
    if (state.orphan_len != 0 and state.orphan_pipe == pipe) {
        return submitConsumeOrphan(tr, pipe);
    }
    if (ra8_hal.abi.ra8_usb_rearm_out_pipe(state.dcd.speed, pipe) != fw_core.err.ok) {
        state.dcd.pipes[pipe].xfer = null;
        return usb_types.status_transfer_error;
    }
    return usb_types.status_ok;
}

/// Dispatch ra8_usb_core dcd_cmd_transfer_request onto EP0 or a data pipe.
pub fn transferRequest(tr_opt: ?*usb_types.Transfer) u32 {
    state.volInc(u32, &state.diag.xfer_req_total);
    const tr = tr_opt orelse {
        state.volInc(u32, &state.diag.xfer_req_null_arg);
        return usb_types.status_error;
    };
    const ep = tr.endpoint orelse {
        state.volInc(u32, &state.diag.xfer_req_null_arg);
        return usb_types.status_error;
    };

    const ep_addr: u8 = ep.descriptor.bEndpointAddress;
    const pipe = state.epToPipe(ep_addr);
    if (pipe == 0) {
        return ep0Transfer(tr);
    }
    if (pipe >= state.ra8_usb_dcd_max_pipes) {
        state.volInc(u32, &state.diag.xfer_req_bad_pipe);
        return usb_types.status_error;
    }

    if (pipe == 2) {
        state.volInc(u32, &state.diag.xfer_req_pipe2_in);
        if ((ep_addr & state.ra8_usb_ep_addr_dir_in_bit) == 0) {
            state.volInc(u32, &state.diag.xfer_req_pipe2_out_dir);
        }
    }

    if (tr.requested_len > 0xFFFF or state.dcd.pipes[pipe].max_pkt == 0) {
        return usb_types.status_transfer_error;
    }
    tr.actual_len = 0;
    tr.completion_code = usb_types.status_transfer_error;
    if (pipe == 2) {
        state.volInc(u32, &state.diag.xfer_req_pipe2_stashed);
    }

    const submit_rc = submitPipe(tr, pipe, ep_addr);
    if (submit_rc != usb_types.status_ok) {
        return submit_rc;
    }
    return waitCompletion(tr, pipe);
}
