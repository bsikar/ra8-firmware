//! USB self-loop: HS host CDC-echoes off an FS CDC-ACM device.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const steps = @import("usb_selftest_cdc_steps.zig");

const k_dev_step_class: u32 = 2;
const k_dev_step_dcd: u32 = 3;
const k_dev_step_attach: u32 = 4;
const k_dev_step_echo: u32 = 5;

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_device_stack: [app_cfg.k_cdc_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_host_stack: [app_cfg.k_cdc_host_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [app_cfg.k_cdc_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_cdc_acm: ?*anyopaque = null;
var s_cdc_active_sem: [abi.k_tx_sem_bytes]u8 align(4) = @splat(0);
var s_echo_buf: [app_cfg.k_cdc_echo_buf]u8 = @splat(0);

var s_dbg_dev_echo_calls: u32 = 0;
var s_dbg_dev_last_len: u32 = 0;
var s_dbg_dev_step: u32 = 0;
var s_dbg_dev_err: u32 = 0;

var s_device_framework_fs: [256]u8 = @splat(0);
var s_string_framework: [256]u8 = @splat(0);
var s_language_id_framework: [4]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework_len: u32 = 0;
var s_language_id_framework_len: u32 = 0;

var s_sem_name = "cdc_active".*;
var s_dev_name = "cdc_device".*;
var s_host_name = "cdc_host".*;

const k_usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0017,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 CDC ECHO",
    .serial = "00000013",
    .langid = abi.k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};

const k_usb_cdc: abi.DescCdcAcm = .{
    .notify_ep = 0x83,
    .notify_bytes = 8,
    .notify_interval_ms = 255,
    .out_ep = 0x02,
    .in_ep = 0x81,
    .data_bytes = 64,
};

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &s_tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn cdcActivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &s_cdc_acm).* = cdc_instance;
    abi.markDeviceConfigured();
    _ = abi._txe_semaphore_put(&s_cdc_active_sem);
}

fn cdcDeactivate(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &s_cdc_acm).* = null;
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.k_ra8_usb_class_cdc_acm, .payload = .{ .cdc_acm = k_usb_cdc } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &k_usb_dev, .classes = &funcs, .class_count = 1 };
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
    var params: abi.CdcAcmParam = .{ .activate = cdcActivate, .deactivate = cdcDeactivate };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = app_cfg.k_cdc_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.k_cdc_driver,
        .class_param = &params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn echoIter(cdc: ?*anyopaque) void {
    abi.markDeviceConfigured();
    var n: u32 = 0;
    if (abi._ux_device_class_cdc_acm_read(cdc, &s_echo_buf, s_echo_buf.len, &n) != abi.k_ux_success) {
        _ = abi._tx_thread_sleep(1);
        return;
    }
    if (n == 0) return;
    if (abi._ux_device_class_cdc_acm_write(cdc, &s_echo_buf, n, &n) != abi.k_ux_success) return;
    @as(*volatile u32, &s_dbg_dev_echo_calls).* += 1;
    @as(*volatile u32, &s_dbg_dev_last_len).* = n;
    _ = abi.ra8_board_led_toggle(abi.k_ra8_board_led1);
}

fn cdcDeviceWorker(_: u32) callconv(.c) void {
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
    while (true) {
        const cdc = @as(*volatile ?*anyopaque, &s_cdc_acm).*;
        if (cdc == null) {
            _ = abi._txe_semaphore_get(&s_cdc_active_sem, abi.k_tx_wait_forever);
            continue;
        }
        @as(*volatile u32, &s_dbg_dev_step).* = k_dev_step_echo;
        echoIter(cdc);
    }
}

export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = abi._txe_semaphore_create(&s_cdc_active_sem, &s_sem_name, 0, abi.k_tx_sem_bytes);
    _ = abi._txe_thread_create(&s_device_thread, &s_dev_name, cdcDeviceWorker, 0, &s_device_stack, app_cfg.k_cdc_thread_stack, app_cfg.k_cdc_dev_priority, app_cfg.k_cdc_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, &s_host_name, steps.cdcHostWorker, 0, &s_host_stack, app_cfg.k_cdc_host_stack, app_cfg.k_cdc_host_priority, app_cfg.k_cdc_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = app_cfg.k_cdc_baud,
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "cdc.hs_vbus") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
