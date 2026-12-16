// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig USB chapter-9 descriptors and EP0 routing for `usb_cdc_echo`.

pub const UsbSetup = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

pub const CdcLineCoding = extern struct {
    dte_rate: u32 = 0,
    char_format: u8 = 0,
    parity_type: u8 = 0,
    data_bits: u8 = 0,
};

fn asPtr(comptime Target: type, ptr_opt: anytype) ?*const Target {
    const T = @TypeOf(ptr_opt);
    if (T == @TypeOf(null)) return null;
    return switch (@typeInfo(T)) {
        .optional => @ptrCast(@alignCast(ptr_opt orelse return null)),
        .pointer => @ptrCast(@alignCast(ptr_opt)),
        else => @compileError("expected optional pointer"),
    };
}

pub const k_cdc_ch9_bm_type_mask: u8 = 0x60;
pub const k_cdc_ch9_bm_type_standard: u8 = 0x00;
pub const k_cdc_ch9_bm_type_class: u8 = 0x20;
pub const k_cdc_ch9_desc_type_shift: u4 = 8;
pub const k_cdc_ch9_desc_idx_mask: u8 = 0xFF;

pub const k_cdc_ch9_std_set_address: u8 = 0x05;
pub const k_cdc_ch9_std_get_descriptor: u8 = 0x06;
pub const k_cdc_ch9_std_set_configuration: u8 = 0x09;

pub const k_cdc_ch9_dt_device: u8 = 0x01;
pub const k_cdc_ch9_dt_config: u8 = 0x02;
pub const k_cdc_ch9_dt_string: u8 = 0x03;

pub const k_cdc_ch9_str_langid: u8 = 0;
pub const k_cdc_ch9_str_manufacturer: u8 = 1;
pub const k_cdc_ch9_str_product: u8 = 2;
pub const k_cdc_ch9_str_serial: u8 = 3;

pub const k_cdc_ch9_line_coding_bytes: usize = 7;
pub const k_cdc_ch9_baud_shift_b1: u5 = 8;
pub const k_cdc_ch9_baud_shift_b2: u5 = 16;
pub const k_cdc_ch9_baud_shift_b3: u5 = 24;
pub const k_cdc_ch9_byte_mask: u32 = 0xFF;
pub const k_cdc_ch9_idx_baud_b0: usize = 0;
pub const k_cdc_ch9_idx_baud_b1: usize = 1;
pub const k_cdc_ch9_idx_baud_b2: usize = 2;
pub const k_cdc_ch9_idx_baud_b3: usize = 3;
pub const k_cdc_ch9_idx_char_format: usize = 4;
pub const k_cdc_ch9_idx_parity_type: usize = 5;
pub const k_cdc_ch9_idx_data_bits: usize = 6;

pub const cdc_ch9_action_t = u8;
pub const k_cdc_ch9_action_stall: cdc_ch9_action_t = 0;
pub const k_cdc_ch9_action_get_device_desc: cdc_ch9_action_t = 1;
pub const k_cdc_ch9_action_get_config_desc: cdc_ch9_action_t = 2;
pub const k_cdc_ch9_action_get_string_langid: cdc_ch9_action_t = 3;
pub const k_cdc_ch9_action_get_string_mfg: cdc_ch9_action_t = 4;
pub const k_cdc_ch9_action_get_string_prod: cdc_ch9_action_t = 5;
pub const k_cdc_ch9_action_get_string_serial: cdc_ch9_action_t = 6;
pub const k_cdc_ch9_action_set_address: cdc_ch9_action_t = 7;
pub const k_cdc_ch9_action_set_configuration: cdc_ch9_action_t = 8;
pub const k_cdc_ch9_action_cdc_class: cdc_ch9_action_t = 9;

pub const g_cdc_ch9_device_desc = [_]u8{
    0x12, 0x01, 0x00, 0x02, 0xEF, 0x02, 0x01, 0x40,
    0x09, 0x12, 0x0A, 0x00, 0x00, 0x01, 0x01, 0x02,
    0x03, 0x01,
};

