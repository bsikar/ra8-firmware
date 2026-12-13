//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! White-box line-coverage tests for the polled host-MSC enumeration ladder.

const std = @import("std");
const c = @import("c");

var s_dev_desc: [c.k_tc_dev_desc_len]u8 = @splat(0);
var s_cfg_blob: [c.k_t_cfg_blob_cap]u8 = @splat(0);
var s_cfg_len: u16 = 0;
var s_dev_rx: u16 = 0;
var s_dev_err: c.ra8_err_t = c.k_ra8_ok;
var s_cfg_header_err: c.ra8_err_t = c.k_ra8_ok;
var s_cfg_full_err: c.ra8_err_t = c.k_ra8_ok;
var s_cfg_call_count: u32 = 0;
var s_setaddr_err: c.ra8_err_t = c.k_ra8_ok;
var s_target_err: c.ra8_err_t = c.k_ra8_ok;
var s_setcfg_err: c.ra8_err_t = c.k_ra8_ok;
var s_lun_err: c.ra8_err_t = c.k_ra8_ok;
var s_lun_rx: u16 = 0;
var s_lun_val: u8 = 0;
var s_line_state: u16 = 0;
var s_pipe_err: c.ra8_err_t = c.k_ra8_ok;
var s_time_val: u32 = 0;
var s_time_step: u32 = 0;

var s_attach_count: u32 = 0;
var s_attach_ctx_seen: ?*anyopaque = null;
const s_tc_ctx_token: usize = 0xC0FFEE01;

fn mockGetDescriptor(
    setup: [*c]const c.ra8_usb_setup_t,
    data: [*c]u8,
    data_len: u16,
    out_received: [*c]u16,
) c.ra8_err_t {
    const dtype: u8 = @truncate(setup.*.w_value >> @intCast(c.k_tc_byte_bits));
    if (dtype == @as(u8, c.k_tc_dtype_device)) {
        const n: u16 = @min(data_len, @as(u16, c.k_tc_dev_desc_len));
        if (data != null) {
            @memcpy(data[0..n], s_dev_desc[0..n]);
        }
        if (out_received != null) {
            out_received.* = s_dev_rx;
        }
        return s_dev_err;
    }
    if (dtype == @as(u8, c.k_tc_dtype_config)) {
        const n: u16 = @min(data_len, s_cfg_len);
        if (data != null) {
            @memcpy(data[0..n], s_cfg_blob[0..n]);
        }
        if (out_received != null) {
            out_received.* = n;
        }
        const err = if (s_cfg_call_count == 0) s_cfg_header_err else s_cfg_full_err;
        s_cfg_call_count += 1;
        return err;
    }
    return c.k_ra8_ok;
}

export fn internal_mock_ctrl_xfer(
    speed: c.ra8_usb_speed_t,
    setup: [*c]const c.ra8_usb_setup_t,
    data: [*c]u8,
    data_len: u16,
    out_received: [*c]u16,
) callconv(.c) c.ra8_err_t {
    _ = speed;
    const req = setup.*.b_request;
    if (req == 0x06) {
        return mockGetDescriptor(setup, data, data_len, out_received);
    }
    if (req == c.k_t_req_set_address) {
        return s_setaddr_err;
    }
    if (req == c.k_t_req_set_config) {
        return s_setcfg_err;
    }
    if (req == c.k_t_req_get_max_lun) {
        if (data != null and data_len >= 1) {
            data[0] = s_lun_val;
        }
        if (out_received != null) {
            out_received.* = s_lun_rx;
        }
        return s_lun_err;
    }
    return c.k_ra8_ok;
}

export fn internal_mock_line_state(speed: c.ra8_usb_speed_t) callconv(.c) u16 {
    _ = speed;
    return s_line_state;
}

export fn internal_mock_bus_reset(speed: c.ra8_usb_speed_t, assert_reset: bool) callconv(.c) c.ra8_err_t {
    _ = speed;
    _ = assert_reset;
    return c.k_ra8_ok;
}

export fn internal_mock_set_uact(speed: c.ra8_usb_speed_t, enable: bool) callconv(.c) c.ra8_err_t {
    _ = speed;
    _ = enable;
    return c.k_ra8_ok;
}

