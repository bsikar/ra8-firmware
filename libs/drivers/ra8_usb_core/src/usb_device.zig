//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig USB device stack (`usb_device`): framework storage,
//! class registration, Chapter 9 EP0 control dispatch, configuration
//! activation/teardown, and endpoint transfer forwarding via `usb_types.Dcd`.

const std = @import("std");
const req_get_status: u8 = 0;
const req_clear_feature: u8 = 1;
const req_set_feature: u8 = 3;
const req_set_address: u8 = 5;
const req_get_descriptor: u8 = 6;
const req_get_configuration: u8 = 8;
const req_set_configuration: u8 = 9;
const req_get_interface: u8 = 10;
const req_set_interface: u8 = 11;
const t = @import("usb_types");
const sys = @import("usb_system.zig");

const desc_device: u8 = 0x01;
const desc_config: u8 = 0x02;
const desc_string: u8 = 0x03;
const desc_interface: u8 = 0x04;
const desc_endpoint: u8 = 0x05;
const desc_qualifier: u8 = 0x06;
const desc_other_speed: u8 = 0x07;

fn le16(p: []const u8) u16 {
    return std.mem.readInt(u16, p[0..2], .little);
}

fn activeFramework(slave: *t.DeviceSystem) ?[]const u8 {
    if (slave.device_framework) |p| {
        if (slave.device_framework_len > 0) {
            return p[0..slave.device_framework_len];
        }
    }
    if (slave.device_framework_fs) |p| {
        if (slave.device_framework_fs_len > 0) {
            return p[0..slave.device_framework_fs_len];
        }
    }
    if (slave.device_framework_hs) |p| {
        if (slave.device_framework_hs_len > 0) {
            return p[0..slave.device_framework_hs_len];
        }
    }
    return null;
}

fn findDescriptor(fw: []const u8, desc_type: u8, want_index: u8) ?[]const u8 {
    var pos: usize = 0;
    var seen: u8 = 0;
    while (fw.len - pos >= 2) {
        const len = fw[pos];
        if (len < 2 or len > fw.len - pos) break;
        const kind = fw[pos + 1];
        if (kind == desc_type) {
            if (desc_type == desc_config or desc_type == desc_other_speed) {
                if (fw.len - pos < 4) break;
                const total = @as(usize, le16(fw[pos + 2 ..]));
                if (total < 4) break;
                const span = @min(total, fw.len - pos);
                if (seen == want_index) return fw[pos .. pos + span];
                seen +%= 1;
                pos += span;
                continue;
            }
            if (seen == want_index) return fw[pos .. pos + len];
            seen +%= 1;
        }
        pos += len;
    }
    return null;
}

fn findConfigByValue(fw: []const u8, cfg_val: u8) ?[]const u8 {
    var pos: usize = 0;
    while (fw.len - pos >= 2) {
        const len = fw[pos];
        if (len < 2 or len > fw.len - pos) break;
        if (fw[pos + 1] == desc_config and pos + 6 <= fw.len) {
            const raw_total = @as(usize, le16(fw[pos + 2 ..]));
            if (raw_total < 4) break;
            const total = @min(raw_total, fw.len - pos);
            if (fw[pos + 5] == cfg_val) return fw[pos .. pos + total];
            pos += total;
            continue;
        }
        pos += len;
    }
    return findDescriptor(fw, desc_config, 0);
}

fn buildStringDescriptor(slave: *t.DeviceSystem, str_index: u8, out: []u8) ?usize {
    if (str_index == 0) {
        const lang = slave.language_id_framework orelse return null;
        if (slave.language_id_framework_len < 2 or out.len < 4) return null;
        out[0] = 4;
        out[1] = desc_string;
        out[2] = lang[0];
        out[3] = lang[1];
        return 4;
    }
    const fw_ptr = slave.string_framework orelse return null;
    const fw = fw_ptr[0..slave.string_framework_len];
    var pos: usize = 0;
    while (fw.len - pos >= 4) {
        const idx = fw[pos + 2];
        const text_len: usize = fw[pos + 3];
        if (text_len > fw.len - (pos + 4)) break;
        if (idx == str_index) {
            const desc_len: usize = @min(2 + text_len * 2, @min(out.len, 254) & ~@as(usize, 1));
            if (desc_len < 2) return null;
            out[0] = @truncate(desc_len);
            out[1] = desc_string;
            var j: usize = 0;
            while (2 + j * 2 + 1 < desc_len and j < text_len) : (j += 1) {
                out[2 + j * 2] = fw[pos + 4 + j];
                out[2 + j * 2 + 1] = 0;
            }
            return desc_len;
        }
        pos += 4 + text_len;
    }
    return null;
}

