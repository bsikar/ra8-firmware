//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX DFU device class compatibility implementation (`_ux_device_class_dfu_entry`).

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

const notify_end_download: usize = 0x02;

const DfuInstance = struct {
    in_use: bool = false,
    param: t.UxSlaveClassDfuParameter = .{},
    status: u8 = 0,
    state: DfuState = .dfu_idle,
};

var dfu_state: DfuInstance = .{};

pub fn resetState() void {
    dfu_state = .{};
}

fn handleRequest(tr: *t.UxSlaveTransfer) u32 {
    const slave = sys.system_slave orelse return t.UX_ERROR;
    const setup = &tr.ux_slave_transfer_request_setup;
    const req_byte = setup[1];
    const w_val = @as(u16, setup[2]) | (@as(u16, setup[3]) << 8);
    const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);

    switch (req_byte) {
        @backingInt(DfuRequest.detach) => return t.UX_SUCCESS,
        @backingInt(DfuRequest.dnload) => {
            if (w_len == 0) {
                dfu_state.state = .dfu_manifest_sync;
                if (dfu_state.param.ux_slave_class_dfu_parameter_notify) |n| {
                    _ = n(&dfu_state, notify_end_download);
                }
                return t.UX_SUCCESS;
            }
            const write_fn = dfu_state.param.ux_slave_class_dfu_parameter_write orelse return t.UX_ERROR;
            const data = tr.ux_slave_transfer_request_data_pointer orelse return t.UX_ERROR;
            var media_status: usize = 0;
            const rc = write_fn(&dfu_state, w_val, data, tr.ux_slave_transfer_request_actual_length, &media_status);
            if (rc != t.UX_SUCCESS or media_status != 0) {
                dfu_state.status = @truncate(media_status);
                dfu_state.state = .dfu_error;
                return t.UX_ERROR;
            }
            dfu_state.state = .dfu_dnload_sync;
            return t.UX_SUCCESS;
        },
        @backingInt(DfuRequest.upload) => {
            const read_fn = dfu_state.param.ux_slave_class_dfu_parameter_read orelse return t.UX_ERROR;
            if (w_len > sys.ep0_buf_bytes) {
                dfu_state.state = .dfu_error;
                return t.UX_ERROR;
            }
            var actual: usize = 0;
            const buf = tr.ux_slave_transfer_request_data_pointer orelse &sys.ep0_buf;
            if (read_fn(&dfu_state, w_val, buf, w_len, &actual) != t.UX_SUCCESS) {
                dfu_state.state = .dfu_error;
                return t.UX_ERROR;
            }
            const safe_actual = @min(@as(usize, actual), sys.ep0_buf_bytes);
            dfu_state.state = if (safe_actual < w_len) .dfu_idle else .dfu_upload_idle;
            return dev.replyEp0In(slave, tr, buf[0..safe_actual], w_len);
        },
        @backingInt(DfuRequest.getstatus) => {
            var media_status: usize = dfu_state.status;
            if (dfu_state.param.ux_slave_class_dfu_parameter_get_status) |gs| {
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
            return dev.replyEp0In(slave, tr, &resp, w_len);
        },
        @backingInt(DfuRequest.clrstatus) => {
            dfu_state.status = 0;
            dfu_state.state = .dfu_idle;
            return t.UX_SUCCESS;
        },
        @backingInt(DfuRequest.getstate) => {
            const st = [_]u8{@backingInt(dfu_state.state)};
            return dev.replyEp0In(slave, tr, &st, w_len);
        },
        @backingInt(DfuRequest.abort) => {
            dfu_state.state = .dfu_idle;
            return t.UX_SUCCESS;
        },
        else => return t.UX_ERROR,
    }
}

pub export fn _ux_device_class_dfu_entry(command: ?*t.UxSlaveClassCommand) callconv(.c) u32 {
    const cmd = command orelse return t.UX_ERROR;
    switch (cmd.ux_slave_class_command_request) {
        t.UX_SLAVE_CLASS_COMMAND_INITIALIZE => {
            dfu_state = .{ .in_use = true };
            if (cmd.ux_slave_class_command_parameter) |p| {
                const param: *const t.UxSlaveClassDfuParameter = @ptrCast(@alignCast(p));
                dfu_state.param = param.*;
            }
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_UNINITIALIZE => {
            dfu_state = .{};
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_ACTIVATE => {
            dfu_state.state = .dfu_idle;
            if (dfu_state.param.ux_slave_class_dfu_parameter_instance_activate) |act| act(&dfu_state);
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_DEACTIVATE => {
            if (dfu_state.param.ux_slave_class_dfu_parameter_instance_deactivate) |deact| deact(&dfu_state);
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_REQUEST => {
            const tr: *t.UxSlaveTransfer = @ptrCast(@alignCast(cmd.ux_slave_class_command_parameter orelse return t.UX_ERROR));
            return handleRequest(tr);
        },
        else => return t.UX_SUCCESS,
    }
}
