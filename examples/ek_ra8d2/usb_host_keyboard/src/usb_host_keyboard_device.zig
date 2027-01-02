//! ra8_usb_core HID boot-keyboard device worker for usb_host_keyboard.

const rtos_rt = @import("rtos_runtime");
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");

const kbd_keys = [5]u8{ 0x15, 0x04, 0x25, 0x07, 0x1F };

var device_thread: rtos_rt.Thread = .{};
var device_stack: [abi.hid_thread_stack]u8 align(8) = undefined;
var usb_pool: [abi.hid_usb_pool_bytes]u8 align(4) = undefined;
var hid_class: ?*anyopaque = null;
var device_thread_name: [11]u8 = "hid_device\x00".*;

pub var active_sem_ptr: ?*rtos_rt.RtSemaphore = null;

var dbg_dev_sent: u32 = 0;
var dbg_dev_step: u32 = 0;
var dbg_dev_err: u32 = 0;

const report_descriptor = [_]u8{
    0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x05, 0x07,
    0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01,
    0x75, 0x01, 0x95, 0x08, 0x81, 0x02, 0x95, 0x01,
    0x75, 0x08, 0x81, 0x01, 0x95, 0x06, 0x75, 0x08,
    0x15, 0x00, 0x25, 0x65, 0x05, 0x07, 0x19, 0x00,
    0x29, 0x65, 0x81, 0x00, 0xC0,
};

var device_framework_fs: [128]u8 = undefined;
var device_framework_len: u32 = 0;
var string_framework: [204]u8 = undefined;
var string_framework_len: u32 = 0;
var language_id_framework: [4]u8 = undefined;
var language_id_framework_len: u32 = 0;

const demo_usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0018,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 HID TEST",
    .serial = "00000013",
    .langid = 0,
    .max_power_ma = 100,
};

const demo_usb_hid: abi.DescHid = .{
    .in_ep = 0x81,
    .data_bytes = 64,
    .poll_interval_ms = 1,
    .report_bytes = report_descriptor.len,
    .boot_interface = true,
    .protocol = abi.ra8_usb_desc_hid_protocol_keyboard,
};

pub fn fillReportBody(out: []u8) void {
    for (1..out.len) |i| out[i] = 0;
    for (kbd_keys, 0..) |kc, i| {
        const idx = app_cfg.hid_key0_idx + i;
        if (idx < out.len) out[idx] = kc;
    }
}

fn pinConfigured() void {
    abi.markDeviceConfigured();
}

fn hidActivate(inst: ?*anyopaque) void {
    const cls_val: *volatile ?*anyopaque = &hid_class;
    cls_val.* = inst;
    pinConfigured();
    if (active_sem_ptr) |sem| {
        sem.release() catch {};
    }
}

fn hidDeactivate(_: ?*anyopaque) void {
    const cls_val: *volatile ?*anyopaque = &hid_class;
    cls_val.* = null;
}

fn hidGetCallback(_: ?*anyopaque, ev: *abi.HidEvent) u32 {
    ev.length = abi.hid_report_len;
    ev.report_id = 0;
    ev.report_type = abi.usb_hid_report_type_input;
    fillReportBody(ev.buffer[0..abi.hid_report_len]);
    ev.buffer[0] = 0;
    return abi.usb_status_ok;
}

fn buildFrameworks() u32 {
    const func: [1]abi.UsbClass = .{.{ .kind = abi.ra8_usb_class_hid, .payload = .{ .hid = demo_usb_hid } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &demo_usb_dev, .classes = &func, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.ok) return err;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return abi.ok;
}

fn hidUsbOpen() u32 {
    if (buildFrameworks() != abi.ok) return abi.invalid_arg;
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .device_len = device_framework_len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .strings_len = string_framework_len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
        .langid_len = language_id_framework_len,
    };
    var hid_params: abi.HidParam = .{
        .activate = hidActivate,
        .deactivate = hidDeactivate,
        .report_address = @constCast(&report_descriptor),
        .report_length = report_descriptor.len,
        .get_callback = hidGetCallback,
    };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = abi.hid_usb_pool_bytes,
        .pool = &usb_pool,
        .frameworks = &fw,
        .ops = abi.usb_device_port_stack_ops(),
        .class_driver = &abi.hid_driver,
        .class_param = &hid_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn sendIter(seq: *u32) void {
    pinConfigured();
    var ev: abi.HidEvent = .{
        .report_id = 0,
        .report_type = abi.usb_hid_report_type_input,
        .length = abi.hid_report_len,
    };
    fillReportBody(ev.buffer[0..abi.hid_report_len]);
    ev.buffer[0] = @intCast(seq.* & 0xFF);
    const cls_val: *const volatile ?*anyopaque = &hid_class;
    if (cls_val.*) |cls| {
        if (abi.usb_hid_event_set(cls, &ev) == abi.usb_status_ok) {
            seq.* += 1;
            const sent: *volatile u32 = &dbg_dev_sent;
            sent.* += 1;
            _ = abi.ra8_board_led_toggle(abi.ra8_board_led1);
        }
    }
    rtos_rt.sleepTicks(1);
}

fn deviceWorker(_: usize) void {
    const err_val: *volatile u32 = &dbg_dev_err;
    const step: *volatile u32 = &dbg_dev_step;
    var e = hidUsbOpen();
    if (e != abi.ok) {
        err_val.* = e;
        return;
    }
    step.* = 2;
    e = abi.usb_dcd_init(abi.ra8_usb_speed_fs);
    if (e != abi.ok) {
        err_val.* = e;
        return;
    }
    step.* = 3;
    e = abi.ra8_usb_device_attach(abi.ra8_usb_speed_fs, true);
    if (e != abi.ok) {
        err_val.* = e;
        return;
    }
    step.* = 4;

    var seq: u32 = 0;
    const cls_val: *const volatile ?*anyopaque = &hid_class;
    while (true) {
        if (cls_val.* == null) {
            if (active_sem_ptr) |sem| {
                sem.acquire(rtos_rt.wait_forever) catch {};
            }
            continue;
        }
        step.* = 5;
        sendIter(&seq);
    }
}

pub fn createDeviceThread() void {
    device_thread.spawn(.{ .name = "hid_device", .entry = &deviceWorker, .stack = &device_stack, .priority = abi.hid_dev_priority }) catch {};
}
