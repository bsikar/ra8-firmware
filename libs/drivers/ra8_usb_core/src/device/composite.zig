//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Composite USB Device descriptor builder & multi-interface/endpoint allocator
//! (RA8FW-1738). Automatically assigns contiguous interface numbers and
//! non-overlapping IN/OUT endpoint addresses across CDC-ACM, MSC, DFU, HID,
//! and UAC2 functions, emits IAD-aware Device & Configuration descriptors, and
//! validates descriptor tables against collisions. Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const cdc_acm = @import("cdc_acm.zig");
const msc_bot = @import("msc_bot.zig");
const dfu = @import("dfu.zig");
const hid = @import("hid.zig");
const uac2_audio = @import("uac2_audio.zig");

const UsbError = ch9.UsbError;

pub const FunctionKind = enum(u8) {
    cdc_acm,
    msc_bot,
    dfu,
    hid,
    uac2,
};

pub const FunctionSlot = struct {
    kind: FunctionKind,
    first_interface: u8,
    interface_count: u8,
    ep_in_mask: u16 = 0,
    ep_out_mask: u16 = 0,
};

pub const CompositeIdentity = struct {
    vendor_id: u16 = 0x045B,
    product_id: u16 = 0x2100,
    bcd_device: u16 = 0x0100,
    max_packet_size0: u8 = 64,
    configuration_value: u8 = 1,
    attributes: u8 = ch9.ConfigAttr.bus_powered,
    max_power_2ma: u8 = 100, // 200 mA
    i_manufacturer: u8 = 1,
    i_product: u8 = 2,
    i_serial_number: u8 = 3,
};

pub const CdcAcmOpts = struct {
    bulk_mps: u16 = 64,
    notif_mps: u16 = 16,
};

pub const MscOpts = struct {
    bulk_mps: u16 = 64,
    vendor_id_str: [8]u8 = "RA8     ".*,
    product_id_str: [16]u8 = "RA8 Composite   ".*,
    revision_str: [4]u8 = "0001".*,
};

pub const DfuOpts = struct {
    transfer_size: u16 = 64,
    detach_timeout_ms: u16 = 255,
    poll_timeout_ms: u24 = 5,
    manifestation_tolerant: bool = true,
    can_download: bool = true,
    can_upload: bool = true,
    start_in_runtime_mode: bool = true,
};

pub const HidOpts = struct {
    subclass: u8 = hid.HidSubclass.none,
    interface_protocol: u8 = hid.HidInterfaceProto.none,
    with_out_ep: bool = false,
    ep_mps: u16 = 64,
    interval_ms: u8 = 10,
    report_desc: []const u8 = &hid.boot_keyboard_report_desc,
};

pub const Uac2Opts = struct {
    enable_speaker: bool = true,
    enable_mic: bool = true,
    with_feedback: bool = true,
    high_speed: bool = false,
    iso_mps: u16 = 384,
    channels: u8 = 2,
    subslot_size: u8 = 2,
    bit_resolution: u8 = 16,
    default_sample_rate: u32 = 48000,
};

pub const ValidationSummary = struct {
    num_interfaces: u8,
    num_iads: u8,
    num_alt0_endpoints: u8,
    total_length: usize,
};

pub const CdcMscDfuLayout = struct {
    device_desc: desc.DeviceDesc,
    cdc_cfg: cdc_acm.CdcAcmConfig,
    msc_cfg: msc_bot.MscConfig,
    dfu_cfg: dfu.DfuConfig,
    builder: CompositeBuilder,
};

