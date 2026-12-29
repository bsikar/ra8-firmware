//! USB self-loop: HS host verifies FS HID input reports.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");
const con = @import("usb_selftest_hid_console.zig");
const host = @import("usb_selftest_hid_host.zig");

const dev_step_class: u32 = 2;
const dev_step_dcd: u32 = 3;
const dev_step_attach: u32 = 4;
const dev_step_send: u32 = 5;

var tx_kernel_up: bool = false;
var device_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var device_stack: [abi.hid_thread_stack]u8 align(8) = @splat(0);
var host_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var host_stack: [abi.hid_host_stack]u8 align(8) = @splat(0);
var usbx_pool: [abi.hid_usbx_pool_bytes]u8 align(8) = @splat(0);
var hid_class: ?*anyopaque = null;
var hid_active_sem: [abi.tx_sem_bytes]u8 align(4) = @splat(0);

var dbg_dev_sent: u32 = 0;
var dbg_dev_step: u32 = 0;
var dbg_dev_err: u32 = 0;

var report_descriptor = [_]u8{
    0x06, 0x00, 0xFF, 0x09, 0x01, 0xA1, 0x01, 0x09, 0x01, 0x15, 0x00,
    0x26, 0xFF, 0x00, 0x75, 0x08, 0x95, 0x08, 0x81, 0x02, 0xC0,
};
var device_framework_fs: [256]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework: [256]u8 = @splat(0);
var string_framework_len: u32 = 0;
var language_id_framework: [4]u8 = @splat(0);
var language_id_framework_len: u32 = 0;

var sem_name = "hid_active".*;
var dev_name = "hid_device".*;
var host_name = "hid_host".*;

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
    .boot_interface = false,
    .protocol = abi.ra8_usb_desc_hid_protocol_none,
};

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn hidActivate(hid_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &hid_class).* = hid_instance;
    abi.markDeviceConfigured();
    _ = tx_rt._tx_semaphore_put(@ptrCast(@alignCast(&hid_active_sem)));
}

fn hidDeactivate(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &hid_class).* = null;
}

fn hidGetCallback(_: ?*anyopaque, hid_event: *abi.HidEvent) callconv(.c) u32 {
    hid_event.length = abi.hid_report_len;
    hid_event.report_id = 0;
    hid_event.report_type = abi.ux_hid_report_type_input;
    con.fillReportBody(hid_event.buffer[0..abi.hid_report_len]);
    hid_event.buffer[app_cfg.hid_seq_idx] = 0;
    return abi.ux_success;
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.ra8_usb_class_hid, .payload = .{ .hid = demo_usb_hid } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &demo_usb_dev, .classes = &funcs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const composed = abi.ra8_usb_device_compose(&cfg, &fw);
    if (composed != abi.ok) return composed;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return abi.ok;
}

fn usbOpen() u32 {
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
    var params: abi.HidParam = .{
        .activate = hidActivate,
        .deactivate = hidDeactivate,
        .report_address = &report_descriptor,
        .report_id = 0,
        .report_length = report_descriptor.len,
        .callback = null,
        .get_callback = hidGetCallback,
    };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = abi.hid_usbx_pool_bytes,
        .pool = &usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.hid_driver,
        .class_param = &params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn sendIter(hid: ?*anyopaque, seq: *u32) void {
    abi.markDeviceConfigured();
    var ev: abi.HidEvent = .{
        .report_id = 0,
        .report_type = abi.ux_hid_report_type_input,
        .length = abi.hid_report_len,
    };
    con.fillReportBody(ev.buffer[0..abi.hid_report_len]);
    ev.buffer[app_cfg.hid_seq_idx] = @truncate(seq.*);
    if (abi._ux_device_class_hid_event_set(hid, &ev) == abi.ux_success) {
        seq.* += 1;
        @as(*volatile u32, &dbg_dev_sent).* += 1;
        _ = abi.ra8_board_led_toggle(abi.ra8_board_led1);
    }
    _ = tx_rt._tx_thread_sleep(1);
}

fn hidDeviceWorker(_: u32) callconv(.c) void {
    var e = usbOpen();
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_class;
    e = abi.ux_dcd_ra8_usb_initialize(abi.ra8_usb_speed_fs);
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_dcd;
    e = abi.ra8_usb_device_attach(abi.ra8_usb_speed_fs, true);
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_attach;
    var seq: u32 = 0;
    while (true) {
        const hid = @as(*volatile ?*anyopaque, &hid_class).*;
        if (hid == null) {
            _ = tx_rt._tx_semaphore_get(@ptrCast(@alignCast(&hid_active_sem)), abi.tx_wait_forever);
            continue;
        }
        @as(*volatile u32, &dbg_dev_step).* = dev_step_send;
        sendIter(hid, &seq);
    }
}

fn txApplicationDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    _ = tx_rt._tx_semaphore_create(@ptrCast(@alignCast(&hid_active_sem)), &sem_name, 0);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&device_thread)), &dev_name, @ptrCast(&hidDeviceWorker), 0, &device_stack, abi.hid_thread_stack, abi.hid_dev_priority, abi.hid_dev_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&host_thread)), &host_name, @ptrCast(&host.hidHostWorker), 0, &host_stack, abi.hid_host_stack, abi.hid_host_priority, abi.hid_host_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.hid_baud,
        .leds_mask = abi.ra8_board_bringup_led1 | abi.ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.ra8_board_usb_port_fs, abi.ra8_board_usb_role_device) != abi.ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "hid.hs_vbus") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
    panicHalt();
}