export fn internal_mock_set_target(speed: c.ra8_usb_speed_t, dev_addr: u8) callconv(.c) c.ra8_err_t {
    _ = speed;
    _ = dev_addr;
    return s_target_err;
}

export fn internal_mock_pipe_setup(
    speed: c.ra8_usb_speed_t,
    pipe_num: u8,
    dev_addr: u8,
    ep_num: u8,
    device_to_host: bool,
    max_packet: u16,
) callconv(.c) c.ra8_err_t {
    _ = speed;
    _ = pipe_num;
    _ = dev_addr;
    _ = ep_num;
    _ = device_to_host;
    _ = max_packet;
    return s_pipe_err;
}

export fn internal_mock_delay_ms(ms: u32) callconv(.c) void {
    _ = ms;
}

export fn internal_mock_time_ms() callconv(.c) u32 {
    const v = s_time_val;
    s_time_val +%= s_time_step;
    return v;
}

fn covOnAttach(ctx: ?*anyopaque, device: [*c]const c.ra8_usb_hmsc_device_t) callconv(.c) void {
    _ = device;
    s_attach_count += 1;
    s_attach_ctx_seen = ctx;
}

fn resetState() void {
    c.g_usb_hmsc_state.initialized = true;
    c.g_usb_hmsc_state.attached = false;
    c.g_usb_hmsc_state.speed = c.k_ra8_usb_speed_fs;
    c.g_usb_hmsc_state.attach_cb = null;
    c.g_usb_hmsc_state.attach_ctx = null;
    c.g_usb_hmsc_state.device = .{};

    s_dev_desc = @splat(0);
    s_dev_desc[0] = @intCast(c.k_tc_dev_desc_len);
    s_dev_desc[1] = @intCast(c.k_tc_dtype_device);
    s_dev_desc[c.k_tc_off_vid] = @truncate(c.k_tc_vid & c.k_t_byte_mask);
    s_dev_desc[c.k_tc_off_vid + 1] = @truncate((c.k_tc_vid >> @intCast(c.k_tc_byte_bits)) & c.k_t_byte_mask);
    s_dev_desc[c.k_tc_off_pid] = @truncate(c.k_tc_pid & c.k_t_byte_mask);
    s_dev_desc[c.k_tc_off_pid + 1] = @truncate((c.k_tc_pid >> @intCast(c.k_tc_byte_bits)) & c.k_t_byte_mask);

    s_cfg_blob = @splat(0);
    s_cfg_len = c.internal_build_msc_config(&s_cfg_blob);

    s_dev_rx = @intCast(c.k_tc_dev_desc_len);
    s_dev_err = c.k_ra8_ok;
    s_cfg_header_err = c.k_ra8_ok;
    s_cfg_full_err = c.k_ra8_ok;
    s_cfg_call_count = 0;
    s_setaddr_err = c.k_ra8_ok;
    s_target_err = c.k_ra8_ok;
    s_setcfg_err = c.k_ra8_ok;
    s_lun_err = c.k_ra8_ok;
    s_lun_rx = 1;
    s_lun_val = 0;
    s_line_state = 1;
    s_pipe_err = c.k_ra8_ok;
    s_time_val = 0;
    s_time_step = 0;

    s_attach_count = 0;
    s_attach_ctx_seen = null;
}