fn findClass(slave: *t.DeviceSystem, cfg_val: u8, iface_num: u8) ?*t.Class {
    const arr = slave.class_array orelse return null;
    var i: usize = 0;
    while (i < slave.max_class) : (i += 1) {
        if (arr[i].status != 0 and
            arr[i].configuration_number == cfg_val and
            arr[i].interface_number == iface_num)
        {
            return &arr[i];
        }
    }
    i = 0;
    while (i < slave.max_class) : (i += 1) {
        if (arr[i].status != 0) return &arr[i];
    }
    return null;
}

fn teardownConfiguration(slave: *t.DeviceSystem) void {
    const dev = &slave.device;
    const dcd = &slave.dcd;
    var iface_opt = dev.first_interface;
    while (iface_opt) |iface| {
        if (iface.class) |cls| {
            if (cls.entry_fn) |entry| {
                var cmd: t.ClassCommand = .{
                    .request = t.class_cmd_deactivate,
                    .interface = iface,
                    .class_ptr = cls,
                };
                _ = entry(&cmd);
            }
        }
        var ep_opt = iface.first_endpoint;
        while (ep_opt) |ep| {
            if (dcd.function) |dcd_fn| {
                _ = dcd_fn(dcd, t.dcd_cmd_destroy_endpoint, ep);
            }
            ep_opt = ep.next_endpoint;
        }
        iface_opt = iface.next_interface;
    }
    dev.first_interface = null;
    dev.configuration_selected = 0;
}

fn activateConfiguration(slave: *t.DeviceSystem, cfg_val: u8) u32 {
    const fw = activeFramework(slave) orelse return t.status_error;
    const cfg_slice = findConfigByValue(fw, cfg_val) orelse return t.status_error;
    const dev = &slave.device;
    const dcd = &slave.dcd;

    teardownConfiguration(slave);

    var iface_idx: usize = 0;
    var ep_idx: usize = 0;
    var prev_iface: ?*t.Interface = null;
    var cur_iface: ?*t.Interface = null;
    var prev_ep: ?*t.Endpoint = null;
    var pos: usize = 0;

    while (cfg_slice.len - pos >= 2) {
        const len = cfg_slice[pos];
        if (len < 2 or len > cfg_slice.len - pos) break;
        const kind = cfg_slice[pos + 1];
        if (kind == desc_interface and len >= 9 and cfg_slice[pos + 3] == 0 and iface_idx < sys.max_ifaces) {
            const iface = &sys.ifaces[iface_idx];
            iface.* = .{};
            iface.status = 1;
            iface.descriptor = .{
                .bLength = cfg_slice[pos],
                .bDescriptorType = desc_interface,
                .bInterfaceNumber = cfg_slice[pos + 2],
                .bAlternateSetting = cfg_slice[pos + 3],
                .bNumEndpoints = cfg_slice[pos + 4],
                .bInterfaceClass = cfg_slice[pos + 5],
                .bInterfaceSubClass = cfg_slice[pos + 6],
                .bInterfaceProtocol = cfg_slice[pos + 7],
                .iInterface = cfg_slice[pos + 8],
            };
            iface.class = findClass(slave, cfg_val, cfg_slice[pos + 2]);
            if (iface.descriptor.bInterfaceNumber < t.max_interfaces) {
                slave.interface_class_array[iface.descriptor.bInterfaceNumber] = iface.class;
            }
            if (prev_iface) |p| p.next_interface = iface else dev.first_interface = iface;
            prev_iface = iface;
            cur_iface = iface;
            prev_ep = null;
            iface_idx += 1;
        } else if (kind == desc_endpoint and len >= 7 and ep_idx < sys.max_endpoints) {
            if (cur_iface) |iface| {
                const ep = &sys.endpoints[ep_idx];
                ep.* = .{};
                ep.descriptor = .{
                    .bLength = cfg_slice[pos],
                    .bDescriptorType = desc_endpoint,
                    .bEndpointAddress = cfg_slice[pos + 2],
                    .bmAttributes = cfg_slice[pos + 3],
                    .wMaxPacketSize = le16(cfg_slice[pos + 4 ..]),
                    .bInterval = cfg_slice[pos + 6],
                };
                ep.interface = iface;
                ep.device = dev;
                ep.transfer_request.endpoint = ep;
                _ = t.semCreate(&ep.transfer_request.semaphore, 0);
                if (dcd.function) |dcd_fn| {
                    _ = dcd_fn(dcd, t.dcd_cmd_create_endpoint, ep);
                }
                if (prev_ep) |p| p.next_endpoint = ep else iface.first_endpoint = ep;
                prev_ep = ep;
                ep_idx += 1;
            }
        }
        pos += len;
    }

    dev.configuration_selected = cfg_val;
    dev.state = t.device_state_configured;

    var walk = dev.first_interface;
    while (walk) |iface| {
        if (iface.class) |cls| {
            cls.interface = iface;
            if (cls.entry_fn) |entry| {
                var cmd: t.ClassCommand = .{
                    .request = t.class_cmd_activate,
                    .interface = iface,
                    .class_ptr = cls,
                };
                _ = entry(&cmd);
            }
        }
        walk = iface.next_interface;
    }

    if (slave.change_fn) |chg| {
        _ = chg(t.device_state_configured);
    }
    return t.status_ok;
}

