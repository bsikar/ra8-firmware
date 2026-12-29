//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Device Firmware Upgrade (DFU) 1.1 class driver with complete state
//! machine (`appIDLE`..`dfuERROR`) and pluggable zero-alloc `FlashBackend`.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");
const dev_stack = @import("stack.zig");

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;

pub const DfuRequest = struct {
    pub const detach: u8 = 0x00;
    pub const dnload: u8 = 0x01;
    pub const upload: u8 = 0x02;
    pub const getstatus: u8 = 0x03;
    pub const clrstatus: u8 = 0x04;
    pub const getstate: u8 = 0x05;
    pub const abort: u8 = 0x06;
};

/// USB DFU 1.1 state machine states (sec 6.1.2).
pub const DfuState = enum(u8) {
    app_idle = 0,
    app_detach = 1,
    dfu_idle = 2,
    dfu_dnload_sync = 3,
    dfu_dnbusy = 4,
    dfu_dnload_idle = 5,
    dfu_manifest_sync = 6,
    dfu_manifest = 7,
    dfu_manifest_wait_reset = 8,
    dfu_upload_idle = 9,
    dfu_error = 10,
};

/// USB DFU 1.1 status codes (sec 6.1.2).
pub const DfuStatus = enum(u8) {
    ok = 0x00,
    err_target = 0x01,
    err_file = 0x02,
    err_write = 0x03,
    err_erase = 0x04,
    err_check_erased = 0x05,
    err_prog = 0x06,
    err_verify = 0x07,
    err_address = 0x08,
    err_notdone = 0x09,
    err_firmware = 0x0A,
    err_vendor = 0x0B,
    err_usbr = 0x0C,
    err_por = 0x0D,
    err_unknown = 0x0E,
    err_stalledpkt = 0x0F,
};

/// Pluggable firmware image storage backend for DFU 1.1.
pub const FlashBackend = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        writeBlock: *const fn (ctx: *anyopaque, block_num: u16, offset: usize, data: []const u8) DfuStatus,
        readBlock: *const fn (ctx: *anyopaque, block_num: u16, offset: usize, out: []u8) usize,
        manifest: *const fn (ctx: *anyopaque, total_bytes: usize) DfuStatus,
        onDetach: *const fn (ctx: *anyopaque, timeout_ms: u16) void,
    };

    pub fn writeBlock(self: FlashBackend, block_num: u16, offset: usize, data: []const u8) DfuStatus {
        return self.vtable.writeBlock(self.ptr, block_num, offset, data);
    }
    pub fn readBlock(self: FlashBackend, block_num: u16, offset: usize, out: []u8) usize {
        return self.vtable.readBlock(self.ptr, block_num, offset, out);
    }
    pub fn manifest(self: FlashBackend, total_bytes: usize) DfuStatus {
        return self.vtable.manifest(self.ptr, total_bytes);
    }
    pub fn onDetach(self: FlashBackend, timeout_ms: u16) void {
        self.vtable.onDetach(self.ptr, timeout_ms);
    }
};

