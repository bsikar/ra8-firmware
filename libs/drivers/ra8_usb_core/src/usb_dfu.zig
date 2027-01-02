//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig DFU device class runtime handler (`ra8_usb_core`).

const t = @import("usb_types");
const dev = @import("usb_device.zig");
const sys = @import("usb_system.zig");

const DfuRequest = enum(u8) {
    detach = 0,
    dnload = 1,
    upload = 2,
    getstatus = 3,
    clrstatus = 4,
    getstate = 5,
    abort = 6,
};

const DfuState = enum(u8) {
    app_idle = 0,
    app_detach = 1,
    dfu_idle = 2,
    dfu_dnload_sync = 3,
    dfu_dnbusy = 4,
    dfu_dnload_idle = 5,
    dfu_manifest_sync = 6,
    dfu_manifest = 7,
    dfu_upload_idle = 9,
    dfu_error = 10,
};

const DfuInstance = struct {
    in_use: bool = false,
    config: t.DfuConfig = .{},
    status: u8 = 0,
    state: DfuState = .dfu_idle,
};

var dfu_state: DfuInstance = .{};

pub fn resetState() void {
    dfu_state = .{};
}

fn handleRequest(tr: *t.Transfer) u32 {
    const dev_sys = sys.system_device orelse return t.status_error;
    const setup = &tr.setup;
    const req_byte = setup[1];
    const w_val = @as(u16, setup[2]) | (@as(u16, setup[3]) << 8);
    const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);

    switch (req_byte) {
        @backingInt(DfuRequest.detach) => return t.status_ok,
        @backingInt(DfuRequest.dnload) => {
            if (w_len == 0) {
                dfu_state.state = .dfu_manifest_sync;
                if (dfu_state.config.notify) |n| {
                    _ = n(&dfu_state, t.dfu_notify_end_download);
                }
                return t.status_ok;
            }
            const write_fn = dfu_state.config.write orelse return t.status_error;
            const data = tr.data_ptr orelse return t.status_error;
            var media_status: u32 = 0;
            const rc = write_fn(&dfu_state, w_val, data, @intCast(tr.actual_len), &media_status);
            if (rc != t.status_ok or media_status != 0) {
                dfu_state.status = @truncate(media_status);
                dfu_state.state = .dfu_error;
                return t.status_error;
            }
            dfu_state.state = .dfu_dnload_sync;
            return t.status_ok;
        },
        @backingInt(DfuRequest.upload) => {
            const read_fn = dfu_state.config.read orelse return t.status_error;
            if (w_len > sys.ep0_buf_bytes) {
                dfu_state.state = .dfu_error;
                return t.status_error;
            }
            var actual: u32 = 0;
            const buf = tr.data_ptr orelse &sys.ep0_buf;
            if (read_fn(&dfu_state, w_val, buf, w_len, &actual) != t.status_ok) {
                dfu_state.state = .dfu_error;
                return t.status_error;
            }
            const safe_actual = @min(@as(usize, actual), sys.ep0_buf_bytes);
            dfu_state.state = if (safe_actual < w_len) .dfu_idle else .dfu_upload_idle;
            return dev.replyEp0In(dev_sys, tr, buf[0..safe_actual], w_len);
        },
        @backingInt(DfuRequest.getstatus) => {
            var media_status: u32 = dfu_state.status;
            if (dfu_state.config.get_status) |gs| {
                _ = gs(&dfu_state, &media_status);
            }
            if (dfu_state.state == .dfu_dnload_sync) dfu_state.state = .dfu_dnload_idle;
            if (dfu_state.state == .dfu_manifest_sync) dfu_state.state = .dfu_idle;
            const resp = [_]u8{
                @truncate(media_status),
                10,
                0,
                0,
                @backingInt(dfu_state.state),
                0,
            };
            return dev.replyEp0In(dev_sys, tr, &resp, w_len);
        },
        @backingInt(DfuRequest.clrstatus) => {
            dfu_state.status = 0;
            dfu_state.state = .dfu_idle;
            return t.status_ok;
        },
        @backingInt(DfuRequest.getstate) => {
            const st = [_]u8{@backingInt(dfu_state.state)};
            return dev.replyEp0In(dev_sys, tr, &st, w_len);
        },
        @backingInt(DfuRequest.abort) => {
            dfu_state.state = .dfu_idle;
            return t.status_ok;
        },
        else => return t.status_error,
    }
}

pub fn dfuClassEntry(command: ?*t.ClassCommand) u32 {
    const cmd = command orelse return t.status_error;
    switch (cmd.request) {
        t.class_cmd_initialize => {
            dfu_state = .{ .in_use = true };
            if (cmd.parameter) |p| {
                const cfg: *const t.DfuConfig = @ptrCast(@alignCast(p));
                dfu_state.config = cfg.*;
            }
            return t.status_ok;
        },
        t.class_cmd_uninitialize => {
            dfu_state = .{};
            return t.status_ok;
        },
        t.class_cmd_activate => {
            dfu_state.state = .dfu_idle;
            if (dfu_state.config.activate) |act| act(&dfu_state);
            return t.status_ok;
        },
        t.class_cmd_deactivate => {
            if (dfu_state.config.deactivate) |deact| deact(&dfu_state);
            return t.status_ok;
        },
        t.class_cmd_request => {
            const tr: *t.Transfer = @ptrCast(@alignCast(cmd.parameter orelse return t.status_error));
            return handleRequest(tr);
        },
        else => return t.status_ok,
    }
}
