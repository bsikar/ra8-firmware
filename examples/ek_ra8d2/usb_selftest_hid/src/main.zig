//! USB self-loop: HS host verifies FS HID input reports.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const con = @import("usb_selftest_hid_console.zig");
const host = @import("usb_selftest_hid_host.zig");

const k_dev_step_class: u32 = 2;
const k_dev_step_dcd: u32 = 3;
const k_dev_step_attach: u32 = 4;
const k_dev_step_send: u32 = 5;

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_device_stack: [abi.k_hid_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_host_stack: [abi.k_hid_host_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [abi.k_hid_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_hid_class: ?*anyopaque = null;
var s_hid_active_sem: [abi.k_tx_sem_bytes]u8 align(4) = @splat(0);

var s_dbg_dev_sent: u32 = 0;
var s_dbg_dev_step: u32 = 0;
var s_dbg_dev_err: u32 = 0;

var s_report_descriptor = [_]u8{
    0x06, 0x00, 0xFF, 0x09, 0x01, 0xA1, 0x01, 0x09, 0x01, 0x15, 0x00,
    0x26, 0xFF, 0x00, 0x75, 0x08, 0x95, 0x08, 0x81, 0x02, 0xC0,
};
var s_device_framework_fs: [256]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework: [256]u8 = @splat(0);
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [4]u8 = @splat(0);
var s_language_id_framework_len: u32 = 0;

var s_sem_name = "hid_active".*;
var s_dev_name = "hid_device".*;
var s_host_name = "hid_host".*;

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
    .boot_interface = false,
    .protocol = abi.k_ra8_usb_desc_hid_protocol_none,
};

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &s_tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn hidActivate(hid_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &s_hid_class).* = hid_instance;
    abi.markDeviceConfigured();
    _ = abi._txe_semaphore_put(&s_hid_active_sem);
}

fn hidDeactivate(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &s_hid_class).* = null;
}

fn hidGetCallback(_: ?*anyopaque, hid_event: *abi.HidEvent) callconv(.c) u32 {
    hid_event.length = abi.k_hid_report_len;
    hid_event.report_id = 0;
    hid_event.report_type = abi.k_ux_hid_report_type_input;
    con.fillReportBody(hid_event.buffer[0..abi.k_hid_report_len]);
    hid_event.buffer[app_cfg.k_hid_seq_idx] = 0;
    return abi.k_ux_success;
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.k_ra8_usb_class_hid, .payload = .{ .hid = k_demo_usb_hid } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &k_demo_usb_dev, .classes = &funcs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const composed = abi.ra8_usb_device_compose(&cfg, &fw);
    if (composed != abi.k_ra8_ok) return composed;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return abi.k_ra8_ok;
}

fn usbOpen() u32 {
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
    var params: abi.HidParam = .{
        .activate = hidActivate,
        .deactivate = hidDeactivate,
        .report_address = &s_report_descriptor,
        .report_id = 0,
        .report_length = s_report_descriptor.len,
        .callback = null,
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
        .class_param = &params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn sendIter(hid: ?*anyopaque, seq: *u32) void {
    abi.markDeviceConfigured();
    var ev: abi.HidEvent = .{
        .report_id = 0,
        .report_type = abi.k_ux_hid_report_type_input,
        .length = abi.k_hid_report_len,
    };
    con.fillReportBody(ev.buffer[0..abi.k_hid_report_len]);
    ev.buffer[app_cfg.k_hid_seq_idx] = @truncate(seq.*);
    if (abi._ux_device_class_hid_event_set(hid, &ev) == abi.k_ux_success) {
        seq.* += 1;
        @as(*volatile u32, &s_dbg_dev_sent).* += 1;
        _ = abi.ra8_board_led_toggle(abi.k_ra8_board_led1);
    }
    _ = abi._tx_thread_sleep(1);
}

fn hidDeviceWorker(_: u32) callconv(.c) void {
    var e = usbOpen();
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &s_dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = k_dev_step_class;
    e = abi.ux_dcd_ra8_usb_initialize(abi.k_ra8_usb_speed_fs);
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &s_dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = k_dev_step_dcd;
    e = abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true);
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &s_dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = k_dev_step_attach;
    var seq: u32 = 0;
    while (true) {
        const hid = @as(*volatile ?*anyopaque, &s_hid_class).*;
        if (hid == null) {
            _ = abi._txe_semaphore_get(&s_hid_active_sem, abi.k_tx_wait_forever);
            continue;
        }
        @as(*volatile u32, &s_dbg_dev_step).* = k_dev_step_send;
        sendIter(hid, &seq);
    }
}

export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = abi._txe_semaphore_create(&s_hid_active_sem, &s_sem_name, 0, abi.k_tx_sem_bytes);
    _ = abi._txe_thread_create(&s_device_thread, &s_dev_name, hidDeviceWorker, 0, &s_device_stack, abi.k_hid_thread_stack, abi.k_hid_dev_priority, abi.k_hid_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, &s_host_name, host.hidHostWorker, 0, &s_host_stack, abi.k_hid_host_stack, abi.k_hid_host_priority, abi.k_hid_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.k_hid_baud,
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "hid.hs_vbus") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