fn dispatchClassSetup(slave: *t.DeviceSystem, tr: *t.Transfer, iface_hint: u8) u32 {
    if (iface_hint < t.max_interfaces) {
        if (slave.interface_class_array[iface_hint]) |cls| {
            if (cls.entry_fn) |entry| {
                var cmd: t.ClassCommand = .{
                    .request = t.class_cmd_request,
                    .interface = cls.interface,
                    .class_ptr = cls,
                    .parameter = tr,
                };
                return entry(&cmd);
            }
        }
    }
    const arr = slave.class_array orelse return t.status_error;
    var i: usize = 0;
    while (i < slave.max_class) : (i += 1) {
        if (arr[i].status != 0) {
            if (arr[i].entry_fn) |entry| {
                var cmd: t.ClassCommand = .{
                    .request = t.class_cmd_request,
                    .interface = arr[i].interface,
                    .class_ptr = &arr[i],
                    .parameter = tr,
                };
                const rc = entry(&cmd);
                if (rc == t.status_ok) return rc;
            }
        }
    }
    return t.status_error;
}

pub fn replyEp0In(slave: *t.DeviceSystem, tr: *t.Transfer, bytes: []const u8, w_length: u16) u32 {
    const n: usize = @min(bytes.len, @min(@as(usize, w_length), sys.ep0_buf_bytes));
    const dst = tr.data_ptr orelse &sys.ep0_buf;
    if (n > 0) @memcpy(dst[0..n], bytes[0..n]);
    tr.in_transfer_len = @intCast(n);
    tr.requested_len = @intCast(n);
    tr.phase = t.transfer_phase_data_in;
    const dcd = &slave.dcd;
    const dcd_fn = dcd.function orelse return t.status_error;
    return dcd_fn(dcd, t.dcd_cmd_transfer_request, tr);
}

pub fn init(
    hs_fw: ?[*]u8,
    hs_len: usize,
    fs_fw: ?[*]u8,
    fs_len: usize,
    str_fw: ?[*]u8,
    str_len: usize,
    lang_fw: ?[*]u8,
    lang_len: usize,
    change_fn: ?*const fn (usize) u32,
) u32 {
    const slave = sys.system_device orelse return t.status_error;
    slave.device_framework_hs = hs_fw;
    slave.device_framework_hs_len = hs_len;
    slave.device_framework_fs = fs_fw;
    slave.device_framework_fs_len = fs_len;
    if (fs_fw != null and fs_len > 0) {
        slave.device_framework = fs_fw;
        slave.device_framework_len = fs_len;
        slave.speed = t.speed_full;
    } else {
        slave.device_framework = hs_fw;
        slave.device_framework_len = hs_len;
        slave.speed = t.speed_high;
    }
    slave.string_framework = str_fw;
    slave.string_framework_len = str_len;
    slave.language_id_framework = lang_fw;
    slave.language_id_framework_len = lang_len;
    slave.change_fn = change_fn;
    return t.status_ok;
}

pub fn registerClass(
    class_name: ?[*:0]u8,
    class_entry_function: ?t.ClassEntryFn,
    configuration_number: usize,
    interface_number: usize,
    parameter: ?*anyopaque,
) u32 {
    const slave = sys.system_device orelse return t.status_error;
    const name = class_name orelse return t.status_error;
    const entry = class_entry_function orelse return t.status_error;
    const arr = slave.class_array orelse return t.status_error;

    var i: usize = 0;
    while (i < slave.max_class) : (i += 1) {
        if (arr[i].status == 0) {
            arr[i] = .{};
            const src = std.mem.sliceTo(name, 0);
            const copy_len = @min(src.len, t.max_class_name_len);
            @memcpy(arr[i].name[0..copy_len], src[0..copy_len]);
            arr[i].status = 1;
            arr[i].entry_fn = entry;
            arr[i].configuration_number = configuration_number;
            arr[i].interface_number = interface_number;
            arr[i].ext = parameter;

            var cmd: t.ClassCommand = .{
                .request = t.class_cmd_initialize,
                .class_ptr = &arr[i],
                .parameter = parameter,
            };
            return entry(&cmd);
        }
    }
    return t.status_error;
}

