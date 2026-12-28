//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side composite-class layer.

const std = @import("std");
const c = @import("usb_api");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const t_breq_set_idle: u8 = 0x22;
const t_iface_sweep_max: u8 = 12;
const t_windex_unclaimed: u16 = 9;
const t_wvalue_probe: u16 = 7;

const test_comp_cdc_first: u8 = 0;
const test_comp_cdc_count: u8 = 2;
const test_comp_hid_first: u8 = 2;
const test_comp_hid_count: u8 = 1;
const test_comp_msc_first: u8 = 3;
const test_comp_msc_count: u8 = 1;

const test_comp_bm_class_to_if: u8 = 0x21;
const test_comp_bm_std_to_dev: u8 = 0x00;
const test_comp_bm_std_to_dev_in: u8 = 0x80;
const test_comp_std_set_address: u8 = 0x05;
const test_comp_std_get_status: u8 = 0x00;

const test_comp_handler_self: u8 = @intCast(usb_ext.k_ra8_usb_composite_max_classes);

const TestClassState = struct {
    init_calls: u32 = 0,
    setup_calls: u32 = 0,
    close_calls: u32 = 0,
    last_w_index: u16 = 0,
    last_b_request: u8 = 0,
};

var cdc_state: TestClassState = .{};
var hid_state: TestClassState = .{};
var msc_state: TestClassState = .{};

fn cdcInit(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    cdc_state.init_calls += 1;
    return c.k_ra8_ok;
}

fn cdcSetup(ctx: ?*anyopaque, setup: ?*const c.Ra8UsbSetup) callconv(.c) c.Ra8Err {
    _ = ctx;
    cdc_state.setup_calls += 1;
    cdc_state.last_w_index = setup.?.*.w_index;
    cdc_state.last_b_request = setup.?.*.b_request;
    return c.k_ra8_ok;
}

fn cdcClose(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    cdc_state.close_calls += 1;
    return c.k_ra8_ok;
}

fn hidInit(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    hid_state.init_calls += 1;
    return c.k_ra8_ok;
}

fn hidSetup(ctx: ?*anyopaque, setup: ?*const c.Ra8UsbSetup) callconv(.c) c.Ra8Err {
    _ = ctx;
    hid_state.setup_calls += 1;
    hid_state.last_w_index = setup.?.*.w_index;
    hid_state.last_b_request = setup.?.*.b_request;
    return c.k_ra8_ok;
}

fn hidClose(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    hid_state.close_calls += 1;
    return c.k_ra8_ok;
}

fn mscInit(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    msc_state.init_calls += 1;
    return c.k_ra8_ok;
}

fn mscSetup(ctx: ?*anyopaque, setup: ?*const c.Ra8UsbSetup) callconv(.c) c.Ra8Err {
    _ = ctx;
    msc_state.setup_calls += 1;
    msc_state.last_w_index = setup.?.*.w_index;
    msc_state.last_b_request = setup.?.*.b_request;
    return c.k_ra8_ok;
}

fn mscClose(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    _ = ctx;
    msc_state.close_calls += 1;
    return c.k_ra8_ok;
}

const cdc_layer: usb_ext.Ra8UsbCompositeClass = .{
    .interface_number_first = test_comp_cdc_first,
    .interface_number_count = test_comp_cdc_count,
    .init = cdcInit,
    .handle_setup = cdcSetup,
    .close = cdcClose,
    .ctx = null,
};

const hid_layer: usb_ext.Ra8UsbCompositeClass = .{
    .interface_number_first = test_comp_hid_first,
    .interface_number_count = test_comp_hid_count,
    .init = hidInit,
    .handle_setup = hidSetup,
    .close = hidClose,
    .ctx = null,
};

const msc_layer: usb_ext.Ra8UsbCompositeClass = .{
    .interface_number_first = test_comp_msc_first,
    .interface_number_count = test_comp_msc_count,
    .init = mscInit,
    .handle_setup = mscSetup,
    .close = mscClose,
    .ctx = null,
};

const test_device_desc = [18]u8{
    18,
    0x01,
    0x00,
    0x02,
    @intCast(usb_ext.k_ra8_usb_composite_class_misc),
    @intCast(usb_ext.k_ra8_usb_composite_subclass_common),
    @intCast(usb_ext.k_ra8_usb_composite_protocol_iad),
    64,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
};