pub const g_cdc_ch9_config_desc = [_]u8{
    0x09, 0x02, 0x4B, 0x00, 0x02, 0x01, 0x00, 0x80, 0x32,
    0x08, 0x0B, 0x00, 0x02, 0x02, 0x02, 0x01, 0x00, 0x09,
    0x04, 0x00, 0x00, 0x01, 0x02, 0x02, 0x01, 0x00, 0x05,
    0x24, 0x00, 0x20, 0x01, 0x05, 0x24, 0x01, 0x01, 0x01,
    0x04, 0x24, 0x02, 0x02, 0x05, 0x24, 0x06, 0x00, 0x01,
    0x07, 0x05, 0x83, 0x03, 0x08, 0x00, 0xFF, 0x09, 0x04,
    0x01, 0x00, 0x02, 0x0A, 0x00, 0x00, 0x00, 0x07, 0x05,
    0x02, 0x02, 0x40, 0x00, 0x00, 0x07, 0x05, 0x81, 0x02,
    0x40, 0x00, 0x00,
};

pub const g_cdc_ch9_string0_desc = [_]u8{ 0x04, 0x03, 0x09, 0x04 };
pub const g_cdc_ch9_string1_desc = [_]u8{
    0x26, 0x03, 'R', 0x00, 'e', 0x00, 'n', 0x00, 'e', 0x00, 's', 0x00, 'a', 0x00,
    's',  0x00, ' ', 0x00, 'E', 0x00, 'K', 0x00, '-', 0x00, 'R', 0x00, 'A', 0x00,
    '8',  0x00, 'D', 0x00, '2', 0x00, ' ', 0x00, '!', 0x00,
};
pub const g_cdc_ch9_string2_desc = [_]u8{
    0x26, 0x03, 'E', 0x00, 'K', 0x00, '-', 0x00, 'R', 0x00, 'A', 0x00, '8', 0x00,
    'D',  0x00, '2', 0x00, ' ', 0x00, 'C', 0x00, 'D', 0x00, 'C', 0x00, ' ', 0x00,
    'E',  0x00, 'c', 0x00, 'h', 0x00, 'o', 0x00, '!', 0x00,
};
pub const g_cdc_ch9_string3_desc = [_]u8{
    0x12, 0x03, '0', 0x00, '0', 0x00, '0', 0x00, '0', 0x00,
    '0',  0x00, '0', 0x00, '0', 0x00, '1', 0x00,
};

fn routeString(desc_idx: u8) cdc_ch9_action_t {
    return switch (desc_idx) {
        k_cdc_ch9_str_langid => k_cdc_ch9_action_get_string_langid,
        k_cdc_ch9_str_manufacturer => k_cdc_ch9_action_get_string_mfg,
        k_cdc_ch9_str_product => k_cdc_ch9_action_get_string_prod,
        k_cdc_ch9_str_serial => k_cdc_ch9_action_get_string_serial,
        else => k_cdc_ch9_action_stall,
    };
}

fn routeGetDescriptor(setup: *const UsbSetup) cdc_ch9_action_t {
    const desc_type: u8 = @truncate(setup.w_value >> k_cdc_ch9_desc_type_shift);
    const desc_idx: u8 = @truncate(setup.w_value & k_cdc_ch9_desc_idx_mask);
    return switch (desc_type) {
        k_cdc_ch9_dt_device => k_cdc_ch9_action_get_device_desc,
        k_cdc_ch9_dt_config => k_cdc_ch9_action_get_config_desc,
        k_cdc_ch9_dt_string => routeString(desc_idx),
        else => k_cdc_ch9_action_stall,
    };
}