fn walkCfgRichBlob() !void {
    c.g_usb_hmsc_state.device = .{};
    var blob: [c.k_t_cfg_blob_cap]u8 = @splat(0);
    var o: u16 = 0;
    blob[o + 0] = @intCast(c.k_tc_cfg_hdr_len);
    blob[o + 1] = @intCast(c.k_tc_dtype_config);
    o += @intCast(c.k_tc_cfg_hdr_len);

    blob[o + 0] = @intCast(c.k_tc_iface_desc_len);
    blob[o + 1] = @intCast(c.k_tc_dtype_iface);
    blob[o + c.k_t_iface_off_class] = @intCast(c.k_tc_class_hid);
    o += @intCast(c.k_tc_iface_desc_len);

    blob[o + 0] = @intCast(c.k_tc_ep_desc_len);
    blob[o + 1] = @intCast(c.k_tc_dtype_endpoint);
    blob[o + 2] = @intCast(c.k_tc_ep_in_addr);
    blob[o + 3] = @intCast(c.k_tc_attr_bulk);
    o += @intCast(c.k_tc_ep_desc_len);

    blob[o + 0] = @intCast(c.k_tc_iface_desc_len);
    blob[o + 1] = @intCast(c.k_tc_dtype_iface);
    blob[o + c.k_t_iface_off_class] = @intCast(c.k_tc_class_msc);
    blob[o + 6] = @intCast(c.k_tc_subclass_scsi);
    blob[o + c.k_t_iface_off_protocol] = @intCast(c.k_tc_protocol_bbb);
    o += @intCast(c.k_tc_iface_desc_len);

    blob[o + 0] = @intCast(c.k_tc_ep_desc_len);
    blob[o + 1] = @intCast(c.k_tc_dtype_endpoint);
    blob[o + 2] = @intCast(c.k_tc_ep_in_addr);
    blob[o + 3] = @intCast(c.k_tc_attr_bulk);
    blob[o + 4] = @intCast(c.k_tc_mps_lo);
    o += @intCast(c.k_tc_ep_desc_len);

    blob[o + 0] = @intCast(c.k_tc_ep_desc_len);
    blob[o + 1] = @intCast(c.k_tc_dtype_endpoint);
    blob[o + 2] = @intCast(c.k_tc_ep_out_addr);
    blob[o + 3] = @intCast(c.k_tc_attr_bulk);
    blob[o + 4] = @intCast(c.k_tc_mps_lo);
    o += @intCast(c.k_tc_ep_desc_len);

    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_walk_cfg(&blob, o));
    try std.testing.expectEqual(@as(u8, 1), c.g_usb_hmsc_state.device.bulk_in_ep);
    try std.testing.expectEqual(@as(u8, 2), c.g_usb_hmsc_state.device.bulk_out_ep);
}

fn walkCfgInOnly() !void {
    c.g_usb_hmsc_state.device = .{};
    var in_only: [32]u8 = @splat(0);
    var p: u16 = 0;
    in_only[p + 0] = @intCast(c.k_tc_iface_desc_len);
    in_only[p + 1] = @intCast(c.k_tc_dtype_iface);
    in_only[p + c.k_t_iface_off_class] = @intCast(c.k_tc_class_msc);
    in_only[p + 6] = @intCast(c.k_tc_subclass_scsi);
    in_only[p + c.k_t_iface_off_protocol] = @intCast(c.k_tc_protocol_bbb);
    p += @intCast(c.k_tc_iface_desc_len);
    in_only[p + 0] = @intCast(c.k_tc_ep_desc_len);
    in_only[p + 1] = @intCast(c.k_tc_dtype_endpoint);
    in_only[p + 2] = @intCast(c.k_tc_ep_in_addr);
    in_only[p + 3] = @intCast(c.k_tc_attr_bulk);
    p += @intCast(c.k_tc_ep_desc_len);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.internal_enum_walk_cfg(&in_only, p));
}

fn walkCfgOutOnly() !void {
    c.g_usb_hmsc_state.device = .{};
    var out_only: [32]u8 = @splat(0);
    var q: u16 = 0;
    out_only[q + 0] = @intCast(c.k_tc_iface_desc_len);
    out_only[q + 1] = @intCast(c.k_tc_dtype_iface);
    out_only[q + c.k_t_iface_off_class] = @intCast(c.k_tc_class_msc);
    out_only[q + 6] = @intCast(c.k_tc_subclass_scsi);
    out_only[q + c.k_t_iface_off_protocol] = @intCast(c.k_tc_protocol_bbb);
    q += @intCast(c.k_tc_iface_desc_len);
    out_only[q + 0] = @intCast(c.k_tc_ep_desc_len);
    out_only[q + 1] = @intCast(c.k_tc_dtype_endpoint);
    out_only[q + 2] = @intCast(c.k_tc_ep_out_addr);
    out_only[q + 3] = @intCast(c.k_tc_attr_bulk);
    q += @intCast(c.k_tc_ep_desc_len);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.internal_enum_walk_cfg(&out_only, q));
}

test "read_dev_desc: full 18-byte read passes, short read fails" {
    resetState();

    var desc: [c.k_tc_dev_desc_len]u8 = @splat(0);
    s_dev_rx = @intCast(c.k_tc_dev_desc_len);
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_read_dev_desc(&desc));

    s_dev_rx = @intCast(c.k_tc_dev_desc_len - 1);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.internal_enum_read_dev_desc(&desc));
}