const test_config_desc = [9]u8{
    9,
    0x02,
    0x00,
    0x00,
    0x04,
    0x01,
    0x00,
    0x80,
    50,
};

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_composite_close();
    cdc_state = .{};
    hid_state = .{};
    msc_state = .{};
}

test "ra8_usb_composite_init FS returns k_ra8_ok" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
}

test "ra8_usb_composite_init HS returns k_ra8_ok" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_hs));
}

test "ra8_usb_composite_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_composite_init(@as(c.Ra8UsbSpeed, 9)),
    );
}

test "ra8_usb_composite_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_close());
}

test "register_class / set_descriptors / step / dispatch reject pre-init" {
    prep();

    var count: u8 = 0;
    var who: u8 = 0;
    var setup: c.Ra8UsbSetup = .{};
    var p: ?[*]const u8 = null;

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_register_class(&cdc_layer));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_composite_set_descriptors(&test_device_desc, &test_config_desc),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_step());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &who));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_get_class_count(&count));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_get_device_descriptor(&p));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_get_config_descriptor(&p));
}

test "register_class accepts CDC + HID + MSC, calls each init once" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&cdc_layer));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&hid_layer));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&msc_layer));

    try std.testing.expectEqual(@as(u32, 1), cdc_state.init_calls);
    try std.testing.expectEqual(@as(u32, 1), hid_state.init_calls);
    try std.testing.expectEqual(@as(u32, 1), msc_state.init_calls);

    var count: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_get_class_count(&count));
    try std.testing.expectEqual(@as(u8, 3), count);
}

test "register_class rejects overlapping IF range with k_ra8_err_exists" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&cdc_layer));

    var bad_layer = hid_layer;
    bad_layer.interface_number_first = 1;
    bad_layer.interface_number_count = 1;
    try std.testing.expectEqual(c.k_ra8_err_exists, usb_ext.ra8_usb_composite_register_class(&bad_layer));

    bad_layer.interface_number_first = test_comp_cdc_first;
    bad_layer.interface_number_count = 1;
    try std.testing.expectEqual(c.k_ra8_err_exists, usb_ext.ra8_usb_composite_register_class(&bad_layer));
}

test "register_class rejects NULL struct + NULL callbacks" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_register_class(null));

    var bad = cdc_layer;
    bad.init = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_register_class(&bad));

    bad = cdc_layer;
    bad.handle_setup = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_register_class(&bad));

    bad = cdc_layer;
    bad.close = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_register_class(&bad));

    bad = cdc_layer;
    bad.interface_number_count = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_composite_register_class(&bad));

    bad = cdc_layer;
    bad.interface_number_first = @intCast(usb_ext.k_ra8_usb_composite_max_ifs);
    bad.interface_number_count = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_composite_register_class(&bad));
}

test "register_class returns k_ra8_err_no_mem when table is full" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));

    var layer = hid_layer;
    for (0..@intCast(usb_ext.k_ra8_usb_composite_max_classes)) |i| {
        layer.interface_number_first = @intCast(i);
        layer.interface_number_count = 1;
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&layer));
    }

    layer.interface_number_first = @intCast(usb_ext.k_ra8_usb_composite_max_classes);
    layer.interface_number_count = 1;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, usb_ext.ra8_usb_composite_register_class(&layer));
}

test "set_descriptors caches IAD-bearing config descriptor pointers" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_composite_set_descriptors(&test_device_desc, &test_config_desc),
    );

    var dev: ?[*]const u8 = null;
    var cfg: ?[*]const u8 = null;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_get_device_descriptor(&dev));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_get_config_descriptor(&cfg));
    try std.testing.expect(dev == @as(?[*]const u8, &test_device_desc));
    try std.testing.expect(cfg == @as(?[*]const u8, &test_config_desc));

    try std.testing.expectEqual(@as(u8, usb_ext.k_ra8_usb_composite_class_misc), dev.?[4]);
    try std.testing.expectEqual(@as(u8, usb_ext.k_ra8_usb_composite_subclass_common), dev.?[5]);
    try std.testing.expectEqual(@as(u8, usb_ext.k_ra8_usb_composite_protocol_iad), dev.?[6]);
}