fn routeStandard(setup: *const UsbSetup) cdc_ch9_action_t {
    return switch (setup.b_request) {
        k_cdc_ch9_std_get_descriptor => routeGetDescriptor(setup),
        k_cdc_ch9_std_set_address => k_cdc_ch9_action_set_address,
        k_cdc_ch9_std_set_configuration => k_cdc_ch9_action_set_configuration,
        else => k_cdc_ch9_action_stall,
    };
}

pub fn cdc_ch9_route_setup(setup_opt: anytype) cdc_ch9_action_t {
    const setup = asPtr(UsbSetup, setup_opt) orelse return k_cdc_ch9_action_stall;
    return switch (setup.bm_request_type & k_cdc_ch9_bm_type_mask) {
        k_cdc_ch9_bm_type_standard => routeStandard(setup),
        k_cdc_ch9_bm_type_class => k_cdc_ch9_action_cdc_class,
        else => k_cdc_ch9_action_stall,
    };
}

pub fn cdc_ch9_descriptor(action: cdc_ch9_action_t, out_desc_opt: ?*?[*]const u8, out_len_opt: ?*u16) bool {
    const out_desc = out_desc_opt orelse return false;
    const out_len = out_len_opt orelse return false;
    switch (action) {
        k_cdc_ch9_action_get_device_desc => {
            out_desc.* = &g_cdc_ch9_device_desc;
            out_len.* = g_cdc_ch9_device_desc.len;
            return true;
        },
        k_cdc_ch9_action_get_config_desc => {
            out_desc.* = &g_cdc_ch9_config_desc;
            out_len.* = g_cdc_ch9_config_desc.len;
            return true;
        },
        k_cdc_ch9_action_get_string_langid => {
            out_desc.* = &g_cdc_ch9_string0_desc;
            out_len.* = g_cdc_ch9_string0_desc.len;
            return true;
        },
        k_cdc_ch9_action_get_string_mfg => {
            out_desc.* = &g_cdc_ch9_string1_desc;
            out_len.* = g_cdc_ch9_string1_desc.len;
            return true;
        },
        k_cdc_ch9_action_get_string_prod => {
            out_desc.* = &g_cdc_ch9_string2_desc;
            out_len.* = g_cdc_ch9_string2_desc.len;
            return true;
        },
        k_cdc_ch9_action_get_string_serial => {
            out_desc.* = &g_cdc_ch9_string3_desc;
            out_len.* = g_cdc_ch9_string3_desc.len;
            return true;
        },
        else => return false,
    }
}

pub fn cdc_ch9_clamp_len(available: u16, requested: u16) u16 {
    return if (available < requested) available else requested;
}

pub fn cdc_ch9_encode_line_coding(coding_opt: anytype, out_buf_opt: ?[*]u8, out_cap: u16) bool {
    const coding = asPtr(CdcLineCoding, coding_opt) orelse return false;
    const out_buf = out_buf_opt orelse return false;
    if (out_cap < k_cdc_ch9_line_coding_bytes) return false;
    out_buf[k_cdc_ch9_idx_baud_b0] = @truncate(coding.dte_rate & k_cdc_ch9_byte_mask);
    out_buf[k_cdc_ch9_idx_baud_b1] = @truncate((coding.dte_rate >> k_cdc_ch9_baud_shift_b1) & k_cdc_ch9_byte_mask);
    out_buf[k_cdc_ch9_idx_baud_b2] = @truncate((coding.dte_rate >> k_cdc_ch9_baud_shift_b2) & k_cdc_ch9_byte_mask);
    out_buf[k_cdc_ch9_idx_baud_b3] = @truncate((coding.dte_rate >> k_cdc_ch9_baud_shift_b3) & k_cdc_ch9_byte_mask);
    out_buf[k_cdc_ch9_idx_char_format] = coding.char_format;
    out_buf[k_cdc_ch9_idx_parity_type] = coding.parity_type;
    out_buf[k_cdc_ch9_idx_data_bits] = coding.data_bits;
    return true;
}