test "hunt: device answers at addr 0; separate attach-timeout leg" {
    resetState();
    var desc: [c.k_tc_dev_desc_len]u8 = @splat(0);
    var addr: u8 = c.k_t_byte_mask;
    s_line_state = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_hunt(&desc, &addr));
    try std.testing.expectEqual(@as(u8, 0), addr);

    resetState();
    s_line_state = 0;
    s_time_val = 0;
    s_time_step = c.k_t_time_step_us;
    s_dev_err = c.k_ra8_err_hw_timeout;
    var addr2: u8 = c.k_t_byte_mask;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_enum_hunt(&desc, &addr2));
}

test "assign_addr: skip when already addressed, else SET_ADDRESS to 1" {
    resetState();

    var addr_nonzero: u8 = 2;
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_assign_addr(&addr_nonzero));
    try std.testing.expectEqual(@as(u8, 2), addr_nonzero);

    var addr_zero: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_assign_addr(&addr_zero));
    try std.testing.expectEqual(@as(u8, 1), addr_zero);
}

test "assign_addr: SET_ADDRESS and target errors propagate" {
    resetState();
    s_setaddr_err = c.k_ra8_err_hw_timeout;
    var address: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_enum_assign_addr(&address));

    resetState();
    s_target_err = c.k_ra8_err_hw_timeout;
    address = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_enum_assign_addr(&address));
}

test "note_endpoint: records first bulk IN + OUT, ignores non-bulk/dups" {
    resetState();
    c.g_usb_hmsc_state.device = .{};

    const ep_in = [c.k_tc_ep_desc_len]u8{
        @intCast(c.k_tc_ep_desc_len), @intCast(c.k_tc_dtype_endpoint),
        @intCast(c.k_tc_ep_in_addr),  @intCast(c.k_tc_attr_bulk),
        @intCast(c.k_tc_mps_lo),      0,
        0,
    };
    const ep_out = [c.k_tc_ep_desc_len]u8{
        @intCast(c.k_tc_ep_desc_len), @intCast(c.k_tc_dtype_endpoint),
        @intCast(c.k_tc_ep_out_addr), @intCast(c.k_tc_attr_bulk),
        @intCast(c.k_tc_mps_lo),      0,
        0,
    };
    const ep_int = [c.k_tc_ep_desc_len]u8{
        @intCast(c.k_tc_ep_desc_len), @intCast(c.k_tc_dtype_endpoint),
        @intCast(c.k_tc_ep_in2_addr), @intCast(c.k_tc_attr_int),
        @intCast(c.k_tc_mps_lo),      0,
        0,
    };
    const ep_in2 = [c.k_tc_ep_desc_len]u8{
        @intCast(c.k_tc_ep_desc_len), @intCast(c.k_tc_dtype_endpoint),
        @intCast(c.k_tc_ep_in2_addr), @intCast(c.k_tc_attr_bulk),
        @intCast(c.k_tc_mps_lo),      0,
        0,
    };
    const ep_out2 = [c.k_tc_ep_desc_len]u8{
        @intCast(c.k_tc_ep_desc_len),  @intCast(c.k_tc_dtype_endpoint),
        @intCast(c.k_tc_ep_out2_addr), @intCast(c.k_tc_attr_bulk),
        @intCast(c.k_tc_mps_lo),       0,
        0,
    };

    c.internal_enum_note_endpoint(&ep_int);
    try std.testing.expectEqual(@as(u8, 0), c.g_usb_hmsc_state.device.bulk_in_ep);

    c.internal_enum_note_endpoint(&ep_in);
    try std.testing.expectEqual(@as(u8, 1), c.g_usb_hmsc_state.device.bulk_in_ep);
    try std.testing.expectEqual(@as(u16, c.k_tc_mps), c.g_usb_hmsc_state.device.bulk_in_max_packet);

    c.internal_enum_note_endpoint(&ep_out);
    try std.testing.expectEqual(@as(u8, 2), c.g_usb_hmsc_state.device.bulk_out_ep);
    try std.testing.expectEqual(@as(u16, c.k_tc_mps), c.g_usb_hmsc_state.device.bulk_out_max_packet);

    c.internal_enum_note_endpoint(&ep_in2);
    c.internal_enum_note_endpoint(&ep_out2);
    try std.testing.expectEqual(@as(u8, 1), c.g_usb_hmsc_state.device.bulk_in_ep);
    try std.testing.expectEqual(@as(u8, 2), c.g_usb_hmsc_state.device.bulk_out_ep);
}

