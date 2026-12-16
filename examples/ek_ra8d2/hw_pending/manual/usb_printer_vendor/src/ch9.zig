// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig USB chapter-9 descriptors and EP0 routing for `usb_printer_vendor`.

pub const UsbSetup = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

fn asSetupPtr(setup_opt: anytype) ?*const UsbSetup {
    const T = @TypeOf(setup_opt);
    if (T == @TypeOf(null)) return null;
    return switch (@typeInfo(T)) {
        .optional => @ptrCast(@alignCast(setup_opt orelse return null)),
        .pointer => @ptrCast(@alignCast(setup_opt)),
        else => @compileError("expected optional USB setup pointer"),
    };
}

pub const k_pv_bm_dir_mask: u8 = 0x80;
pub const k_pv_bm_dir_in: u8 = 0x80;
pub const k_pv_bm_type_mask: u8 = 0x60;
pub const k_pv_bm_type_standard: u8 = 0x00;
pub const k_pv_bm_type_class: u8 = 0x20;
pub const k_pv_bm_type_vendor: u8 = 0x40;
pub const k_pv_bm_recip_mask: u8 = 0x1F;
pub const k_pv_bm_recip_iface: u8 = 0x01;

pub const k_pv_std_set_address: u8 = 0x05;
pub const k_pv_std_get_descriptor: u8 = 0x06;
pub const k_pv_std_set_configuration: u8 = 0x09;

pub const k_pv_dt_device: u8 = 0x01;
pub const k_pv_dt_config: u8 = 0x02;
pub const k_pv_dt_string: u8 = 0x03;

pub const k_pv_pprn_get_device_id: u8 = 0x00;
pub const k_pv_pprn_get_port_status: u8 = 0x01;
pub const k_pv_pprn_soft_reset: u8 = 0x02;

pub const pv_action_t = u8;
pub const k_pv_action_stall: pv_action_t = 0;
pub const k_pv_action_get_device_desc: pv_action_t = 1;
pub const k_pv_action_get_config_desc: pv_action_t = 2;
pub const k_pv_action_get_string_desc: pv_action_t = 3;
pub const k_pv_action_set_address: pv_action_t = 4;
pub const k_pv_action_set_configuration: pv_action_t = 5;
pub const k_pv_action_printer_class: pv_action_t = 6;
pub const k_pv_action_vendor_class: pv_action_t = 7;

pub const g_pv_device_desc = [_]u8{
    0x12, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 0x40,
    0x09, 0x12, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00,
    0x00, 0x01,
};

pub const g_pv_config_desc = [_]u8{
    0x09, 0x02, 0x37, 0x00, 0x02, 0x01, 0x00, 0x80, 0x32,
    0x09, 0x04, 0x00, 0x00, 0x02, 0x07, 0x01, 0x02, 0x00,
    0x07, 0x05, 0x01, 0x02, 0x40, 0x00, 0x00, 0x07, 0x05,
    0x82, 0x02, 0x40, 0x00, 0x00, 0x09, 0x04, 0x01, 0x00,
    0x02, 0xFF, 0x00, 0x00, 0x00, 0x07, 0x05, 0x81, 0x02,
    0x40, 0x00, 0x00, 0x07, 0x05, 0x02, 0x02, 0x40, 0x00,
    0x00,
};

pub const g_pv_string0_desc = [_]u8{ 0x04, 0x03, 0x09, 0x04 };

fn routeGetDescriptor(setup: *const UsbSetup) pv_action_t {
    const desc_type: u8 = @truncate(setup.w_value >> 8);
    return switch (desc_type) {
        k_pv_dt_device => k_pv_action_get_device_desc,
        k_pv_dt_config => k_pv_action_get_config_desc,
        k_pv_dt_string => k_pv_action_get_string_desc,
        else => k_pv_action_stall,
    };
}

fn routeStandard(setup: *const UsbSetup) pv_action_t {
    return switch (setup.b_request) {
        k_pv_std_get_descriptor => routeGetDescriptor(setup),
        k_pv_std_set_address => k_pv_action_set_address,
        k_pv_std_set_configuration => k_pv_action_set_configuration,
        else => k_pv_action_stall,
    };
}

pub fn pv_route_setup(setup_opt: anytype) pv_action_t {
    const setup = asSetupPtr(setup_opt) orelse return k_pv_action_stall;
    return switch (setup.bm_request_type & k_pv_bm_type_mask) {
        k_pv_bm_type_standard => routeStandard(setup),
        k_pv_bm_type_class => k_pv_action_printer_class,
        k_pv_bm_type_vendor => k_pv_action_vendor_class,
        else => k_pv_action_stall,
    };
}

pub fn pv_is_printer_class_request(setup_opt: anytype) bool {
    const setup = asSetupPtr(setup_opt) orelse return false;
    const is_iface = (setup.bm_request_type & k_pv_bm_recip_mask) == k_pv_bm_recip_iface;
    const is_known = (setup.b_request == k_pv_pprn_get_device_id) or
        (setup.b_request == k_pv_pprn_get_port_status) or
        (setup.b_request == k_pv_pprn_soft_reset);
    return is_iface and is_known;
}

pub fn pv_descriptor(action: pv_action_t, out_desc_opt: ?*?[*]const u8, out_len_opt: ?*u16) bool {
    const out_desc = out_desc_opt orelse return false;
    const out_len = out_len_opt orelse return false;
    switch (action) {
        k_pv_action_get_device_desc => {
            out_desc.* = &g_pv_device_desc;
            out_len.* = g_pv_device_desc.len;
            return true;
        },
        k_pv_action_get_config_desc => {
            out_desc.* = &g_pv_config_desc;
            out_len.* = g_pv_config_desc.len;
            return true;
        },
        k_pv_action_get_string_desc => {
            out_desc.* = &g_pv_string0_desc;
            out_len.* = g_pv_string0_desc.len;
            return true;
        },
        else => return false,
    }
}

pub fn pv_clamp_len(available: u16, requested: u16) u16 {
    return if (available < requested) available else requested;
}
