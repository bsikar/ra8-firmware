//! USBX HID boot-keyboard device worker for usb_host_keyboard.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");

const k_kbd_keys = [5]u8{ 0x15, 0x04, 0x25, 0x07, 0x1F };

var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = undefined;
var s_device_stack: [abi.k_hid_thread_stack]u8 align(8) = undefined;
var s_usbx_pool: [abi.k_hid_usbx_pool_bytes]u8 align(4) = undefined;
var s_hid_class: ?*anyopaque = null;
var s_device_thread_name: [11]u8 = "hid_device\x00".*;

pub var g_active_sem_ptr: ?*anyopaque = null;

var s_dbg_dev_sent: u32 = 0;
var s_dbg_dev_step: u32 = 0;
var s_dbg_dev_err: u32 = 0;

var s_report_descriptor = [_]u8{
    0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x05, 0x07,
    0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01,
    0x75, 0x01, 0x95, 0x08, 0x81, 0x02, 0x95, 0x01,
    0x75, 0x08, 0x81, 0x01, 0x95, 0x06, 0x75, 0x08,
    0x15, 0x00, 0x25, 0x65, 0x05, 0x07, 0x19, 0x00,
    0x29, 0x65, 0x81, 0x00, 0xC0,
};

var s_device_framework_fs: [128]u8 = undefined;
var s_device_framework_len: u32 = 0;
var s_string_framework: [204]u8 = undefined;
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [4]u8 = undefined;
var s_language_id_framework_len: u32 = 0;

const k_demo_usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0018,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 HID TEST",
    .serial = "00000013",
    .langid = 0,
    .max_power_ma = 100,
};

const k_demo_usb_hid: abi.DescHid = .{
    .in_ep = 0x81,
    .data_bytes = 64,
    .poll_interval_ms = 1,
    .report_bytes = s_report_descriptor.len,
    .boot_interface = true,
    .protocol = abi.k_ra8_usb_desc_hid_protocol_keyboard,
};

pub fn fillReportBody(out: []u8) void {
    for (1..out.len) |i| out[i] = 0;
    for (k_kbd_keys, 0..) |kc, i| {
        const idx = app_cfg.k_hid_key0_idx + i;
        if (idx < out.len) out[idx] = kc;
    }
}

fn pinConfigured() void {
    const p_slave: *const volatile ?*align(4) anyopaque = &abi._ux_system_slave;
    if (p_slave.*) |slave| {
        const state_ptr: *volatile u32 = @ptrFromInt(@intFromPtr(slave) + 32);
        state_ptr.* = abi.k_ux_device_configured;
    }
}

fn hidActivate(inst: ?*anyopaque) callconv(.c) void {
    const p_cls: *volatile ?*anyopaque = &s_hid_class;
    p_cls.* = inst;
    pinConfigured();
    if (g_active_sem_ptr) |sem| {
        _ = abi._txe_semaphore_put(sem);
    }
}

fn hidDeactivate(_: ?*anyopaque) callconv(.c) void {
    const p_cls: *volatile ?*anyopaque = &s_hid_class;
    p_cls.* = null;
}

fn hidGetCallback(_: ?*anyopaque, ev: *abi.HidEvent) callconv(.c) u32 {
    ev.length = abi.k_hid_report_len;
    ev.report_id = 0;
    ev.report_type = abi.k_ux_hid_report_type_input;
    fillReportBody(ev.buffer[0..abi.k_hid_report_len]);
    ev.buffer[0] = 0;
    return abi.k_ux_success;
}

fn buildFrameworks() u32 {
    const func: [1]abi.UsbClass = .{.{ .kind = abi.k_ra8_usb_class_hid, .payload = .{ .hid = k_demo_usb_hid } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &k_demo_usb_dev, .classes = &func, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.k_ra8_ok) return err;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return abi.k_ra8_ok;
}

fn hidUsbOpen() u32 {
    if (buildFrameworks() != abi.k_ra8_ok) return abi.k_ra8_err_invalid_arg;
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .device_len = s_device_framework_len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .strings_len = s_string_framework_len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
        .langid_len = s_language_id_framework_len,
    };
    var hid_params: abi.HidParam = .{
        .activate = hidActivate,
        .deactivate = hidDeactivate,
        .report_address = &s_report_descriptor,
        .report_length = s_report_descriptor.len,
        .get_callback = hidGetCallback,
    };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = abi.k_hid_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.k_hid_driver,
        .class_param = &hid_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn sendIter(seq: *u32) void {
    pinConfigured();
    var ev: abi.HidEvent = .{
        .report_id = 0,
        .report_type = abi.k_ux_hid_report_type_input,
        .length = abi.k_hid_report_len,
    };
    fillReportBody(ev.buffer[0..abi.k_hid_report_len]);
    ev.buffer[0] = @intCast(seq.* & 0xFF);
    const p_cls: *const volatile ?*anyopaque = &s_hid_class;
    if (p_cls.*) |cls| {
        if (abi._ux_device_class_hid_event_set(cls, &ev) == abi.k_ux_success) {
            seq.* += 1;
            const p_sent: *volatile u32 = &s_dbg_dev_sent;
            p_sent.* += 1;
            _ = abi.ra8_board_led_toggle(abi.k_ra8_board_led1);
        }
    }
    _ = abi._tx_thread_sleep(1);
}

fn deviceWorker(_: u32) callconv(.c) void {
    const p_err: *volatile u32 = &s_dbg_dev_err;
    const p_step: *volatile u32 = &s_dbg_dev_step;
    var e = hidUsbOpen();
    if (e != abi.k_ra8_ok) {
        p_err.* = e;
        return;
    }
    p_step.* = 2;
    e = abi.ux_dcd_ra8_usb_initialize(abi.k_ra8_usb_speed_fs);
    if (e != abi.k_ra8_ok) {
        p_err.* = e;
        return;
    }
    p_step.* = 3;
    e = abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true);
    if (e != abi.k_ra8_ok) {
        p_err.* = e;
        return;
    }
    p_step.* = 4;

    var seq: u32 = 0;
    const p_cls: *const volatile ?*anyopaque = &s_hid_class;
    while (true) {
        if (p_cls.* == null) {
            if (g_active_sem_ptr) |sem| {
                _ = abi._txe_semaphore_get(sem, abi.k_tx_wait_forever);
            }
            continue;
        }
        p_step.* = 5;
        sendIter(&seq);
    }
}

pub fn createDeviceThread() void {
    _ = abi._txe_thread_create(
        &s_device_thread,
        @ptrCast(&s_device_thread_name),
        deviceWorker,
        0,
        &s_device_stack,
        abi.k_hid_thread_stack,
        abi.k_hid_dev_priority,
        abi.k_hid_dev_priority,
        abi.k_tx_no_time_slice,
        abi.k_tx_auto_start,
        abi.k_tx_thread_bytes,
    );
}