test "set_descriptors rejects NULL pointers" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_composite_set_descriptors(null, &test_config_desc),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_composite_set_descriptors(&test_device_desc, null),
    );
}

test "dispatch_setup routes class request by wIndex to owning class" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&cdc_layer));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&hid_layer));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&msc_layer));

    var setup: c.Ra8UsbSetup = .{
        .bm_request_type = test_comp_bm_class_to_if,
        .b_request = t_breq_set_idle,
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    };
    var handler: u8 = test_comp_handler_self;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &handler));
    try std.testing.expectEqual(@as(u8, 0), handler);
    try std.testing.expectEqual(@as(u32, 1), cdc_state.setup_calls);
    try std.testing.expectEqual(@as(u32, 0), hid_state.setup_calls);
    try std.testing.expectEqual(@as(u32, 0), msc_state.setup_calls);

    setup.w_index = 1;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &handler));
    try std.testing.expectEqual(@as(u8, 0), handler);
    try std.testing.expectEqual(@as(u32, 2), cdc_state.setup_calls);

    setup.w_index = 2;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &handler));
    try std.testing.expectEqual(@as(u8, 1), handler);
    try std.testing.expectEqual(@as(u32, 1), hid_state.setup_calls);

    setup.w_index = 3;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &handler));
    try std.testing.expectEqual(@as(u8, 2), handler);
    try std.testing.expectEqual(@as(u32, 1), msc_state.setup_calls);

    setup.w_index = t_windex_unclaimed;
    try std.testing.expectEqual(c.k_ra8_err_not_found, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &handler));
    try std.testing.expectEqual(@as(u32, 2), cdc_state.setup_calls);
    try std.testing.expectEqual(@as(u32, 1), hid_state.setup_calls);
    try std.testing.expectEqual(@as(u32, 1), msc_state.setup_calls);
}

test "dispatch_setup answers standard SET_ADDRESS without firing any class" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&cdc_layer));

    var setup: c.Ra8UsbSetup = .{
        .bm_request_type = test_comp_bm_std_to_dev,
        .b_request = test_comp_std_set_address,
        .w_value = t_wvalue_probe,
        .w_index = 0,
        .w_length = 0,
    };
    var handler: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &handler));
    try std.testing.expectEqual(test_comp_handler_self, handler);
    try std.testing.expectEqual(@as(u32, 0), cdc_state.setup_calls);

    setup.bm_request_type = test_comp_bm_std_to_dev_in;
    setup.b_request = test_comp_std_get_status;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_dispatch_setup(&setup, &handler));
    try std.testing.expectEqual(test_comp_handler_self, handler);
    try std.testing.expectEqual(@as(u32, 0), cdc_state.setup_calls);
}

test "dispatch_setup rejects NULL arguments" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));

    var setup: c.Ra8UsbSetup = .{};
    var handler: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_dispatch_setup(null, &handler));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_dispatch_setup(&setup, null));
}

test "get_class_count / get_*_descriptor reject NULL output" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_get_class_count(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_get_device_descriptor(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_get_config_descriptor(null));
}

test "step pumps state machine without tripping a state guard" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    for (0..t_iface_sweep_max) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_step());
    }
}

test "close walks registered classes and calls each close hook" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&cdc_layer));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&hid_layer));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&msc_layer));

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_close());
    try std.testing.expectEqual(@as(u32, 1), cdc_state.close_calls);
    try std.testing.expectEqual(@as(u32, 1), hid_state.close_calls);
    try std.testing.expectEqual(@as(u32, 1), msc_state.close_calls);

    var count: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_composite_get_class_count(&count));
}

test "composite MC/DC: init speed / class-callback OR chain" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_composite_init(@as(c.Ra8UsbSpeed, 9)),
    );

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_composite_register_class(&cdc_layer));

    var bad = hid_layer;
    bad.init = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_register_class(&bad));

    bad = hid_layer;
    bad.handle_setup = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_register_class(&bad));

    bad = hid_layer;
    bad.close = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_composite_register_class(&bad));
}