/// Fixed-capacity in-memory flash backend for testing / RAM staging.
pub fn MemoryFlash(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        data: [capacity]u8 = @splat(0xFF),
        written_len: usize = 0,
        manifested: bool = false,
        detach_count: u32 = 0,
        inject_write_error: ?DfuStatus = null,

        pub fn backend(self: *Self) FlashBackend {
            return .{ .ptr = self, .vtable = &vtable };
        }

        const vtable = FlashBackend.VTable{
            .writeBlock = vtWrite,
            .readBlock = vtRead,
            .manifest = vtManifest,
            .onDetach = vtDetach,
        };

        fn fromCtx(ctx: *anyopaque) *Self {
            return @ptrCast(@alignCast(ctx));
        }

        fn vtWrite(ctx: *anyopaque, _: u16, offset: usize, chunk: []const u8) DfuStatus {
            const self = fromCtx(ctx);
            if (self.inject_write_error) |e| return e;
            if (offset > capacity or chunk.len > capacity - offset) return .err_address;
            @memcpy(self.data[offset .. offset + chunk.len], chunk);
            const end_off = offset + chunk.len;
            if (end_off > self.written_len) {
                self.written_len = end_off;
            }
            self.manifested = false;
            return .ok;
        }

        fn vtRead(ctx: *anyopaque, _: u16, offset: usize, out: []u8) usize {
            const self = fromCtx(ctx);
            if (offset >= self.written_len) return 0;
            const n = @min(out.len, self.written_len - offset);
            @memcpy(out[0..n], self.data[offset .. offset + n]);
            return n;
        }

        fn vtManifest(ctx: *anyopaque, total_bytes: usize) DfuStatus {
            const self = fromCtx(ctx);
            if (total_bytes > capacity) return .err_address;
            self.written_len = total_bytes;
            self.manifested = true;
            return .ok;
        }

        fn vtDetach(ctx: *anyopaque, _: u16) void {
            fromCtx(ctx).detach_count += 1;
        }
    };
}

pub const DfuConfig = struct {
    iface_num: u8 = 0,
    transfer_size: u16 = 64,
    detach_timeout_ms: u16 = 255,
    poll_timeout_ms: u24 = 5,
    manifestation_tolerant: bool = true,
    can_download: bool = true,
    can_upload: bool = true,
    start_in_runtime_mode: bool = false,
};