test "iface_is_msc: true only for class 0x08 / sub 0x06 / proto 0x50" {
    var iface = [c.k_tc_iface_desc_len]u8{
        @intCast(c.k_tc_iface_desc_len), @intCast(c.k_tc_dtype_iface),
        0,                               0,
        2,                               @intCast(c.k_tc_class_msc),
        @intCast(c.k_tc_subclass_scsi),  @intCast(c.k_tc_protocol_bbb),
        0,
    };
    try std.testing.expect(c.internal_enum_iface_is_msc(&iface));

    iface[c.k_t_iface_off_class] = @intCast(c.k_tc_class_hid);
    try std.testing.expect(!c.internal_enum_iface_is_msc(&iface));

    iface[c.k_t_iface_off_class] = @intCast(c.k_tc_class_msc);
    iface[6] = @intCast(c.k_tc_sub_rbc);
    try std.testing.expect(!c.internal_enum_iface_is_msc(&iface));

    iface[6] = @intCast(c.k_tc_subclass_scsi);
    iface[c.k_t_iface_off_protocol] = @intCast(c.k_tc_proto_cbi);
    try std.testing.expect(!c.internal_enum_iface_is_msc(&iface));
}

test "walk_cfg: finds MSC bulk pair; reports missing IN/OUT and zero len" {
    resetState();
    try walkCfgRichBlob();
    try walkCfgInOnly();
    try walkCfgOutOnly();

    c.g_usb_hmsc_state.device = .{};
    var zero_len: [16]u8 = @splat(0);
    zero_len[0] = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.internal_enum_walk_cfg(&zero_len, zero_len.len));
}

test "read_config: normal total and oversized-total clamp both parse" {
    resetState();
    c.g_usb_hmsc_state.device = .{};
    var cfgval: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_read_config(&cfgval));
    try std.testing.expectEqual(@as(u8, c.k_tc_cfg_value), cfgval);
    try std.testing.expectEqual(@as(u8, 1), c.g_usb_hmsc_state.device.bulk_in_ep);

    resetState();
    c.g_usb_hmsc_state.device = .{};
    s_cfg_blob[c.k_tc_off_total] = @intCast(c.k_tc_clamp_total);
    var cfgval2: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_read_config(&cfgval2));
    try std.testing.expectEqual(@as(u8, c.k_tc_cfg_value), cfgval2);
}

test "read_config: header and full transfer errors propagate" {
    var cfg_value: u8 = 0;

    resetState();
    s_cfg_header_err = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_enum_read_config(&cfg_value));

    resetState();
    s_cfg_full_err = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_enum_read_config(&cfg_value));
}

test "configure: GET_MAX_LUN value taken only on ok + 1-byte response" {
    resetState();
    c.g_usb_hmsc_state.device.bulk_in_ep = 1;
    c.g_usb_hmsc_state.device.bulk_out_ep = 2;
    s_lun_err = c.k_ra8_ok;
    s_lun_rx = 1;
    s_lun_val = @intCast(c.k_tc_lun_val);
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_configure(1, @intCast(c.k_tc_cfg_value)));
    try std.testing.expectEqual(@as(u8, c.k_tc_lun_val), c.g_usb_hmsc_state.device.max_lun);

    resetState();
    c.g_usb_hmsc_state.device.bulk_in_ep = 1;
    c.g_usb_hmsc_state.device.bulk_out_ep = 2;
    s_lun_err = c.k_ra8_err_hw_error;
    s_lun_val = @intCast(c.k_tc_lun_val);
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_configure(1, @intCast(c.k_tc_cfg_value)));
    try std.testing.expectEqual(@as(u8, 0), c.g_usb_hmsc_state.device.max_lun);

    resetState();
    c.g_usb_hmsc_state.device.bulk_in_ep = 1;
    c.g_usb_hmsc_state.device.bulk_out_ep = 2;
    s_lun_err = c.k_ra8_ok;
    s_lun_rx = 0;
    s_lun_val = @intCast(c.k_tc_lun_val);
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_enum_configure(1, @intCast(c.k_tc_cfg_value)));
    try std.testing.expectEqual(@as(u8, 0), c.g_usb_hmsc_state.device.max_lun);
}

