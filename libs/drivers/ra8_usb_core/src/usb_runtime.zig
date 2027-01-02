//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig USB device-stack runtime root (`ra8_usb_core_runtime`):
//! ties together `usb_system`, `usb_device`, `usb_cdc_hid`, `usb_dfu`, and `usb_msc`.

const builtin = @import("builtin");
pub const types = @import("usb_types");
pub const system = @import("usb_system.zig");
pub const device = @import("usb_device.zig");
pub const cdc_hid = @import("usb_cdc_hid.zig");
pub const dfu = @import("usb_dfu.zig");
pub const msc = @import("usb_msc.zig");
pub const msc_inquiry = @import("msc_inquiry.zig");

comptime {
    _ = types;
    _ = system;
    _ = device;
    _ = cdc_hid;
    _ = dfu;
    _ = msc;
    _ = msc_inquiry;
}

test {
    _ = msc;
    _ = msc_inquiry;
}

const runtime_tests = if (!builtin.is_test) struct {} else struct {
    const std = @import("std");
    const t = types;

    var s_dcd_addr: usize = 0;
    var s_dcd_ep0_tx_len: usize = 0;
    var s_dcd_ep0_tx_buf: [64]u8 = @splat(0);
    var s_created_eps: u32 = 0;

    fn mockSemCreate(_: *t.RtosSemaphore, _: u32) u32 {
        return t.rtos_ok;
    }
    fn mockSemDelete(_: *t.RtosSemaphore) u32 {
        return t.rtos_ok;
    }
    fn mockSemPut(_: *t.RtosSemaphore) u32 {
        return t.rtos_ok;
    }
    fn mockSemGet(_: *t.RtosSemaphore, _: usize) u32 {
        return t.rtos_ok;
    }
    fn mockThreadCreate(_: *t.RtosThread, _: []const u8, _: t.ThreadEntryFn, _: usize, _: []u8, _: u32) u32 {
        return t.rtos_ok;
    }
    fn mockThreadTerminate(_: *t.RtosThread) u32 {
        return t.rtos_ok;
    }
    fn mockThreadSleep(_: u32) u32 {
        return t.rtos_ok;
    }

    fn installRtosHooks() void {
        t.setRtosOps(.{
            .sem_create = mockSemCreate,
            .sem_delete = mockSemDelete,
            .sem_give = mockSemPut,
            .sem_take = mockSemGet,
            .thread_create = mockThreadCreate,
            .thread_terminate = mockThreadTerminate,
            .thread_sleep = mockThreadSleep,
        });
    }

    fn mockDcdFn(_: ?*t.Dcd, func: u32, param: ?*anyopaque) u32 {
        switch (func) {
            t.dcd_cmd_set_device_address => {
                s_dcd_addr = @intFromPtr(param);
                return t.status_ok;
            },
            t.dcd_cmd_create_endpoint => {
                s_created_eps += 1;
                return t.status_ok;
            },
            t.dcd_cmd_transfer_request => {
                const tr: *t.Transfer = @ptrCast(@alignCast(param orelse return t.status_error));
                const n = @min(tr.in_transfer_len, s_dcd_ep0_tx_buf.len);
                if (tr.data_ptr) |p| @memcpy(s_dcd_ep0_tx_buf[0..n], p[0..n]);
                s_dcd_ep0_tx_len = n;
                tr.actual_len = n;
                return t.status_ok;
            },
            else => return t.status_ok,
        }
    }

    test "usb_runtime: system_init, GET_DESCRIPTOR, SET_ADDRESS, and SET_CONFIGURATION activate CDC" {
        installRtosHooks();
        var pool: [128]u8 = @splat(0);
        s_dcd_addr = 0;
        s_dcd_ep0_tx_len = 0;
        s_created_eps = 0;
        cdc_hid.resetState();

        try std.testing.expectEqual(t.status_ok, system.init(&pool, pool.len, null, 0));
        const dev_sys = system.deviceSystem().?;
        dev_sys.dcd.function = &mockDcdFn;

        var fw = [_]u8{
            // Device descriptor (18B)
            18, 1, 0x00, 0x02, 0x02, 0, 0, 64,   0x09, 0x12, 0x17, 0x00, 0x00, 0x01, 1,    2, 0, 1,
            // Config descriptor (32B total = 9 + 9 + 7 + 7)
            9,  2, 32,   0,    1,    1, 0, 0x80, 50,   9,    4,    0,    0,    2,    0x0A, 0, 0, 0,
            7,  5, 0x81, 0x02, 64,   0, 0, 7,    5,    0x02, 0x02, 64,   0,    0,
        };
        var str_fw = [_]u8{ 0x09, 0x04, 1, 3, 'R', 'A', '8' };
        var lang_fw = [_]u8{ 0x09, 0x04 };
        try std.testing.expectEqual(t.status_ok, device.init(&fw, fw.len, &fw, fw.len, &str_fw, str_fw.len, &lang_fw, lang_fw.len, null));

        const State = struct {
            var activated: bool = false;
            fn onActivate(_: ?*anyopaque) void {
                activated = true;
            }
        };
        State.activated = false;
        var cdc_cfg: t.CdcAcmConfig = .{ .activate = &State.onActivate };
        var cls_name = "ra8_usb_class_cdc_acm".*;
        try std.testing.expectEqual(t.status_ok, device.registerClass(&cls_name, &cdc_hid.cdcAcmClassEntry, 1, 0, &cdc_cfg));

        const tr = &dev_sys.device.control_endpoint.transfer_request;
        // GET_DESCRIPTOR(String 1 -> UTF-16LE "RA8")
        tr.setup = .{ 0x80, 0x06, 0x01, 0x03, 0x09, 0x04, 64, 0 };
        try std.testing.expectEqual(t.status_ok, device.processControlRequest(tr));
        try std.testing.expectEqual(@as(usize, 8), s_dcd_ep0_tx_len);
        try std.testing.expectEqualSlices(u8, &.{ 8, 3, 'R', 0, 'A', 0, '8', 0 }, s_dcd_ep0_tx_buf[0..8]);

        // SET_ADDRESS(7) & SET_CONFIGURATION(1)
        tr.setup = .{ 0x00, 0x05, 7, 0, 0, 0, 0, 0 };
        try std.testing.expectEqual(t.status_ok, device.processControlRequest(tr));
        try std.testing.expectEqual(@as(usize, 7), s_dcd_addr);

        tr.setup = .{ 0x00, 0x09, 1, 0, 0, 0, 0, 0 };
        try std.testing.expectEqual(t.status_ok, device.processControlRequest(tr));
        try std.testing.expectEqual(t.device_state_configured, dev_sys.device.state);
        try std.testing.expect(State.activated);
        try std.testing.expectEqual(@as(u32, 2), s_created_eps);
    }

    test "usb_runtime: dfu class dnload, notify, and status flow" {
        installRtosHooks();
        var pool: [128]u8 = @splat(0);
        dfu.resetState();
        try std.testing.expectEqual(t.status_ok, system.init(&pool, pool.len, null, 0));
        const dev_sys = system.deviceSystem().?;
        dev_sys.dcd.function = &mockDcdFn;

        const DfuHooks = struct {
            var wrote: u32 = 0;
            var ended: bool = false;
            fn writeFn(_: ?*anyopaque, _: u32, _: [*]u8, len: u32, st: *u32) u32 {
                wrote += len;
                st.* = 0;
                return t.status_ok;
            }
            fn notifyFn(_: ?*anyopaque, n: u32) u32 {
                if (n == t.dfu_notify_end_download) ended = true;
                return t.status_ok;
            }
        };
        DfuHooks.wrote = 0;
        DfuHooks.ended = false;
        var cfg: t.DfuConfig = .{
            .write = &DfuHooks.writeFn,
            .notify = &DfuHooks.notifyFn,
        };
        var cls_name = "ra8_usb_class_dfu".*;
        try std.testing.expectEqual(t.status_ok, device.registerClass(&cls_name, &dfu.dfuClassEntry, 1, 0, &cfg));

        const tr = &dev_sys.device.control_endpoint.transfer_request;
        var payload = [_]u8{ 1, 2, 3, 4 };
        tr.data_ptr = &payload;
        tr.actual_len = 4;
        tr.setup = .{ 0x21, 1, 0, 0, 0, 0, 4, 0 }; // DFU_DNLOAD
        try std.testing.expectEqual(t.status_ok, device.processControlRequest(tr));
        try std.testing.expectEqual(@as(u32, 4), DfuHooks.wrote);

        tr.setup = .{ 0x21, 1, 1, 0, 0, 0, 0, 0 }; // ZLP END_DOWNLOAD
        try std.testing.expectEqual(t.status_ok, device.processControlRequest(tr));
        try std.testing.expect(DfuHooks.ended);

        var desc: t.DeviceDescriptor = .{};
        const raw = [_]u8{ 18, 1, 0x00, 0x02, 0x02, 0, 0, 64, 0x09, 0x12, 0x17, 0x00, 0x00, 0x01, 1, 2, 0, 1 };
        try std.testing.expectEqual(t.status_ok, t.parseDescriptor(&raw, &t.device_descriptor_structure, std.mem.asBytes(&desc)));
        try std.testing.expectEqual(@as(u8, 64), desc.bMaxPacketSize0);
    }
};