/// Zero-allocation USB DFU 1.1 Device class driver.
pub const DfuDevice = struct {
    cfg: DfuConfig,
    flash: FlashBackend,
    state: DfuState,
    status: DfuStatus = .ok,
    bytes_downloaded: usize = 0,
    bytes_uploaded: usize = 0,
    manifest_ok: bool = false,

    pub fn init(cfg: DfuConfig, flash: FlashBackend) DfuDevice {
        return .{
            .cfg = cfg,
            .flash = flash,
            .state = if (cfg.start_in_runtime_mode) .app_idle else .dfu_idle,
        };
    }

    pub fn classDriver(self: *DfuDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn writeDescriptors(self: *const DfuDevice, w: *desc.DescWriter) UsbError!void {
        const proto: u8 = if (self.state == .app_idle or self.state == .app_detach) 0x01 else 0x02;
        try w.writeInterface(.{
            .interface_number = self.cfg.iface_num,
            .num_endpoints = 0,
            .interface_class = ch9.ClassCode.app_specific,
            .interface_subclass = 0x01, // DFU
            .interface_protocol = proto,
        });
        var attrs: u8 = 0;
        if (self.cfg.can_download) attrs |= 0x01;
        if (self.cfg.can_upload) attrs |= 0x02;
        if (self.cfg.manifestation_tolerant) attrs |= 0x04;
        try w.writeDfuFunc(.{
            .attributes = attrs,
            .detach_timeout_ms = self.cfg.detach_timeout_ms,
            .transfer_size = self.cfg.transfer_size,
        });
    }

    fn enterError(self: *DfuDevice, st: DfuStatus) void {
        self.status = st;
        self.state = .dfu_error;
    }

    const vtable = dev_stack.ClassDriver.VTable{
        .onConfigure = vtOnConfigure,
        .onDeconfigure = vtOnDeconfigure,
        .onReset = vtOnReset,
        .onSetInterface = vtOnSetInterface,
        .onControlSetup = vtOnControlSetup,
        .onControlOutData = vtOnControlOutData,
        .onXferComplete = vtOnXferComplete,
    };

    fn fromCtx(ctx: *anyopaque) *DfuDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(_: *anyopaque, _: Dcd, _: u8) UsbError!void {}
    fn vtOnDeconfigure(_: *anyopaque, _: Dcd) void {}

    fn vtOnReset(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        // Per DFU 1.1: USB Reset while in appDETACH transitions to dfuIDLE!
        if (self.state == .app_detach or self.state == .dfu_manifest_wait_reset) {
            self.state = .dfu_idle;
            self.status = .ok;
            self.bytes_downloaded = 0;
            self.bytes_uploaded = 0;
        }
    }

    fn vtOnSetInterface(_: *anyopaque, _: Dcd, _: u8, _: u8) UsbError!bool {
        return false;
    }

    fn vtOnControlSetup(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        const self = fromCtx(ctx);
        if (setup.requestType() != .class or setup.recipient() != .interface) return .unhandled;
        if (setup.w_index != self.cfg.iface_num) return .unhandled;

        switch (setup.b_request) {
            DfuRequest.detach => {
                if (self.state != .app_idle) {
                    self.enterError(.err_stalledpkt);
                    return .stall;
                }
                self.state = .app_detach;
                self.flash.onDetach(setup.w_value);
                return .ack;
            },
            DfuRequest.dnload => {
                if (!self.cfg.can_download or setup.direction() != .out) {
                    self.enterError(.err_stalledpkt);
                    return .stall;
                }
                if (setup.w_length == 0) {
                    if (self.state != .dfu_dnload_idle) {
                        self.enterError(.err_notdone);
                        return .stall;
                    }
                    const res = self.flash.manifest(self.bytes_downloaded);
                    if (res != .ok) {
                        self.enterError(res);
                        return .stall;
                    }
                    self.manifest_ok = true;
                    self.state = .dfu_manifest_sync;
                    return .ack;
                }
                if (self.state != .dfu_idle and self.state != .dfu_dnload_idle) {
                    self.enterError(.err_stalledpkt);
                    return .stall;
                }
                if (setup.w_length > self.cfg.transfer_size) {
                    self.enterError(.err_address);
                    return .stall;
                }
                if (self.state == .dfu_idle) self.bytes_downloaded = 0;
                return .{ .recv_out = setup.w_length };
            },
            DfuRequest.upload => {
                if (!self.cfg.can_upload or setup.direction() != .in) {
                    self.enterError(.err_stalledpkt);
                    return .stall;
                }
                if (self.state != .dfu_idle and self.state != .dfu_upload_idle) {
                    self.enterError(.err_stalledpkt);
                    return .stall;
                }
                if (self.state == .dfu_idle) self.bytes_uploaded = 0;
                const req_len = @min(@as(usize, setup.w_length), @min(@as(usize, self.cfg.transfer_size), resp_buf.len));
                const block_off = std.math.mul(usize, setup.w_value, self.cfg.transfer_size) catch {
                    self.enterError(.err_address);
                    return .stall;
                };
                const read_n = @min(self.flash.readBlock(setup.w_value, block_off, resp_buf[0..req_len]), req_len);
                const end_off = std.math.add(usize, block_off, read_n) catch {
                    self.enterError(.err_address);
                    return .stall;
                };
                if (end_off > self.bytes_uploaded) {
                    self.bytes_uploaded = end_off;
                }
                self.state = if (read_n < req_len) .dfu_idle else .dfu_upload_idle;
                return .{ .send_in = resp_buf[0..read_n] };
            },
            DfuRequest.getstatus => {
                if (setup.direction() != .in or setup.w_length < 6 or resp_buf.len < 6) return .stall;
                // Advance synchronous transitions upon DFU_GETSTATUS per DFU 1.1 Figure A.1.
                switch (self.state) {
                    .dfu_dnload_sync => self.state = .dfu_dnload_idle,
                    .dfu_manifest_sync => {
                        self.state = if (self.cfg.manifestation_tolerant)
                            .dfu_idle
                        else
                            .dfu_manifest_wait_reset;
                    },
                    else => {},
                }
                resp_buf[0] = @backingInt(self.status);
                resp_buf[1] = @truncate(self.cfg.poll_timeout_ms);
                resp_buf[2] = @truncate(self.cfg.poll_timeout_ms >> 8);
                resp_buf[3] = @truncate(self.cfg.poll_timeout_ms >> 16);
                resp_buf[4] = @backingInt(self.state);
                resp_buf[5] = 0; // iString
                return .{ .send_in = resp_buf[0..6] };
            },
            DfuRequest.clrstatus => {
                if (self.state != .dfu_error) {
                    self.enterError(.err_stalledpkt);
                    return .stall;
                }
                self.status = .ok;
                self.state = .dfu_idle;
                return .ack;
            },
            DfuRequest.getstate => {
                if (setup.direction() != .in or setup.w_length < 1 or resp_buf.len < 1) return .stall;
                resp_buf[0] = @backingInt(self.state);
                return .{ .send_in = resp_buf[0..1] };
            },
            DfuRequest.abort => {
                switch (self.state) {
                    .dfu_idle, .dfu_dnload_sync, .dfu_dnload_idle, .dfu_manifest_sync, .dfu_upload_idle => {
                        self.state = .dfu_idle;
                        self.status = .ok;
                        self.bytes_downloaded = 0;
                        self.bytes_uploaded = 0;
                        return .ack;
                    },
                    else => {
                        self.enterError(.err_stalledpkt);
                        return .stall;
                    },
                }
            },
            else => {
                self.enterError(.err_stalledpkt);
                return .stall;
            },
        }
    }

    fn vtOnControlOutData(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        data: []const u8,
    ) dev_stack.ControlOutResult {
        const self = fromCtx(ctx);
        if (setup.b_request != DfuRequest.dnload) return .stall;
        const block_off = std.math.mul(usize, setup.w_value, self.cfg.transfer_size) catch {
            self.enterError(.err_address);
            return .stall;
        };
        const st = self.flash.writeBlock(setup.w_value, block_off, data);
        if (st != .ok) {
            self.enterError(st);
            return .stall;
        }
        const end_off = std.math.add(usize, block_off, data.len) catch {
            self.enterError(.err_address);
            return .stall;
        };
        if (end_off > self.bytes_downloaded) {
            self.bytes_downloaded = end_off;
        }
        self.state = .dfu_dnload_sync;
        return .ack;
    }

    fn vtOnXferComplete(_: *anyopaque, _: Dcd, _: ch9.EndpointAddr, _: ch9.XferStatus, _: usize) void {}
};

test {
    _ = device_dfu_tests;
}

const device_dfu_tests = struct {
    const usb = @import("../root.zig");
    const dfu = usb.device.dfu;
    const host_stack = usb.host.stack;
    const wire = usb.sim.wire_bus;

    fn dfuGetStatus(hstack: *host_stack.HostStack, addr: u7) !struct { status: dfu.DfuStatus, state: dfu.DfuState } {
        var buf: [6]u8 = undefined;
        const got = try hstack.hcd.controlIn(addr, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dfu.DfuRequest.getstatus,
            .w_value = 0,
            .w_index = 0,
            .w_length = 6,
        }, &buf);
        try std.testing.expectEqual(@as(usize, 6), got.len);
        return .{
            .status = @fromBackingInt(@intCast(got[0])),
            .state = @fromBackingInt(@intCast(got[4])),
        };
    }

    test "DFU 1.1: DETACH -> reset -> multi-block DNLOAD -> manifest -> UPLOAD -> error/CLRSTATUS -> ABORT" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var flash = dfu.MemoryFlash(512){};
        var dfu_dev = dfu.DfuDevice.init(.{
            .transfer_size = 64,
            .start_in_runtime_mode = true,
        }, flash.backend());

        var cfg_buf: [64]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try dfu_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2005 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(dfu_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        var enum_dev = try hstack.enumerateRoot();

        // Runtime appIDLE -> DFU_DETACH -> appDETACH.
        try std.testing.expectEqual(dfu.DfuState.app_idle, dfu_dev.state);
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.detach,
            .w_value = 100,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(dfu.DfuState.app_detach, dfu_dev.state);
        try std.testing.expectEqual(@as(u32, 1), flash.detach_count);

        // USB bus reset transitions appDETACH -> dfuIDLE.
        hstack.detachDevice(enum_dev.address);
        enum_dev = try hstack.enumerateRoot();
        try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);

        // Download 160-byte firmware image in 3 blocks (64 + 64 + 32).
        var fw_img: [160]u8 = undefined;
        for (&fw_img, 0..) |*b, i| b.* = @truncate((i * 13) +% 7);

        var block: u16 = 0;
        var off: usize = 0;
        while (off < fw_img.len) : (block += 1) {
            const chunk = @min(fw_img.len - off, 64);
            try hstack.hcd.controlOut(enum_dev.address, 64, .{
                .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
                .b_request = dfu.DfuRequest.dnload,
                .w_value = block,
                .w_index = 0,
                .w_length = @intCast(chunk),
            }, fw_img[off .. off + chunk]);
            const st = try dfuGetStatus(&hstack, enum_dev.address);
            try std.testing.expectEqual(dfu.DfuStatus.ok, st.status);
            try std.testing.expectEqual(dfu.DfuState.dfu_dnload_idle, st.state);
            off += chunk;
        }

        // Zero-length DNLOAD triggers manifest.
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.dnload,
            .w_value = block,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        const manifest_st = try dfuGetStatus(&hstack, enum_dev.address);
        try std.testing.expectEqual(dfu.DfuStatus.ok, manifest_st.status);
        try std.testing.expectEqual(dfu.DfuState.dfu_idle, manifest_st.state);
        try std.testing.expect(flash.manifested);
        try std.testing.expectEqual(@as(usize, 160), flash.written_len);

        // Upload back the entire firmware image and verify byte-for-byte.
        var readback: [160]u8 = @splat(0);
        var up_off: usize = 0;
        var up_blk: u16 = 0;
        while (up_off < readback.len) : (up_blk += 1) {
            var tmp: [64]u8 = undefined;
            const got = try hstack.hcd.controlIn(enum_dev.address, 64, .{
                .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
                .b_request = dfu.DfuRequest.upload,
                .w_value = up_blk,
                .w_index = 0,
                .w_length = 64,
            }, &tmp);
            @memcpy(readback[up_off .. up_off + got.len], got);
            up_off += got.len;
            if (got.len < 64) break;
        }
        try std.testing.expectEqualSlices(u8, &fw_img, &readback);
        try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);

        // Inject write error -> dfuERROR -> CLRSTATUS recovers to dfuIDLE.
        flash.inject_write_error = .err_write;
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.dnload,
            .w_value = 0,
            .w_index = 0,
            .w_length = 16,
        }, fw_img[0..16]));
        const err_st = try dfuGetStatus(&hstack, enum_dev.address);
        try std.testing.expectEqual(dfu.DfuStatus.err_write, err_st.status);
        try std.testing.expectEqual(dfu.DfuState.dfu_error, err_st.state);

        flash.inject_write_error = null;
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.clrstatus,
            .w_value = 0,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);

        // Mid-download DFU_ABORT resets cleanly to dfuIDLE.
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.dnload,
            .w_value = 0,
            .w_index = 0,
            .w_length = 16,
        }, fw_img[0..16]);
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.abort,
            .w_value = 0,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);
    }

    test "adversarial DFU: undersized resp_buf on GETSTATUS/GETSTATE stalls cleanly without OOB" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        var flash = dfu.MemoryFlash(256){};
        var dfu_dev = dfu.DfuDevice.init(.{}, flash.backend());
        const drv = dfu_dev.classDriver();

        var tiny_status: [5]u8 = undefined;
        const act1 = drv.vtable.onControlSetup(drv.ptr, node.dcd(), .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dfu.DfuRequest.getstatus,
            .w_value = 0,
            .w_index = 0,
            .w_length = 6,
        }, &tiny_status);
        try std.testing.expect(act1 == .stall);

        var empty_state: [0]u8 = .{};
        const act2 = drv.vtable.onControlSetup(drv.ptr, node.dcd(), .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dfu.DfuRequest.getstate,
            .w_value = 0,
            .w_index = 0,
            .w_length = 1,
        }, &empty_state);
        try std.testing.expect(act2 == .stall);
    }
};
