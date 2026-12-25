//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX device-stack C ABI (`_ux_device_stack_*`): framework storage,
//! class registration, Chapter 9 EP0 control dispatch, configuration
//! activation/teardown, and endpoint transfer forwarding via `UX_SLAVE_DCD`.

const std = @import("std");
const k_req_get_status: u8 = 0;
const k_req_clear_feature: u8 = 1;
const k_req_set_feature: u8 = 3;
const k_req_set_address: u8 = 5;
const k_req_get_descriptor: u8 = 6;
const k_req_get_configuration: u8 = 8;
const k_req_set_configuration: u8 = 9;
const k_req_get_interface: u8 = 10;
const k_req_set_interface: u8 = 11;
const t = @import("usb_types");
const sys = @import("usb_system.zig");

const k_desc_device: u8 = 0x01;
const k_desc_config: u8 = 0x02;
const k_desc_string: u8 = 0x03;
const k_desc_interface: u8 = 0x04;
const k_desc_endpoint: u8 = 0x05;
const k_desc_qualifier: u8 = 0x06;
const k_desc_other_speed: u8 = 0x07;

var s_sem_name = "ux_ep_sem".*;

fn le16(p: [*]const u8) u16 {
    return @as(u16, p[0]) | (@as(u16, p[1]) << 8);
}