test "configure: SET_CONFIGURATION and pipe errors propagate" {
    resetState();
    s_setcfg_err = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_enum_configure(1, @intCast(c.k_tc_cfg_value)));

    resetState();
    c.g_usb_hmsc_state.device.bulk_in_ep = 1;
    c.g_usb_hmsc_state.device.bulk_out_ep = 2;
    s_pipe_err = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_enum_configure(1, @intCast(c.k_tc_cfg_value)));
}

test "fill_ids: unpacks little-endian idVendor / idProduct" {
    resetState();
    c.g_usb_hmsc_state.device = .{};

    c.internal_enum_fill_ids(&s_dev_desc);
    try std.testing.expectEqual(@as(u16, c.k_tc_vid), c.g_usb_hmsc_state.device.vendor_id);
    try std.testing.expectEqual(@as(u16, c.k_tc_pid), c.g_usb_hmsc_state.device.product_id);
}

test "publish: fires callback + copies snapshot; tolerates both NULL" {
    resetState();
    c.g_usb_hmsc_state.attach_cb = covOnAttach;
    c.g_usb_hmsc_state.attach_ctx = @ptrFromInt(s_tc_ctx_token);
    c.g_usb_hmsc_state.device.bulk_in_ep = 1;
    var out: c.ra8_usb_hmsc_device_t = .{};
    c.internal_enum_publish(1, &out);
    try std.testing.expectEqual(@as(u32, 1), s_attach_count);
    try std.testing.expect(s_attach_ctx_seen == @as(?*anyopaque, @ptrFromInt(s_tc_ctx_token)));
    try std.testing.expect(c.g_usb_hmsc_state.attached);
    try std.testing.expectEqual(@as(u8, 1), out.device_address);

    resetState();
    c.g_usb_hmsc_state.attach_cb = null;
    c.internal_enum_publish(1, null);
    try std.testing.expectEqual(@as(u32, 0), s_attach_count);
    try std.testing.expect(c.g_usb_hmsc_state.attached);
    try std.testing.expectEqual(@as(u8, 1), c.g_usb_hmsc_state.device.device_address);
}

test "enumerate: full ladder succeeds and publishes the device" {
    resetState();
    c.g_usb_hmsc_state.attach_cb = covOnAttach;
    c.g_usb_hmsc_state.attach_ctx = @ptrFromInt(s_tc_ctx_token);

    var dev: c.ra8_usb_hmsc_device_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_enumerate_cov(&dev));
    try std.testing.expect(c.g_usb_hmsc_state.attached);
    try std.testing.expectEqual(@as(u32, 1), s_attach_count);
    try std.testing.expectEqual(@as(u8, 1), dev.device_address);
    try std.testing.expectEqual(@as(u8, 1), dev.bulk_in_ep);
    try std.testing.expectEqual(@as(u8, 2), dev.bulk_out_ep);
    try std.testing.expectEqual(@as(u16, c.k_tc_vid), dev.vendor_id);
    try std.testing.expectEqual(@as(u16, c.k_tc_pid), dev.product_id);
}

test "enumerate: address, config, and configure errors propagate" {
    var dev: c.ra8_usb_hmsc_device_t = .{};

    resetState();
    s_setaddr_err = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_enumerate_cov(&dev));

    resetState();
    s_cfg_header_err = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_enumerate_cov(&dev));

    resetState();
    s_setcfg_err = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_enumerate_cov(&dev));
    try std.testing.expect(!c.g_usb_hmsc_state.attached);
}

test "enumerate: pre-init guard + hunt-timeout propagation" {
    resetState();
    c.g_usb_hmsc_state.initialized = false;
    var dev: c.ra8_usb_hmsc_device_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_enumerate_cov(&dev));

    resetState();
    c.g_usb_hmsc_state.attach_cb = covOnAttach;
    s_line_state = 1;
    s_dev_err = c.k_ra8_err_hw_timeout;
    try std.testing.expect(c.ra8_usb_hmsc_enumerate_cov(&dev) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(u32, 0), s_attach_count);
    try std.testing.expect(!c.g_usb_hmsc_state.attached);
}
