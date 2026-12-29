//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exports the Eclipse USBX C-ABI compatibility symbols backed by `ra8_usb_core`.

pub const types = @import("usb_types");
pub const system = @import("usb_system.zig");
pub const device = @import("usb_device.zig");
pub const cdc_hid = @import("usb_cdc_hid.zig");
pub const dfu = @import("usb_dfu.zig");
pub const msc = @import("usb_msc.zig");

comptime {
    _ = types;
    _ = system;
    _ = device;
    _ = cdc_hid;
    _ = dfu;
    _ = msc;
}

test {
    _ = usb_runtime_tests;
}

const usb_runtime_tests = struct {
    const std = @import("std");
    const compat = @import("usb_runtime.zig");
    const t = compat.types;
    const sys = compat.system;
    const dev = compat.device;

    // Stub `fw_rtos` `_tx_*` primitives & storage inquiry for host-mode compat testing.
    var s_sem_puts: u32 = 0;
    var s_dcd_addr: usize = 0;
    var s_dcd_stalled: bool = false;
    var s_dcd_ep0_tx_len: usize = 0;
    var s_dcd_ep0_tx_buf: [256]u8 = @splat(0);
    var s_created_eps: u32 = 0;

    fn mockSemCreate(sem: *t.TxSemaphore, _: [*:0]u8, init: usize) u32 {
        sem[0] = init;
        return 0;
    }
    fn mockSemDelete(_: *t.TxSemaphore) u32 {
        return 0;
    }
    fn mockSemPut(sem: *t.TxSemaphore) u32 {
        sem[0] += 1;
        s_sem_puts += 1;
        return 0;
    }
    fn mockSemGet(sem: *t.TxSemaphore, _: usize) u32 {
        if (sem[0] > 0) sem[0] -= 1;
        return 0;
    }
    fn mockThreadCreate(_: *t.TxThread, _: [*:0]u8, _: *const fn (usize) void, _: usize, _: ?*anyopaque, _: usize, _: u32, _: u32, _: usize, _: u32) u32 {
        return 0;
    }
    fn mockThreadTerminate(_: *t.TxThread) u32 {
        return 0;
    }
    fn mockThreadDelete(_: *t.TxThread) u32 {
        return 0;
    }
    fn mockThreadSleep(_: usize) u32 {
        return 0;
    }

    fn installTxHooks() void {
        t.tx_hooks = .{
            .semaphore_create = mockSemCreate,
            .semaphore_delete = mockSemDelete,
            .semaphore_put = mockSemPut,
            .semaphore_get = mockSemGet,
            .thread_create = mockThreadCreate,
            .thread_terminate = mockThreadTerminate,
            .thread_delete = mockThreadDelete,
            .thread_sleep = mockThreadSleep,
        };
    }

    fn mockDcdFn(_: ?*t.UxSlaveDcd, func: u32, param: ?*anyopaque) u32 {
        switch (func) {
            t.UX_DCD_SET_DEVICE_ADDRESS => s_dcd_addr = @intFromPtr(param),
            t.UX_DCD_CREATE_ENDPOINT => s_created_eps += 1,
            t.UX_DCD_STALL_ENDPOINT => s_dcd_stalled = true,
            t.UX_DCD_TRANSFER_REQUEST => {
                if (param) |p| {
                    const tr: *t.UxSlaveTransfer = @ptrCast(@alignCast(p));
                    const n = @min(@as(usize, tr.ux_slave_transfer_request_in_transfer_length), s_dcd_ep0_tx_buf.len);
                    if (tr.ux_slave_transfer_request_data_pointer) |dp| {
                        @memcpy(s_dcd_ep0_tx_buf[0..n], dp[0..n]);
                    }
                    s_dcd_ep0_tx_len = n;
                    tr.ux_slave_transfer_request_actual_length = @intCast(n);
                    tr.ux_slave_transfer_request_completion_code = t.UX_SUCCESS;
                }
            },
            else => {},
        }
        return t.UX_SUCCESS;
    }

    test "usb_runtime: system init, utility descriptor parse, and Chapter 9 enumeration" {
        installTxHooks();
        var pool: [128]u8 = @splat(0);
        s_dcd_addr = 0;
        s_dcd_stalled = false;
        s_created_eps = 0;
        cdc_hid.resetState();

        try std.testing.expectEqual(t.UX_SUCCESS, sys._ux_system_initialize(&pool, pool.len, null, 0));
        const slave = sys.system_slave.?;
        slave.ux_system_slave_dcd.ux_slave_dcd_function = &mockDcdFn;

        var fw = [_]u8{
            // Device descriptor (18B)
            18, 1, 0x00, 0x02, 0x02, 0, 0, 64,   0x09, 0x12, 0x17, 0x00, 0x00, 0x01, 1,    2, 0, 1,
            // Config descriptor (32B total = 9 + 9 + 7 + 7)
            9,  2, 32,   0,    1,    1, 0, 0x80, 50,   9,    4,    0,    0,    2,    0x0A, 0, 0, 0,
            7,  5, 0x81, 0x02, 64,   0, 0, 7,    5,    0x02, 0x02, 64,   0,    0,
        };
        var str_fw = [_]u8{ 0x09, 0x04, 1, 3, 'R', 'A', '8' };
        var lang_fw = [_]u8{ 0x09, 0x04 };
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_initialize(&fw, fw.len, &fw, fw.len, &str_fw, str_fw.len, &lang_fw, lang_fw.len, null));

        const State = struct {
            var activated: bool = false;
            fn onActivate(_: ?*anyopaque) void {
                activated = true;
            }
        };
        State.activated = false;
        var cdc_param: t.UxSlaveClassCdcAcmParameter = .{ .ux_slave_class_cdc_acm_instance_activate = &State.onActivate };
        var cls_name = "ux_slave_class_cdc_acm".*;
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_class_register(&cls_name, &cdc_hid._ux_device_class_cdc_acm_entry, 1, 0, &cdc_param));

        const tr = &slave.ux_system_slave_device.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request;
        // GET_DESCRIPTOR(String 1 -> UTF-16LE "RA8")
        tr.ux_slave_transfer_request_setup = .{ 0x80, 0x06, 0x01, 0x03, 0x09, 0x04, 64, 0 };
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_control_request_process(tr));
        try std.testing.expectEqual(@as(usize, 8), s_dcd_ep0_tx_len);
        try std.testing.expectEqualSlices(u8, &.{ 8, 3, 'R', 0, 'A', 0, '8', 0 }, s_dcd_ep0_tx_buf[0..8]);

        // SET_ADDRESS(7) & SET_CONFIGURATION(1)
        tr.ux_slave_transfer_request_setup = .{ 0x00, 0x05, 7, 0, 0, 0, 0, 0 };
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_control_request_process(tr));
        try std.testing.expectEqual(@as(usize, 7), s_dcd_addr);

        tr.ux_slave_transfer_request_setup = .{ 0x00, 0x09, 1, 0, 0, 0, 0, 0 };
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_control_request_process(tr));
        try std.testing.expectEqual(t.UX_DEVICE_CONFIGURED, slave.ux_system_slave_device.ux_slave_device_state);
        try std.testing.expect(State.activated);
        try std.testing.expectEqual(@as(u32, 2), s_created_eps);
    }

    test "usb_runtime: dfu class dnload, notify, and status flow" {
        installTxHooks();
        var pool: [128]u8 = @splat(0);
        dfu.resetState();
        try std.testing.expectEqual(t.UX_SUCCESS, sys._ux_system_initialize(&pool, pool.len, null, 0));
        const slave = sys.system_slave.?;
        slave.ux_system_slave_dcd.ux_slave_dcd_function = &mockDcdFn;

        const DfuHooks = struct {
            var wrote: u32 = 0;
            var ended: bool = false;
            fn writeFn(_: ?*anyopaque, _: usize, _: [*]u8, len: usize, st: *usize) u32 {
                wrote += @truncate(len);
                st.* = 0;
                return t.UX_SUCCESS;
            }
            fn notifyFn(_: ?*anyopaque, n: usize) u32 {
                if (n == 0x02) ended = true;
                return t.UX_SUCCESS;
            }
        };
        DfuHooks.wrote = 0;
        DfuHooks.ended = false;
        var param: t.UxSlaveClassDfuParameter = .{
            .ux_slave_class_dfu_parameter_write = &DfuHooks.writeFn,
            .ux_slave_class_dfu_parameter_notify = &DfuHooks.notifyFn,
        };
        var cls_name = "ux_slave_class_dfu".*;
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_class_register(&cls_name, &dfu._ux_device_class_dfu_entry, 1, 0, &param));

        const tr = &slave.ux_system_slave_device.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request;
        var payload = [_]u8{ 1, 2, 3, 4 };
        tr.ux_slave_transfer_request_data_pointer = &payload;
        tr.ux_slave_transfer_request_actual_length = 4;
        tr.ux_slave_transfer_request_setup = .{ 0x21, 1, 0, 0, 0, 0, 4, 0 }; // DFU_DNLOAD
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_control_request_process(tr));
        try std.testing.expectEqual(@as(u32, 4), DfuHooks.wrote);

        tr.ux_slave_transfer_request_setup = .{ 0x21, 1, 1, 0, 0, 0, 0, 0 }; // ZLP END_DOWNLOAD
        try std.testing.expectEqual(t.UX_SUCCESS, dev._ux_device_stack_control_request_process(tr));
        try std.testing.expect(DfuHooks.ended);

        var desc: t.UxDeviceDescriptor = .{};
        const raw = [_]u8{ 18, 1, 0x00, 0x02, 0x02, 0, 0, 64, 0x09, 0x12, 0x17, 0x00, 0x00, 0x01, 1, 2, 0, 1 };
        try std.testing.expectEqual(t.UX_SUCCESS, t.parseDescriptor(&raw, &t.device_descriptor_structure, std.mem.asBytes(&desc)));
        try std.testing.expectEqual(@as(u8, 64), desc.bMaxPacketSize0);
        _ = msc;
    }
};
