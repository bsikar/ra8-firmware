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
