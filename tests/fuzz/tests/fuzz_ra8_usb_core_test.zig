// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `ra8_usb_core` (RA8FW-1713):
//! exercises Chapter 9 SETUP decoding, USB descriptor parsers/iterator,
//! MSC BOT CBW/CSW + SCSI command handling, CDC-ACM line coding/control,
//! HID class control/reports, and DFU download/manifest state transitions.

const std = @import("std");
const usb = @import("ra8_usb_core");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1024;
var s_in_buf: [max_input]u8 = undefined;

const FuzzDcd = struct {
    out_bufs: [16]?[]u8 = @splat(null),
    ep0_out: ?[]u8 = null,
    stalled: [16]bool = @splat(false),

    fn dcd(self: *FuzzDcd) usb.dcd.Dcd {
        return .{ .ptr = self, .vtable = &vtable };
    }

    fn fromCtx(ctx: *anyopaque) *FuzzDcd {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtInit(_: *anyopaque) usb.ch9.UsbError!void {}
    fn vtDeinit(_: *anyopaque) void {}
    fn vtAttach(_: *anyopaque, _: bool) usb.ch9.UsbError!void {}
    fn vtGetSpeed(_: *anyopaque) usb.ch9.Speed {
        return .full;
    }
    fn vtSetAddress(_: *anyopaque, _: u7) usb.ch9.UsbError!void {}
    fn vtConfigureEndpoint(_: *anyopaque, _: usb.ch9.EndpointConfig) usb.ch9.UsbError!void {}
    fn vtUnconfigureEndpoint(_: *anyopaque, _: usb.ch9.EndpointAddr) usb.ch9.UsbError!void {}
    fn vtStallEndpoint(ctx: *anyopaque, addr: usb.ch9.EndpointAddr) usb.ch9.UsbError!void {
        fromCtx(ctx).stalled[addr.num()] = true;
    }
    fn vtClearStall(ctx: *anyopaque, addr: usb.ch9.EndpointAddr) usb.ch9.UsbError!void {
        fromCtx(ctx).stalled[addr.num()] = false;
    }
    fn vtIsStalled(ctx: *anyopaque, addr: usb.ch9.EndpointAddr) bool {
        return fromCtx(ctx).stalled[addr.num()];
    }
    fn vtQueueIn(_: *anyopaque, _: usb.ch9.EndpointAddr, _: []const u8) usb.ch9.UsbError!void {}
    fn vtQueueOut(ctx: *anyopaque, addr: usb.ch9.EndpointAddr, buf: []u8) usb.ch9.UsbError!void {
        fromCtx(ctx).out_bufs[addr.num()] = buf;
    }
    fn vtEp0Send(_: *anyopaque, _: []const u8) usb.ch9.UsbError!void {}
    fn vtEp0Receive(ctx: *anyopaque, buf: []u8) usb.ch9.UsbError!void {
        fromCtx(ctx).ep0_out = buf;
    }
    fn vtEp0StatusAck(_: *anyopaque) usb.ch9.UsbError!void {}
    fn vtEp0Stall(_: *anyopaque) usb.ch9.UsbError!void {}
    fn vtRemoteWakeup(_: *anyopaque) usb.ch9.UsbError!void {}
    fn vtPollEvent(_: *anyopaque) ?usb.dcd.DcdEvent {
        return null;
    }

    const vtable = usb.dcd.Dcd.VTable{
        .init = vtInit,
        .deinit = vtDeinit,
        .attach = vtAttach,
        .getSpeed = vtGetSpeed,
        .setAddress = vtSetAddress,
        .configureEndpoint = vtConfigureEndpoint,
        .unconfigureEndpoint = vtUnconfigureEndpoint,
        .stallEndpoint = vtStallEndpoint,
        .clearStall = vtClearStall,
        .isStalled = vtIsStalled,
        .queueIn = vtQueueIn,
        .queueOut = vtQueueOut,
        .ep0Send = vtEp0Send,
        .ep0Receive = vtEp0Receive,
        .ep0StatusAck = vtEp0StatusAck,
        .ep0Stall = vtEp0Stall,
        .remoteWakeup = vtRemoteWakeup,
        .pollEvent = vtPollEvent,
    };
};

fn fuzzDescriptors(data: []const u8) void {
    _ = usb.descriptor.DeviceDesc.decode(data) catch {};
    _ = usb.descriptor.ConfigDesc.decode(data) catch {};
    _ = usb.descriptor.IadDesc.decode(data) catch {};
    _ = usb.descriptor.InterfaceDesc.decode(data) catch {};
    _ = usb.descriptor.EndpointDesc.decode(data) catch {};
    _ = usb.descriptor.HidDesc.decode(data) catch {};
    _ = usb.descriptor.DfuFuncDesc.decode(data) catch {};
    _ = usb.descriptor.CdcEcmFuncDesc.decode(data) catch {};
    _ = usb.descriptor.HubDesc.decode(data) catch {};
    _ = usb.device.msc_bot.Cbw.decode(data) catch {};
    _ = usb.device.msc_bot.Csw.decode(data) catch {};
    _ = usb.device.cdc_acm.LineCoding.decode(data) catch {};

    var ascii_out: [128]u8 = undefined;
    _ = usb.descriptor.decodeAsciiString(data, &ascii_out) catch {};
    _ = usb.descriptor.parseHexMac(data) catch {};

    var it = usb.descriptor.DescIter.init(data);
    var steps: usize = 0;
    while (steps < 64) : (steps += 1) {
        const item = (it.next() catch break) orelse break;
        std.mem.doNotOptimizeAway(item.bytes.len);
    }
}

fn deliverOutToEp(dcd: *FuzzDcd, stack: *usb.device.stack.DeviceStack, ep_num: u4, payload: []const u8) void {
    if (dcd.out_bufs[ep_num]) |dst| {
        const n = @min(dst.len, payload.len);
        @memcpy(dst[0..n], payload[0..n]);
        stack.handleEvent(.{ .xfer_complete = .{
            .ep_addr = usb.ch9.EndpointAddr.init(ep_num, .out),
            .status = .ok,
            .bytes_transferred = n,
        } }) catch {};
    }
}

fn fuzzDeviceStack(data: []const u8) void {
    if (data.len < 8) return;
    var fdcd = FuzzDcd{};
    var ram_disk = usb.device.msc_bot.RamDisk(8, 512){};
    var flash = usb.device.dfu.MemoryFlash(2048){};
    var msc = usb.device.msc_bot.MscBotDevice.init(.{ .iface_num = 0 }, ram_disk.blockDevice());
    var cdc = usb.device.cdc_acm.CdcAcmDevice.init(.{ .comm_iface = 1, .data_iface = 2, .ep_notif = usb.ch9.EndpointAddr.init(2, .in), .ep_in = usb.ch9.EndpointAddr.init(3, .in), .ep_out = usb.ch9.EndpointAddr.init(3, .out) });
    var hid = usb.device.hid.HidDevice.init(.{ .iface_num = 3, .ep_in = usb.ch9.EndpointAddr.init(4, .in), .report_desc = &usb.device.hid.boot_keyboard_report_desc });
    var dfu = usb.device.dfu.DfuDevice.init(.{ .iface_num = 4, .start_in_runtime_mode = false }, flash.backend());

    var cfg_buf: [256]u8 = undefined;
    var w = usb.descriptor.DescWriter.init(&cfg_buf);
    w.beginConfig(.{ .num_interfaces = 5 }) catch return;
    msc.writeDescriptors(&w) catch return;
    cdc.writeDescriptors(&w) catch return;
    hid.writeDescriptors(&w) catch return;
    dfu.writeDescriptors(&w) catch return;
    _ = w.endConfig() catch return;

    var stack = usb.device.stack.DeviceStack.init(fdcd.dcd(), .{
        .device_desc = .{ .vendor_id = 0x1209, .product_id = 0x0001 },
        .config_desc = w.written(),
        .strings = &.{ "RA8", "FuzzUSB", "0001" },
    });
    stack.registerClass(msc.classDriver()) catch return;
    stack.registerClass(cdc.classDriver()) catch return;
    stack.registerClass(hid.classDriver()) catch return;
    stack.registerClass(dfu.classDriver()) catch return;
    stack.start() catch return;
    stack.handleEvent(.{ .bus_reset = .full }) catch return;

    // Configure device (SET_CONFIGURATION = 1) so class endpoints are active.
    const set_cfg = usb.ch9.SetupPacket{
        .bm_request_type = 0x00,
        .b_request = @backingInt(usb.ch9.StandardRequest.set_configuration),
        .w_value = 1,
        .w_index = 0,
        .w_length = 0,
    };
    stack.handleEvent(.{ .setup = set_cfg }) catch {};

    const setup = usb.ch9.SetupPacket.decode(data[0..8]);
    stack.handleEvent(.{ .setup = setup }) catch {};
    const rest = data[8..];
    if (fdcd.ep0_out) |ep0| {
        const n = @min(ep0.len, rest.len);
        @memcpy(ep0[0..n], rest[0..n]);
        stack.handleEvent(.{ .xfer_complete = .{
            .ep_addr = usb.ch9.EndpointAddr.init(0, .out),
            .status = .ok,
            .bytes_transferred = n,
        } }) catch {};
    }
    deliverOutToEp(&fdcd, &stack, msc.cfg.ep_out.num(), rest);
    deliverOutToEp(&fdcd, &stack, cdc.cfg.ep_out.num(), rest);
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    fuzzDescriptors(data);
    fuzzDeviceStack(data);
}

// --- tests ---

test "ra8_usb_core corpus seeds replay safely across ch9, descriptors, and classes" {
    for (fuzz_corpus.ra8_usb_core) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x5553_4232_0000_1713);
    const rng = prng.random();
    var mut: [256]u8 = undefined;
    for (fuzz_corpus.ra8_usb_core) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: ra8_usb_core setup, descriptors, msc, cdc, hid, dfu" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.ra8_usb_core);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