/// Zero-allocation composite USB descriptor & resource allocator.
pub const CompositeBuilder = struct {
    pub const max_functions: usize = 8;
    pub const max_interfaces: u8 = 16;

    identity: CompositeIdentity,
    next_iface: u8 = 0,
    /// Bitmasks for allocated endpoints (bit 0 = EP0 always reserved).
    used_ep_in: u16 = 0x0001,
    used_ep_out: u16 = 0x0001,
    uses_iad: bool = false,
    slots: [max_functions]FunctionSlot = undefined,
    slot_count: usize = 0,

    pub fn init(identity: CompositeIdentity) CompositeBuilder {
        return .{ .identity = identity };
    }

    pub fn interfaceCount(self: *const CompositeBuilder) u8 {
        return self.next_iface;
    }

    pub fn functions(self: *const CompositeBuilder) []const FunctionSlot {
        return self.slots[0..self.slot_count];
    }

    /// Look up which registered function owns `iface_num`.
    pub fn ownerOfInterface(self: *const CompositeBuilder, iface_num: u8) ?FunctionSlot {
        for (self.slots[0..self.slot_count]) |slot| {
            if (iface_num >= slot.first_interface and
                iface_num < slot.first_interface + slot.interface_count)
            {
                return slot;
            }
        }
        return null;
    }

    pub fn allocInterface(self: *CompositeBuilder) UsbError!u8 {
        if (self.next_iface >= max_interfaces) return error.NoResources;
        const id = self.next_iface;
        self.next_iface += 1;
        return id;
    }

    pub fn allocInEp(self: *CompositeBuilder) UsbError!ch9.EndpointAddr {
        var ep_num: u4 = 1;
        while (ep_num != 0) : (ep_num +%= 1) {
            const bit = @as(u16, 1) << ep_num;
            if ((self.used_ep_in & bit) == 0) {
                self.used_ep_in |= bit;
                return ch9.EndpointAddr.init(ep_num, .in);
            }
        }
        return error.NoResources;
    }

    pub fn allocOutEp(self: *CompositeBuilder) UsbError!ch9.EndpointAddr {
        var ep_num: u4 = 1;
        while (ep_num != 0) : (ep_num +%= 1) {
            const bit = @as(u16, 1) << ep_num;
            if ((self.used_ep_out & bit) == 0) {
                self.used_ep_out |= bit;
                return ch9.EndpointAddr.init(ep_num, .out);
            }
        }
        return error.NoResources;
    }

    /// Allocate a bidirectional endpoint pair (prefers matching IN/OUT endpoint number).
    pub fn allocEndpointPair(self: *CompositeBuilder) UsbError!struct {
        in: ch9.EndpointAddr,
        out: ch9.EndpointAddr,
    } {
        var ep_num: u4 = 1;
        while (ep_num != 0) : (ep_num +%= 1) {
            const bit = @as(u16, 1) << ep_num;
            if ((self.used_ep_in & bit) == 0 and (self.used_ep_out & bit) == 0) {
                self.used_ep_in |= bit;
                self.used_ep_out |= bit;
                return .{
                    .in = ch9.EndpointAddr.init(ep_num, .in),
                    .out = ch9.EndpointAddr.init(ep_num, .out),
                };
            }
        }
        // Fallback to separate IN and OUT numbers if no shared slot remains.
        const ep_in = try self.allocInEp();
        const ep_out = self.allocOutEp() catch |err| {
            self.used_ep_in &= ~(@as(u16, 1) << ep_in.num());
            return err;
        };
        return .{ .in = ep_in, .out = ep_out };
    }

    /// Reserve an explicit endpoint address, rejecting EP0 or duplicate collisions.
    pub fn reserveEndpoint(self: *CompositeBuilder, addr: ch9.EndpointAddr) UsbError!void {
        const ep_num = addr.num();
        if (ep_num == 0) return error.InvalidArg;
        const bit = @as(u16, 1) << ep_num;
        if (addr.isIn()) {
            if ((self.used_ep_in & bit) != 0) return error.NoResources;
            self.used_ep_in |= bit;
        } else {
            if ((self.used_ep_out & bit) != 0) return error.NoResources;
            self.used_ep_out |= bit;
        }
    }

    fn recordSlot(self: *CompositeBuilder, slot: FunctionSlot) UsbError!void {
        if (self.slot_count >= max_functions) return error.NoResources;
        self.slots[self.slot_count] = slot;
        self.slot_count += 1;
    }

    pub fn addCdcAcm(self: *CompositeBuilder, opts: CdcAcmOpts) UsbError!cdc_acm.CdcAcmConfig {
        if (self.slot_count >= max_functions or max_interfaces - self.next_iface < 2) {
            return error.NoResources;
        }
        const saved = self.*;
        errdefer self.* = saved;
        const comm_if = try self.allocInterface();
        const data_if = try self.allocInterface();
        const ep_notif = try self.allocInEp();
        const pair = try self.allocEndpointPair();
        self.uses_iad = true;
        try self.recordSlot(.{
            .kind = .cdc_acm,
            .first_interface = comm_if,
            .interface_count = 2,
            .ep_in_mask = (@as(u16, 1) << ep_notif.num()) | (@as(u16, 1) << pair.in.num()),
            .ep_out_mask = @as(u16, 1) << pair.out.num(),
        });
        return .{
            .comm_iface = comm_if,
            .data_iface = data_if,
            .ep_notif = ep_notif,
            .ep_in = pair.in,
            .ep_out = pair.out,
            .bulk_mps = opts.bulk_mps,
            .notif_mps = opts.notif_mps,
        };
    }

    pub fn addMsc(self: *CompositeBuilder, opts: MscOpts) UsbError!msc_bot.MscConfig {
        if (self.slot_count >= max_functions or max_interfaces - self.next_iface < 1) {
            return error.NoResources;
        }
        const saved = self.*;
        errdefer self.* = saved;
        const iface = try self.allocInterface();
        const pair = try self.allocEndpointPair();
        try self.recordSlot(.{
            .kind = .msc_bot,
            .first_interface = iface,
            .interface_count = 1,
            .ep_in_mask = @as(u16, 1) << pair.in.num(),
            .ep_out_mask = @as(u16, 1) << pair.out.num(),
        });
        return .{
            .iface_num = iface,
            .ep_in = pair.in,
            .ep_out = pair.out,
            .bulk_mps = opts.bulk_mps,
            .vendor_id_str = opts.vendor_id_str,
            .product_id_str = opts.product_id_str,
            .revision_str = opts.revision_str,
        };
    }

    pub fn addDfu(self: *CompositeBuilder, opts: DfuOpts) UsbError!dfu.DfuConfig {
        if (self.slot_count >= max_functions or max_interfaces - self.next_iface < 1) {
            return error.NoResources;
        }
        const saved = self.*;
        errdefer self.* = saved;
        const iface = try self.allocInterface();
        try self.recordSlot(.{
            .kind = .dfu,
            .first_interface = iface,
            .interface_count = 1,
        });
        return .{
            .iface_num = iface,
            .transfer_size = opts.transfer_size,
            .detach_timeout_ms = opts.detach_timeout_ms,
            .poll_timeout_ms = opts.poll_timeout_ms,
            .manifestation_tolerant = opts.manifestation_tolerant,
            .can_download = opts.can_download,
            .can_upload = opts.can_upload,
            .start_in_runtime_mode = opts.start_in_runtime_mode,
        };
    }

    pub fn addHid(self: *CompositeBuilder, opts: HidOpts) UsbError!hid.HidConfig {
        if (self.slot_count >= max_functions or max_interfaces - self.next_iface < 1) {
            return error.NoResources;
        }
        const saved = self.*;
        errdefer self.* = saved;
        const iface = try self.allocInterface();
        const ep_in = try self.allocInEp();
        const ep_out: ?ch9.EndpointAddr = if (opts.with_out_ep) try self.allocOutEp() else null;
        try self.recordSlot(.{
            .kind = .hid,
            .first_interface = iface,
            .interface_count = 1,
            .ep_in_mask = @as(u16, 1) << ep_in.num(),
            .ep_out_mask = if (ep_out) |eo| (@as(u16, 1) << eo.num()) else 0,
        });
        return .{
            .iface_num = iface,
            .subclass = opts.subclass,
            .interface_protocol = opts.interface_protocol,
            .ep_in = ep_in,
            .ep_out = ep_out,
            .ep_mps = opts.ep_mps,
            .interval_ms = opts.interval_ms,
            .report_desc = opts.report_desc,
        };
    }

    pub fn addUac2(self: *CompositeBuilder, opts: Uac2Opts) UsbError!uac2_audio.Uac2Config {
        const needed_ifaces: u8 = 1 + @as(u8, @intFromBool(opts.enable_speaker)) +
            @as(u8, @intFromBool(opts.enable_mic));
        if (self.slot_count >= max_functions or max_interfaces - self.next_iface < needed_ifaces) {
            return error.NoResources;
        }
        const saved = self.*;
        errdefer self.* = saved;
        const ac_if = try self.allocInterface();
        const spk_if = if (opts.enable_speaker) try self.allocInterface() else 0;
        const mic_if = if (opts.enable_mic) try self.allocInterface() else 0;

        var ep_in_mask: u16 = 0;
        var ep_out_mask: u16 = 0;
        const ep_out = if (opts.enable_speaker) try self.allocOutEp() else ch9.EndpointAddr.init(2, .out);
        if (opts.enable_speaker) ep_out_mask |= @as(u16, 1) << ep_out.num();

        const ep_fb: ?ch9.EndpointAddr = if (opts.enable_speaker and opts.with_feedback) blk: {
            const ep = try self.allocInEp();
            ep_in_mask |= @as(u16, 1) << ep.num();
            break :blk ep;
        } else null;

        const ep_in = if (opts.enable_mic) blk: {
            const ep = try self.allocInEp();
            ep_in_mask |= @as(u16, 1) << ep.num();
            break :blk ep;
        } else ch9.EndpointAddr.init(1, .in);

        self.uses_iad = true;
        try self.recordSlot(.{
            .kind = .uac2,
            .first_interface = ac_if,
            .interface_count = needed_ifaces,
            .ep_in_mask = ep_in_mask,
            .ep_out_mask = ep_out_mask,
        });
        return .{
            .ac_iface = ac_if,
            .as_out_iface = spk_if,
            .as_in_iface = mic_if,
            .enable_speaker = opts.enable_speaker,
            .enable_mic = opts.enable_mic,
            .ep_iso_out = ep_out,
            .ep_fb_in = ep_fb,
            .ep_iso_in = ep_in,
            .high_speed = opts.high_speed,
            .iso_mps = opts.iso_mps,
            .channels = opts.channels,
            .subslot_size = opts.subslot_size,
            .bit_resolution = opts.bit_resolution,
            .default_sample_rate = opts.default_sample_rate,
        };
    }

    /// Build the standard Device Descriptor with IAD triplet (`0xEF/0x02/0x01`)
    /// when any added function uses an IAD, or per-interface (`0x00/0x00/0x00`) otherwise.
    pub fn buildDeviceDesc(self: *const CompositeBuilder) desc.DeviceDesc {
        return .{
            .device_class = if (self.uses_iad) ch9.ClassCode.misc else ch9.ClassCode.per_interface,
            .device_subclass = if (self.uses_iad) 0x02 else 0x00,
            .device_protocol = if (self.uses_iad) 0x01 else 0x00,
            .max_packet_size0 = self.identity.max_packet_size0,
            .vendor_id = self.identity.vendor_id,
            .product_id = self.identity.product_id,
            .bcd_device = self.identity.bcd_device,
            .i_manufacturer = self.identity.i_manufacturer,
            .i_product = self.identity.i_product,
            .i_serial_number = self.identity.i_serial_number,
            .num_configurations = 1,
        };
    }

    /// Emit the Configuration Descriptor header matching all allocated functions.
    pub fn beginConfig(self: *const CompositeBuilder, w: *desc.DescWriter) UsbError!void {
        if (self.next_iface == 0) return error.InvalidState;
        try w.beginConfig(.{
            .num_interfaces = self.next_iface,
            .configuration_value = self.identity.configuration_value,
            .attributes = self.identity.attributes,
            .max_power_2ma = self.identity.max_power_2ma,
        });
    }

    /// Convenience preset allocating a CDC-ACM + MSC-BOT + DFU 1.1 composite layout.
    pub fn initCdcMscDfu(
        identity: CompositeIdentity,
        cdc_opts: CdcAcmOpts,
        msc_opts: MscOpts,
        dfu_opts: DfuOpts,
    ) UsbError!CdcMscDfuLayout {
        var b = CompositeBuilder.init(identity);
        const cdc_cfg = try b.addCdcAcm(cdc_opts);
        const msc_cfg = try b.addMsc(msc_opts);
        const dfu_cfg = try b.addDfu(dfu_opts);
        return .{
            .device_desc = b.buildDeviceDesc(),
            .cdc_cfg = cdc_cfg,
            .msc_cfg = msc_cfg,
            .dfu_cfg = dfu_cfg,
            .builder = b,
        };
    }

    /// Validate a serialized composite configuration descriptor for structural
    /// integrity, IAD bounds, unique alt-0 interfaces, and zero endpoint collisions.
    pub fn validateConfig(config_bytes: []const u8) UsbError!ValidationSummary {
        var iter = desc.DescIter.init(config_bytes);
        const first = (try iter.next()) orelse return error.InvalidDescriptor;
        const cfg = try desc.ConfigDesc.decode(first.bytes);
        if (cfg.total_length != config_bytes.len) return error.InvalidDescriptor;

        var seen_ifaces: u16 = 0;
        var seen_ep_in: u16 = 0;
        var seen_ep_out: u16 = 0;
        var current_alt: u8 = 0;
        var num_iads: u8 = 0;
        var num_alt0_eps: u8 = 0;

        while (try iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface_association => {
                    const iad = try desc.IadDesc.decode(raw.bytes);
                    if (iad.interface_count == 0 or
                        @as(u16, iad.first_interface) + iad.interface_count > cfg.num_interfaces)
                    {
                        return error.InvalidDescriptor;
                    }
                    num_iads += 1;
                },
                .interface => {
                    const iface = try desc.InterfaceDesc.decode(raw.bytes);
                    if (iface.interface_number >= cfg.num_interfaces or iface.interface_number >= 16) {
                        return error.InvalidDescriptor;
                    }
                    current_alt = iface.alternate_setting;
                    if (current_alt == 0) {
                        const bit = @as(u16, 1) << @intCast(iface.interface_number);
                        if ((seen_ifaces & bit) != 0) return error.InvalidDescriptor;
                        seen_ifaces |= bit;
                    }
                },
                .endpoint => {
                    const ep = try desc.EndpointDesc.decode(raw.bytes);
                    const ep_num = ep.address.num();
                    if (ep_num == 0) return error.InvalidDescriptor;
                    if (current_alt == 0) {
                        const bit = @as(u16, 1) << ep_num;
                        if (ep.address.isIn()) {
                            if ((seen_ep_in & bit) != 0) return error.InvalidDescriptor;
                            seen_ep_in |= bit;
                        } else {
                            if ((seen_ep_out & bit) != 0) return error.InvalidDescriptor;
                            seen_ep_out |= bit;
                        }
                        num_alt0_eps += 1;
                    }
                },
                else => {},
            }
        }

        const expected_mask: u16 = if (cfg.num_interfaces >= 16)
            0xFFFF
        else
            (@as(u16, 1) << @intCast(cfg.num_interfaces)) - 1;
        if (seen_ifaces != expected_mask) return error.InvalidDescriptor;

        return .{
            .num_interfaces = cfg.num_interfaces,
            .num_iads = num_iads,
            .num_alt0_endpoints = num_alt0_eps,
            .total_length = config_bytes.len,
        };
    }
};