fn activeFramework(slave: *t.UxSystemSlave) ?[]const u8 {
    if (slave.ux_system_slave_device_framework) |p| {
        if (slave.ux_system_slave_device_framework_length > 0) {
            return p[0..slave.ux_system_slave_device_framework_length];
        }
    }
    if (slave.ux_system_slave_device_framework_full_speed) |p| {
        if (slave.ux_system_slave_device_framework_length_full_speed > 0) {
            return p[0..slave.ux_system_slave_device_framework_length_full_speed];
        }
    }
    if (slave.ux_system_slave_device_framework_high_speed) |p| {
        if (slave.ux_system_slave_device_framework_length_high_speed > 0) {
            return p[0..slave.ux_system_slave_device_framework_length_high_speed];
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
            if (desc_type == k_desc_config or desc_type == k_desc_other_speed) {
                if (fw.len - pos < 4) break;
                const total = @as(usize, le16(fw[pos + 2 ..].ptr));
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
        if (fw[pos + 1] == k_desc_config and pos + 6 <= fw.len) {
            const raw_total = @as(usize, le16(fw[pos + 2 ..].ptr));
            if (raw_total < 4) break;
            const total = @min(raw_total, fw.len - pos);
            if (fw[pos + 5] == cfg_val) return fw[pos .. pos + total];
            pos += total;
            continue;
        }
        pos += len;
    }
    return findDescriptor(fw, k_desc_config, 0);
}

fn buildStringDescriptor(slave: *t.UxSystemSlave, str_index: u8, out: []u8) ?usize {
    if (str_index == 0) {
        const lang = slave.ux_system_slave_language_id_framework orelse return null;
        if (slave.ux_system_slave_language_id_framework_length < 2 or out.len < 4) return null;
        out[0] = 4;
        out[1] = k_desc_string;
        out[2] = lang[0];
        out[3] = lang[1];
        return 4;
    }
    const fw_ptr = slave.ux_system_slave_string_framework orelse return null;
    const fw = fw_ptr[0..slave.ux_system_slave_string_framework_length];
    var pos: usize = 0;
    while (fw.len - pos >= 4) {
        const idx = fw[pos + 2];
        const text_len: usize = fw[pos + 3];
        if (text_len > fw.len - (pos + 4)) break;
        if (idx == str_index) {
            const desc_len: usize = @min(2 + text_len * 2, @min(out.len, 254) & ~@as(usize, 1));
            if (desc_len < 2) return null;
            out[0] = @truncate(desc_len);
            out[1] = k_desc_string;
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

fn findClass(slave: *t.UxSystemSlave, cfg_val: u8, iface_num: u8) ?*t.UxSlaveClass {
    const arr = slave.ux_system_slave_class_array orelse return null;
    var i: usize = 0;
    while (i < slave.ux_system_slave_max_class) : (i += 1) {
        if (arr[i].ux_slave_class_status != 0 and
            arr[i].ux_slave_class_configuration_number == cfg_val and
            arr[i].ux_slave_class_interface_number == iface_num)
        {
            return &arr[i];
        }
    }
    i = 0;
    while (i < slave.ux_system_slave_max_class) : (i += 1) {
        if (arr[i].ux_slave_class_status != 0) return &arr[i];
    }
    return null;
}

fn teardownConfiguration(slave: *t.UxSystemSlave) void {
    const dev = &slave.ux_system_slave_device;
    const dcd = &slave.ux_system_slave_dcd;
    var iface_opt = dev.ux_slave_device_first_interface;
    while (iface_opt) |iface| {
        if (iface.ux_slave_interface_class) |cls| {
            if (cls.ux_slave_class_entry_function) |entry| {
                var cmd: t.UxSlaveClassCommand = .{
                    .ux_slave_class_command_request = t.UX_SLAVE_CLASS_COMMAND_DEACTIVATE,
                    .ux_slave_class_command_interface = iface,
                    .ux_slave_class_command_class_ptr = cls,
                };
                _ = entry(&cmd);
            }
        }
        var ep_opt = iface.ux_slave_interface_first_endpoint;
        while (ep_opt) |ep| {
            if (dcd.ux_slave_dcd_function) |dcd_fn| {
                _ = dcd_fn(dcd, t.UX_DCD_DESTROY_ENDPOINT, ep);
            }
            ep_opt = ep.ux_slave_endpoint_next_endpoint;
        }
        iface_opt = iface.ux_slave_interface_next_interface;
    }
    dev.ux_slave_device_first_interface = null;
    dev.ux_slave_device_configuration_selected = 0;
}

fn activateConfiguration(slave: *t.UxSystemSlave, cfg_val: u8) u32 {
    const fw = activeFramework(slave) orelse return t.UX_ERROR;
    const cfg_slice = findConfigByValue(fw, cfg_val) orelse return t.UX_ERROR;
    const dev = &slave.ux_system_slave_device;
    const dcd = &slave.ux_system_slave_dcd;

    teardownConfiguration(slave);

    var iface_idx: usize = 0;
    var ep_idx: usize = 0;
    var prev_iface: ?*t.UxSlaveInterface = null;
    var cur_iface: ?*t.UxSlaveInterface = null;
    var prev_ep: ?*t.UxSlaveEndpoint = null;
    var pos: usize = 0;

    while (cfg_slice.len - pos >= 2) {
        const len = cfg_slice[pos];
        if (len < 2 or len > cfg_slice.len - pos) break;
        const kind = cfg_slice[pos + 1];
        if (kind == k_desc_interface and len >= 9 and cfg_slice[pos + 3] == 0 and iface_idx < sys.k_max_ifaces) {
            const iface = &sys.s_ifaces[iface_idx];
            iface.* = .{};
            iface.ux_slave_interface_status = 1;
            iface.ux_slave_interface_descriptor = .{
                .bLength = cfg_slice[pos],
                .bDescriptorType = k_desc_interface,
                .bInterfaceNumber = cfg_slice[pos + 2],
                .bAlternateSetting = cfg_slice[pos + 3],
                .bNumEndpoints = cfg_slice[pos + 4],
                .bInterfaceClass = cfg_slice[pos + 5],
                .bInterfaceSubClass = cfg_slice[pos + 6],
                .bInterfaceProtocol = cfg_slice[pos + 7],
                .iInterface = cfg_slice[pos + 8],
            };
            iface.ux_slave_interface_class = findClass(slave, cfg_val, cfg_slice[pos + 2]);
            if (iface.ux_slave_interface_descriptor.bInterfaceNumber < t.UX_MAX_SLAVE_INTERFACES) {
                slave.ux_system_slave_interface_class_array[iface.ux_slave_interface_descriptor.bInterfaceNumber] = iface.ux_slave_interface_class;
            }
            if (prev_iface) |p| p.ux_slave_interface_next_interface = iface else dev.ux_slave_device_first_interface = iface;
            prev_iface = iface;
            cur_iface = iface;
            prev_ep = null;
            iface_idx += 1;
        } else if (kind == k_desc_endpoint and len >= 7 and ep_idx < sys.k_max_endpoints) {
            if (cur_iface) |iface| {
                const ep = &sys.s_endpoints[ep_idx];
                ep.* = .{};
                ep.ux_slave_endpoint_descriptor = .{
                    .bLength = cfg_slice[pos],
                    .bDescriptorType = k_desc_endpoint,
                    .bEndpointAddress = cfg_slice[pos + 2],
                    .bmAttributes = cfg_slice[pos + 3],
                    .wMaxPacketSize = le16(cfg_slice[pos + 4 ..].ptr),
                    .bInterval = cfg_slice[pos + 6],
                };
                ep.ux_slave_endpoint_interface = iface;
                ep.ux_slave_endpoint_device = dev;
                ep.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_endpoint = ep;
                _ = t._tx_semaphore_create(&ep.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_semaphore, &s_sem_name, 0);
                if (dcd.ux_slave_dcd_function) |dcd_fn| {
                    _ = dcd_fn(dcd, t.UX_DCD_CREATE_ENDPOINT, ep);
                }
                if (prev_ep) |p| p.ux_slave_endpoint_next_endpoint = ep else iface.ux_slave_interface_first_endpoint = ep;
                prev_ep = ep;
                ep_idx += 1;
            }
        }
        pos += len;
    }

    dev.ux_slave_device_configuration_selected = cfg_val;
    dev.ux_slave_device_state = t.UX_DEVICE_CONFIGURED;

    var walk = dev.ux_slave_device_first_interface;
    while (walk) |iface| {
        if (iface.ux_slave_interface_class) |cls| {
            cls.ux_slave_class_interface = iface;
            if (cls.ux_slave_class_entry_function) |entry| {
                var cmd: t.UxSlaveClassCommand = .{
                    .ux_slave_class_command_request = t.UX_SLAVE_CLASS_COMMAND_ACTIVATE,
                    .ux_slave_class_command_interface = iface,
                    .ux_slave_class_command_class_ptr = cls,
                };
                _ = entry(&cmd);
            }
        }
        walk = iface.ux_slave_interface_next_interface;
    }

    if (slave.ux_system_slave_change_function) |chg| {
        _ = chg(t.UX_DEVICE_CONFIGURED);
    }
    return t.UX_SUCCESS;
}

fn dispatchClassSetup(slave: *t.UxSystemSlave, tr: *t.UxSlaveTransfer, iface_hint: u8) u32 {
    if (iface_hint < t.UX_MAX_SLAVE_INTERFACES) {
        if (slave.ux_system_slave_interface_class_array[iface_hint]) |cls| {
            if (cls.ux_slave_class_entry_function) |entry| {
                var cmd: t.UxSlaveClassCommand = .{
                    .ux_slave_class_command_request = t.UX_SLAVE_CLASS_COMMAND_REQUEST,
                    .ux_slave_class_command_interface = cls.ux_slave_class_interface,
                    .ux_slave_class_command_class_ptr = cls,
                    .ux_slave_class_command_parameter = tr,
                };
                return entry(&cmd);
            }
        }
    }
    const arr = slave.ux_system_slave_class_array orelse return t.UX_ERROR;
    var i: usize = 0;
    while (i < slave.ux_system_slave_max_class) : (i += 1) {
        if (arr[i].ux_slave_class_status != 0) {
            if (arr[i].ux_slave_class_entry_function) |entry| {
                var cmd: t.UxSlaveClassCommand = .{
                    .ux_slave_class_command_request = t.UX_SLAVE_CLASS_COMMAND_REQUEST,
                    .ux_slave_class_command_interface = arr[i].ux_slave_class_interface,
                    .ux_slave_class_command_class_ptr = &arr[i],
                    .ux_slave_class_command_parameter = tr,
                };
                const rc = entry(&cmd);
                if (rc == t.UX_SUCCESS) return rc;
            }
        }
    }
    return t.UX_ERROR;
}

pub fn replyEp0In(slave: *t.UxSystemSlave, tr: *t.UxSlaveTransfer, bytes: []const u8, w_length: u16) u32 {
    const n: usize = @min(bytes.len, @min(@as(usize, w_length), sys.k_ep0_buf_bytes));
    const dst = tr.ux_slave_transfer_request_data_pointer orelse &sys.s_ep0_buf;
    if (n > 0) @memcpy(dst[0..n], bytes[0..n]);
    tr.ux_slave_transfer_request_in_transfer_length = @intCast(n);
    tr.ux_slave_transfer_request_requested_length = @intCast(n);
    tr.ux_slave_transfer_request_phase = t.UX_TRANSFER_PHASE_DATA_IN;
    const dcd = &slave.ux_system_slave_dcd;
    const dcd_fn = dcd.ux_slave_dcd_function orelse return t.UX_ERROR;
    return dcd_fn(dcd, t.UX_DCD_TRANSFER_REQUEST, tr);
}

pub export fn _ux_device_stack_initialize(
    hs_fw: ?[*]u8,
    hs_len: usize,
    fs_fw: ?[*]u8,
    fs_len: usize,
    str_fw: ?[*]u8,
    str_len: usize,
    lang_fw: ?[*]u8,
    lang_len: usize,
    change_fn: ?*const fn (usize) callconv(.c) u32,
) callconv(.c) u32 {
    const slave = sys._ux_system_slave orelse return t.UX_ERROR;
    slave.ux_system_slave_device_framework_high_speed = hs_fw;
    slave.ux_system_slave_device_framework_length_high_speed = hs_len;
    slave.ux_system_slave_device_framework_full_speed = fs_fw;
    slave.ux_system_slave_device_framework_length_full_speed = fs_len;
    if (fs_fw != null and fs_len > 0) {
        slave.ux_system_slave_device_framework = fs_fw;
        slave.ux_system_slave_device_framework_length = fs_len;
        slave.ux_system_slave_speed = t.UX_FULL_SPEED_DEVICE;
    } else {
        slave.ux_system_slave_device_framework = hs_fw;
        slave.ux_system_slave_device_framework_length = hs_len;
        slave.ux_system_slave_speed = t.UX_HIGH_SPEED_DEVICE;
    }
    slave.ux_system_slave_string_framework = str_fw;
    slave.ux_system_slave_string_framework_length = str_len;
    slave.ux_system_slave_language_id_framework = lang_fw;
    slave.ux_system_slave_language_id_framework_length = lang_len;
    slave.ux_system_slave_change_function = change_fn;
    return t.UX_SUCCESS;
}

pub export fn _ux_device_stack_class_register(
    class_name: ?[*:0]u8,
    class_entry_function: ?t.ClassEntryFn,
    configuration_number: usize,
    interface_number: usize,
    parameter: ?*anyopaque,
) callconv(.c) u32 {
    const slave = sys._ux_system_slave orelse return t.UX_ERROR;
    const name = class_name orelse return t.UX_ERROR;
    const entry = class_entry_function orelse return t.UX_ERROR;
    const arr = slave.ux_system_slave_class_array orelse return t.UX_ERROR;

    var i: usize = 0;
    while (i < slave.ux_system_slave_max_class) : (i += 1) {
        if (arr[i].ux_slave_class_status == 0) {
            arr[i] = .{};
            const src = std.mem.sliceTo(name, 0);
            const copy_len = @min(src.len, t.UX_MAX_CLASS_NAME_LEN);
            @memcpy(arr[i].ux_slave_class_name[0..copy_len], src[0..copy_len]);
            arr[i].ux_slave_class_status = 1;
            arr[i].ux_slave_class_entry_function = entry;
            arr[i].ux_slave_class_configuration_number = configuration_number;
            arr[i].ux_slave_class_interface_number = interface_number;
            arr[i].ux_slave_class_interface_parameter = parameter;

            var cmd: t.UxSlaveClassCommand = .{
                .ux_slave_class_command_request = t.UX_SLAVE_CLASS_COMMAND_INITIALIZE,
                .ux_slave_class_command_class_ptr = &arr[i],
                .ux_slave_class_command_parameter = parameter,
            };
            return entry(&cmd);
        }
    }
    return t.UX_ERROR;
}

pub export fn _ux_device_stack_disconnect() callconv(.c) u32 {
    const slave = sys._ux_system_slave orelse return t.UX_ERROR;
    teardownConfiguration(slave);
    slave.ux_system_slave_device.ux_slave_device_state = t.UX_DEVICE_ATTACHED;
    if (slave.ux_system_slave_change_function) |chg| {
        _ = chg(t.UX_DEVICE_ATTACHED);
    }
    return t.UX_SUCCESS;
}

pub export fn _ux_device_stack_endpoint_stall(endpoint: ?*t.UxSlaveEndpoint) callconv(.c) u32 {
    const ep = endpoint orelse return t.UX_ERROR;
    const slave = sys._ux_system_slave orelse return t.UX_ERROR;
    const dcd = &slave.ux_system_slave_dcd;
    const dcd_fn = dcd.ux_slave_dcd_function orelse return t.UX_ERROR;
    return dcd_fn(dcd, t.UX_DCD_STALL_ENDPOINT, ep);
}

pub export fn _ux_device_stack_transfer_request(
    transfer_request: ?*t.UxSlaveTransfer,
    slave_length: usize,
    host_length: usize,
) callconv(.c) u32 {
    const tr = transfer_request orelse return t.UX_ERROR;
    const slave = sys._ux_system_slave orelse return t.UX_ERROR;
    const dcd = &slave.ux_system_slave_dcd;
    const dcd_fn = dcd.ux_slave_dcd_function orelse return t.UX_ERROR;

    const req_len: usize = @min(slave_length, host_length);
    tr.ux_slave_transfer_request_requested_length = req_len;
    tr.ux_slave_transfer_request_in_transfer_length = req_len;
    tr.ux_slave_transfer_request_transfer_length = req_len;
    tr.ux_slave_transfer_request_actual_length = 0;
    return dcd_fn(dcd, t.UX_DCD_TRANSFER_REQUEST, tr);
}

pub export fn _ux_device_stack_control_request_process(
    transfer_request: ?*t.UxSlaveTransfer,
) callconv(.c) u32 {
    const tr = transfer_request orelse return t.UX_ERROR;
    const slave = sys._ux_system_slave orelse return t.UX_ERROR;
    const dcd = &slave.ux_system_slave_dcd;
    const setup = &tr.ux_slave_transfer_request_setup;
    const bm_req = setup[0];
    const b_req = setup[1];
    const w_val = le16(setup[2..].ptr);
    const w_idx = le16(setup[4..].ptr);
    const w_len = le16(setup[6..].ptr);

    if ((bm_req & 0x60) != 0) {
        const rc = dispatchClassSetup(slave, tr, @truncate(w_idx));
        if (rc != t.UX_SUCCESS) _ = _ux_device_stack_endpoint_stall(&slave.ux_system_slave_device.ux_slave_device_control_endpoint);
        return rc;
    }

    switch (b_req) {
        k_req_get_descriptor => {
            const desc_type: u8 = @truncate(w_val >> 8);
            const desc_idx: u8 = @truncate(w_val);
            if (desc_type == k_desc_string) {
                var str_buf: [256]u8 = @splat(0);
                if (buildStringDescriptor(slave, desc_idx, &str_buf)) |slen| {
                    return replyEp0In(slave, tr, str_buf[0..slen], w_len);
                }
            } else if (desc_type == k_desc_device or desc_type == k_desc_config or
                desc_type == k_desc_qualifier or desc_type == k_desc_other_speed)
            {
                if (activeFramework(slave)) |fw| {
                    if (findDescriptor(fw, desc_type, desc_idx)) |slice| {
                        return replyEp0In(slave, tr, slice, w_len);
                    }
                }
            } else {
                const rc = dispatchClassSetup(slave, tr, @truncate(w_idx));
                if (rc == t.UX_SUCCESS) return rc;
            }
        },
        k_req_set_address => {
            dcd.ux_slave_dcd_device_address = w_val;
            if (dcd.ux_slave_dcd_function) |dcd_fn| {
                _ = dcd_fn(dcd, t.UX_DCD_SET_DEVICE_ADDRESS, @ptrFromInt(@as(usize, w_val)));
            }
            if (slave.ux_system_slave_device.ux_slave_device_state < t.UX_DEVICE_ADDRESSED) {
                slave.ux_system_slave_device.ux_slave_device_state = t.UX_DEVICE_ADDRESSED;
            }
            return t.UX_SUCCESS;
        },
        k_req_set_configuration => {
            const cfg_val: u8 = @truncate(w_val);
            if (cfg_val == 0) {
                teardownConfiguration(slave);
                slave.ux_system_slave_device.ux_slave_device_state = t.UX_DEVICE_ADDRESSED;
                return t.UX_SUCCESS;
            }
            return activateConfiguration(slave, cfg_val);
        },
        k_req_get_configuration => {
            const cfg_byte = [_]u8{@truncate(slave.ux_system_slave_device.ux_slave_device_configuration_selected)};
            return replyEp0In(slave, tr, &cfg_byte, w_len);
        },
        k_req_get_interface => {
            const zero = [_]u8{0};
            return replyEp0In(slave, tr, &zero, w_len);
        },
        k_req_set_interface => return t.UX_SUCCESS,
        k_req_get_status => {
            const st = [_]u8{ 0, 0 };
            return replyEp0In(slave, tr, &st, w_len);
        },
        k_req_clear_feature, k_req_set_feature => return t.UX_SUCCESS,
        else => {},
    }
    _ = _ux_device_stack_endpoint_stall(&slave.ux_system_slave_device.ux_slave_device_control_endpoint);
    return t.UX_ERROR;
}