pub fn disconnect() u32 {
    const slave = sys.system_device orelse return t.status_error;
    teardownConfiguration(slave);
    slave.device.state = t.device_state_attached;
    if (slave.change_fn) |chg| {
        _ = chg(t.device_state_attached);
    }
    return t.status_ok;
}

pub fn endpointStall(endpoint: ?*t.Endpoint) u32 {
    const ep = endpoint orelse return t.status_error;
    const slave = sys.system_device orelse return t.status_error;
    const dcd = &slave.dcd;
    const dcd_fn = dcd.function orelse return t.status_error;
    return dcd_fn(dcd, t.dcd_cmd_stall_endpoint, ep);
}

pub fn transferRequest(
    transfer_request: ?*t.Transfer,
    slave_length: usize,
    host_length: usize,
) u32 {
    const tr = transfer_request orelse return t.status_error;
    const slave = sys.system_device orelse return t.status_error;
    const dcd = &slave.dcd;
    const dcd_fn = dcd.function orelse return t.status_error;

    const req_len: usize = @min(slave_length, host_length);
    tr.requested_len = req_len;
    tr.in_transfer_len = req_len;
    tr.transfer_len = req_len;
    tr.actual_len = 0;
    return dcd_fn(dcd, t.dcd_cmd_transfer_request, tr);
}

pub fn processControlRequest(
    transfer_request: ?*t.Transfer,
) u32 {
    const tr = transfer_request orelse return t.status_error;
    const slave = sys.system_device orelse return t.status_error;
    const dcd = &slave.dcd;
    const setup = &tr.setup;
    const bm_req = setup[0];
    const b_req = setup[1];
    const w_val = le16(setup[2..]);
    const w_idx = le16(setup[4..]);
    const w_len = le16(setup[6..]);

    if ((bm_req & 0x60) != 0) {
        const rc = dispatchClassSetup(slave, tr, @truncate(w_idx));
        if (rc != t.status_ok) _ = endpointStall(&slave.device.control_endpoint);
        return rc;
    }

    switch (b_req) {
        req_get_descriptor => {
            const desc_type: u8 = @truncate(w_val >> 8);
            const desc_idx: u8 = @truncate(w_val);
            if (desc_type == desc_string) {
                var str_buf: [256]u8 = @splat(0);
                if (buildStringDescriptor(slave, desc_idx, &str_buf)) |slen| {
                    return replyEp0In(slave, tr, str_buf[0..slen], w_len);
                }
            } else if (desc_type == desc_device or desc_type == desc_config or
                desc_type == desc_qualifier or desc_type == desc_other_speed)
            {
                if (activeFramework(slave)) |fw| {
                    if (findDescriptor(fw, desc_type, desc_idx)) |slice| {
                        return replyEp0In(slave, tr, slice, w_len);
                    }
                }
            } else {
                const rc = dispatchClassSetup(slave, tr, @truncate(w_idx));
                if (rc == t.status_ok) return rc;
            }
        },
        req_set_address => {
            dcd.device_address = w_val;
            if (dcd.function) |dcd_fn| {
                _ = dcd_fn(dcd, t.dcd_cmd_set_device_address, @ptrFromInt(@as(usize, w_val)));
            }
            if (slave.device.state < t.device_state_addressed) {
                slave.device.state = t.device_state_addressed;
            }
            return t.status_ok;
        },
        req_set_configuration => {
            const cfg_val: u8 = @truncate(w_val);
            if (cfg_val == 0) {
                teardownConfiguration(slave);
                slave.device.state = t.device_state_addressed;
                return t.status_ok;
            }
            return activateConfiguration(slave, cfg_val);
        },
        req_get_configuration => {
            const cfg_byte = [_]u8{@truncate(slave.device.configuration_selected)};
            return replyEp0In(slave, tr, &cfg_byte, w_len);
        },
        req_get_interface => {
            const zero = [_]u8{0};
            return replyEp0In(slave, tr, &zero, w_len);
        },
        req_set_interface => return t.status_ok,
        req_get_status => {
            const st = [_]u8{ 0, 0 };
            return replyEp0In(slave, tr, &st, w_len);
        },
        req_clear_feature, req_set_feature => return t.status_ok,
        else => {},
    }
    _ = endpointStall(&slave.device.control_endpoint);
    return t.status_error;
}