test {
    _ = composite_and_edge_tests;
}

const composite_and_edge_tests = struct {
    const usb = @import("../root.zig");
    const dev_stack = usb.device.stack;
    const cdc = usb.device.cdc_acm;
    const dev_hid = usb.device.hid;
    const host_stack = usb.host.stack;
    const host_hid = usb.host.hid;
    const host_hub = usb.host.hub;
    const wire = usb.sim.wire_bus;
    const vhub = usb.sim.virtual_hub;

    test "Composite CDC-ACM + HID device shares one DeviceStack cleanly" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var cdc_dev = cdc.CdcAcmDevice.init(.{
            .comm_iface = 0,
            .data_iface = 1,
            .ep_notif = ch9.EndpointAddr.init(1, .in),
            .ep_in = ch9.EndpointAddr.init(2, .in),
            .ep_out = ch9.EndpointAddr.init(2, .out),
        });
        var hid_dev = dev_hid.HidDevice.init(.{
            .iface_num = 2,
            .ep_in = ch9.EndpointAddr.init(3, .in),
            .report_desc = &dev_hid.boot_keyboard_report_desc,
        });

        var cfg_buf: [256]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 3, .configuration_value = 1 });
        try cdc_dev.writeDescriptors(&w);
        try hid_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
                .vendor_id = 0x045B,
                .product_id = 0x20FF,
            },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.registerClass(hid_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const enum_dev = try hstack.enumerateRoot();
        try std.testing.expect(cdc_dev.configured and hid_dev.configured);

        // Exercise CDC bulk OUT and HID interrupt IN concurrently on the same composite device.
        const cdc_out = try hstack.hcd.openPipe(.{
            .dev_addr = enum_dev.address,
            .ep_addr = cdc_dev.cfg.ep_out,
            .xfer_type = .bulk,
            .max_packet_size = 64,
        });
        _ = try hstack.hcd.bulkOut(cdc_out, "composite");
        var rx: [16]u8 = undefined;
        const rn = cdc_dev.read(node.dcd(), &rx);
        try std.testing.expectEqualStrings("composite", rx[0..rn]);

        var hhid = try host_hid.HostHid.attach(&hstack, enum_dev);
        defer hhid.detach(&hstack);
        try std.testing.expectEqual(@as(u8, 2), hhid.iface_num);
        const kbd = [_]u8{ 0, 0, 0x05, 0, 0, 0, 0, 0 };
        try hid_dev.sendInputReport(node.dcd(), &kbd);
        var hr: [8]u8 = undefined;
        const hn = try hhid.pollInputReport(&hstack, &hr);
        try std.testing.expectEqualSlices(u8, &kbd, hr[0..hn]);

        // Endpoint halt SET_FEATURE -> GET_STATUS(endpoint) reports bit 0 -> CLEAR_FEATURE clears it.
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
            .w_index = cdc_dev.cfg.ep_in.raw,
            .w_length = 0,
        }, &.{});
        var ep_st: [2]u8 = undefined;
        _ = try hstack.hcd.controlIn(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = cdc_dev.cfg.ep_in.raw,
            .w_length = 2,
        }, &ep_st);
        try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, &ep_st, .little));
        try hstack.clearEndpointHalt(enum_dev.address, cdc_dev.cfg.ep_in);
        _ = try hstack.hcd.controlIn(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = cdc_dev.cfg.ep_in.raw,
            .w_length = 2,
        }, &ep_st);
        try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, &ep_st, .little));

        // Invalid configuration value stalls EP0; Suspend/Resume preserves configured state.
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_configuration),
            .w_value = 9,
            .w_index = 0,
            .w_length = 0,
        }, &.{}));

        try dstack.handleEvent(.suspend_bus);
        try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
        try dstack.handleEvent(.resume_bus);
        try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);
        try dstack.handleEvent(.{ .vbus_change = false });
        try std.testing.expectEqual(ch9.DeviceState.detached, dstack.state);
        try std.testing.expect(!cdc_dev.configured);
    }

    test "HostStack.detachDevice recursively removes downstream Hub children" {
        var bus = wire.WireBus.init();
        const root_node = bus.rootNode();
        var hub_dev = vhub.VirtualHubDevice.init(&bus, 2);
        var hub_cfg: [64]u8 = undefined;
        var hw = desc.DescWriter.init(&hub_cfg);
        try hw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hub_dev.writeDescriptors(&hw);
        _ = try hw.endConfig();
        var hub_stack = dev_stack.DeviceStack.init(root_node.dcd(), .{
            .device_desc = .{ .device_class = ch9.ClassCode.hub, .vendor_id = 0x045B, .product_id = 9 },
            .config_desc = hw.written(),
        });
        root_node.bindStack(&hub_stack);
        try hub_stack.registerClass(hub_dev.classDriver());
        try hub_stack.start();

        const p1 = try bus.downstreamNode(1);
        var hid_dev = dev_hid.HidDevice.init(.{});
        var hid_cfg: [64]u8 = undefined;
        var iw = desc.DescWriter.init(&hid_cfg);
        try iw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try hid_dev.writeDescriptors(&iw);
        _ = try iw.endConfig();
        var hid_stack = dev_stack.DeviceStack.init(p1.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2020 },
            .config_desc = iw.written(),
        });
        p1.bindStack(&hid_stack);
        try hid_stack.registerClass(hid_dev.classDriver());
        try hid_stack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const hub_enum = try hstack.enumerateRoot();
        var hhub = try host_hub.HostHub.attach(&hstack, hub_enum);
        try hhub.powerAllPorts(&hstack);
        _ = try hhub.scanAllPorts(&hstack);
        try std.testing.expectEqual(@as(usize, 2), hstack.activeDeviceCount());

        // Detaching the parent Hub recursively removes both Hub and its downstream child!
        hstack.detachDevice(hub_enum.address);
        try std.testing.expectEqual(@as(usize, 0), hstack.activeDeviceCount());
    }

    test "adversarial HostHid report descriptor overflow and USB/IP CmdSubmit bounds" {
        // 1. HID report_size * report_count u32 overflow returns InvalidDescriptor cleanly (no panic).
        const overflow_mul = [_]u8{
            0x77, 0x00, 0x00, 0x01, 0x00, // REPORT_SIZE = 0x00010000
            0x97, 0x00, 0x00, 0x01, 0x00, // REPORT_COUNT = 0x00010000
            0x81, 0x02, // INPUT (Main)
        };
        try std.testing.expectError(error.InvalidDescriptor, host_hid.parseReportDescriptor(&overflow_mul));

        // Cumulative input_bits u32 overflow returns InvalidDescriptor cleanly.
        const overflow_add = [_]u8{
            0x77, 0x00, 0x00, 0x00, 0x80, // REPORT_SIZE = 0x80000000
            0x95, 0x01, // REPORT_COUNT = 1
            0x81, 0x02, // INPUT #1
            0x81, 0x02, // INPUT #2 -> overflows u32
        };
        try std.testing.expectError(error.InvalidDescriptor, host_hid.parseReportDescriptor(&overflow_add));

        // 2. USB/IP VirtualUsbipServer rejects invalid ep/direction, huge IN length, and truncated OUT payload.
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        var cdc_dev = cdc.CdcAcmDevice.init(.{});
        var cfg_buf: [128]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
        try cdc_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x1209, .product_id = 0x4553 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const enum_dev = try hstack.enumerateRoot();
        var srv = usb.sim.usbip.VirtualUsbipServer.init(&hstack, enum_dev.address, "1-1");
        srv.imported = true;

        var cmd_raw: [48]u8 = @splat(0);
        var out_buf: [64]u8 = undefined;

        // Invalid ep=16 -> ProtocolError.
        const bad_ep = usb.sim.usbip.CmdSubmit{ .seqnum = 1, .direction = 1, .ep = 16, .transfer_buffer_length = 4 };
        _ = try bad_ep.encode(&cmd_raw);
        try std.testing.expectError(error.ProtocolError, srv.handleCmdSubmit(&cmd_raw, .bulk, &out_buf));

        // Huge IN transfer_buffer_length=0xFFFF_FFFF -> BufferTooSmall (no usize overflow).
        const huge_in = usb.sim.usbip.CmdSubmit{ .seqnum = 2, .direction = 1, .ep = 0, .transfer_buffer_length = 0xFFFF_FFFF };
        _ = try huge_in.encode(&cmd_raw);
        try std.testing.expectError(error.BufferTooSmall, srv.handleCmdSubmit(&cmd_raw, .control, &out_buf));

        // Truncated OUT payload (claims 16 bytes, packet has 0 payload bytes) -> ProtocolError.
        const trunc_out = usb.sim.usbip.CmdSubmit{ .seqnum = 3, .direction = 0, .ep = 0, .transfer_buffer_length = 16 };
        _ = try trunc_out.encode(&cmd_raw);
        try std.testing.expectError(error.ProtocolError, srv.handleCmdSubmit(&cmd_raw, .control, &out_buf));
    }
};

test {
    _ = composite_cdc_msc_dfu_tests;
}

const composite_cdc_msc_dfu_tests = struct {
    const usb = @import("../root.zig");
    const dev_stack = usb.device.stack;
    const composite = usb.device.composite;
    const cdc = usb.device.cdc_acm;
    const msc = usb.device.msc_bot;
    const host_stack = usb.host.stack;
    const host_msc = usb.host.msc;
    const wire = usb.sim.wire_bus;

    test "CompositeBuilder CDC-ACM + MSC + DFU descriptor validation and collision detection" {
        const layout = try composite.CompositeBuilder.initCdcMscDfu(
            .{ .vendor_id = 0x045B, .product_id = 0x2105 },
            .{},
            .{},
            .{ .start_in_runtime_mode = false },
        );

        // Device descriptor uses IAD composite triplet (0xEF/0x02/0x01).
        try std.testing.expectEqual(ch9.ClassCode.misc, layout.device_desc.device_class);
        try std.testing.expectEqual(@as(u8, 0x02), layout.device_desc.device_subclass);
        try std.testing.expectEqual(@as(u8, 0x01), layout.device_desc.device_protocol);

        // 4 contiguous interfaces: CDC (0,1), MSC (2), DFU (3).
        try std.testing.expectEqual(@as(u8, 4), layout.builder.interfaceCount());
        try std.testing.expectEqual(@as(u8, 0), layout.cdc_cfg.comm_iface);
        try std.testing.expectEqual(@as(u8, 1), layout.cdc_cfg.data_iface);
        try std.testing.expectEqual(@as(u8, 2), layout.msc_cfg.iface_num);
        try std.testing.expectEqual(@as(u8, 3), layout.dfu_cfg.iface_num);

        // Distinct non-overlapping endpoint allocations.
        try std.testing.expect(layout.cdc_cfg.ep_notif.raw != layout.cdc_cfg.ep_in.raw);
        try std.testing.expect(layout.cdc_cfg.ep_in.raw != layout.msc_cfg.ep_in.raw);
        try std.testing.expect(layout.cdc_cfg.ep_out.raw != layout.msc_cfg.ep_out.raw);

        // Interface owner lookup matches every function.
        try std.testing.expectEqual(composite.FunctionKind.cdc_acm, layout.builder.ownerOfInterface(0).?.kind);
        try std.testing.expectEqual(composite.FunctionKind.cdc_acm, layout.builder.ownerOfInterface(1).?.kind);
        try std.testing.expectEqual(composite.FunctionKind.msc_bot, layout.builder.ownerOfInterface(2).?.kind);
        try std.testing.expectEqual(composite.FunctionKind.dfu, layout.builder.ownerOfInterface(3).?.kind);
        try std.testing.expect(layout.builder.ownerOfInterface(4) == null);

        // Explicit endpoint reservation catches duplicate collision & EP0.
        var b = layout.builder;
        try std.testing.expectError(error.InvalidArg, b.reserveEndpoint(ch9.EndpointAddr.init(0, .in)));
        try std.testing.expectError(error.NoResources, b.reserveEndpoint(layout.cdc_cfg.ep_in));
        try std.testing.expectError(error.NoResources, b.reserveEndpoint(layout.msc_cfg.ep_out));
    }

    test "Composite CDC-ACM + MSC-BOT + DFU 1.1 concurrent multi-interface routing over WireBus" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        const layout = try composite.CompositeBuilder.initCdcMscDfu(
            .{ .vendor_id = 0x045B, .product_id = 0x2106 },
            .{},
            .{},
            .{ .start_in_runtime_mode = false },
        );

        var cdc_dev = cdc.CdcAcmDevice.init(layout.cdc_cfg);
        var disk = msc.RamDisk(8, 512){};
        var msc_dev = msc.MscBotDevice.init(layout.msc_cfg, disk.blockDevice());
        var flash = dfu.MemoryFlash(512){};
        var dfu_dev = dfu.DfuDevice.init(layout.dfu_cfg, flash.backend());

        var cfg_buf: [384]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try layout.builder.beginConfig(&w);
        try cdc_dev.writeDescriptors(&w);
        try msc_dev.writeDescriptors(&w);
        try dfu_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        const summary = try composite.CompositeBuilder.validateConfig(w.written());
        try std.testing.expectEqual(@as(u8, 4), summary.num_interfaces);
        try std.testing.expectEqual(@as(u8, 1), summary.num_iads);
        try std.testing.expectEqual(@as(u8, 5), summary.num_alt0_endpoints);

        const strings = [_][]const u8{ "RA8 Labs", "RA8 CDC+MSC+DFU", "COMP-001" };
        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = layout.device_desc,
            .config_desc = w.written(),
            .strings = &strings,
        });
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.registerClass(msc_dev.classDriver());
        try dstack.registerClass(dfu_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();
        try std.testing.expectEqual(@as(u8, 4), dev.config_desc.num_interfaces);
        try std.testing.expect(cdc_dev.configured and msc_dev.configured);

        // 1. CDC-ACM control (iface 0) + bulk data streaming (data iface 1).
        try hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = cdc.CdcRequest.set_control_line_state,
            .w_value = 0x0003,
            .w_index = layout.cdc_cfg.comm_iface,
            .w_length = 0,
        }, &.{});
        try std.testing.expect(cdc_dev.line_state.dtr and cdc_dev.line_state.rts);

        const cdc_out = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .ep_addr = layout.cdc_cfg.ep_out,
            .xfer_type = .bulk,
            .max_packet_size = 64,
        });
        const cdc_in = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .ep_addr = layout.cdc_cfg.ep_in,
            .xfer_type = .bulk,
            .max_packet_size = 64,
        });
        _ = try hstack.hcd.bulkOut(cdc_out, "hello-composite");
        var cdc_rx: [32]u8 = undefined;
        const rn = cdc_dev.read(node.dcd(), &cdc_rx);
        try std.testing.expectEqualStrings("hello-composite", cdc_rx[0..rn]);
        _ = try cdc_dev.write(node.dcd(), "ack-cdc");
        var host_cdc: [32]u8 = undefined;
        const hcn = try hstack.hcd.bulkIn(cdc_in, &host_cdc);
        try std.testing.expectEqualStrings("ack-cdc", host_cdc[0..hcn]);

        // 2. MSC-BOT (iface 2) block read/write via HostMsc simultaneously.
        var hmsc = try host_msc.HostMsc.attach(&hstack, dev);
        defer hmsc.detach(&hstack);
        try std.testing.expectEqual(layout.msc_cfg.iface_num, hmsc.iface_num);

        var sector_tx: [512]u8 = @splat(0x3C);
        sector_tx[0] = 0xDE;
        sector_tx[511] = 0xAD;
        try hmsc.write10(&hstack, 0, 2, 1, &sector_tx);
        var sector_rx: [512]u8 = @splat(0);
        try hmsc.read10(&hstack, 0, 2, 1, &sector_rx);
        try std.testing.expectEqualSlices(u8, &sector_tx, &sector_rx);

        // 3. DFU 1.1 (iface 3) firmware download, manifest, and upload readback.
        const fw = "RA8-COMPOSITE-DFU-PAYLOAD-1234567890";
        try hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.dnload,
            .w_value = 0,
            .w_index = layout.dfu_cfg.iface_num,
            .w_length = fw.len,
        }, fw);
        var dfu_st: [6]u8 = undefined;
        _ = try hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dfu.DfuRequest.getstatus,
            .w_value = 0,
            .w_index = layout.dfu_cfg.iface_num,
            .w_length = 6,
        }, &dfu_st);
        try std.testing.expectEqual(@as(u8, @backingInt(dfu.DfuState.dfu_dnload_idle)), dfu_st[4]);

        // ZLP manifest.
        try hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.dnload,
            .w_value = 1,
            .w_index = layout.dfu_cfg.iface_num,
            .w_length = 0,
        }, &.{});
        _ = try hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dfu.DfuRequest.getstatus,
            .w_value = 0,
            .w_index = layout.dfu_cfg.iface_num,
            .w_length = 6,
        }, &dfu_st);
        try std.testing.expect(flash.manifested);
        try std.testing.expectEqual(@as(usize, fw.len), flash.written_len);

        var up_buf: [64]u8 = undefined;
        const up_got = try hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dfu.DfuRequest.upload,
            .w_value = 0,
            .w_index = layout.dfu_cfg.iface_num,
            .w_length = 64,
        }, &up_buf);
        try std.testing.expectEqualStrings(fw, up_got);

        // 4. Cross-interface isolation: CDC request sent to MSC iface stalls; MSC endpoint halt does not affect CDC!
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = cdc.CdcRequest.set_control_line_state,
            .w_value = 0x0001,
            .w_index = layout.msc_cfg.iface_num,
            .w_length = 0,
        }, &.{}));

        try hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
            .w_index = layout.msc_cfg.ep_out.raw,
            .w_length = 0,
        }, &.{});
        _ = try hstack.hcd.bulkOut(cdc_out, "still-works");
        const rn2 = cdc_dev.read(node.dcd(), &cdc_rx);
        try std.testing.expectEqualStrings("still-works", cdc_rx[0..rn2]);
    }

    test "CompositeBuilder rolls back interface and endpoint state on allocation failure" {
        var b = composite.CompositeBuilder.init(.{ .vendor_id = 0x045B, .product_id = 0x2199 });
        // Exhaust all IN endpoints 1..15 so addCdcAcm fails mid-allocation after claiming interfaces.
        var ep: u4 = 1;
        while (true) : (ep += 1) {
            try b.reserveEndpoint(ch9.EndpointAddr.init(ep, .in));
            if (ep == 15) break;
        }
        const before_iface = b.next_iface;
        const before_in = b.used_ep_in;
        const before_out = b.used_ep_out;
        const before_slots = b.slot_count;
        const before_iad = b.uses_iad;

        try std.testing.expectError(error.NoResources, b.addCdcAcm(.{}));
        try std.testing.expectEqual(before_iface, b.next_iface);
        try std.testing.expectEqual(before_in, b.used_ep_in);
        try std.testing.expectEqual(before_out, b.used_ep_out);
        try std.testing.expectEqual(before_slots, b.slot_count);
        try std.testing.expectEqual(before_iad, b.uses_iad);
    }
};
