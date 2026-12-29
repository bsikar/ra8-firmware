//! USB self-loop: HS host CDC-echoes off an FS CDC-ACM device.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");
const steps = @import("usb_selftest_cdc_steps.zig");

const dev_step_class: u32 = 2;
const dev_step_dcd: u32 = 3;
const dev_step_attach: u32 = 4;
const dev_step_echo: u32 = 5;

var tx_kernel_up: bool = false;
var device_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var device_stack: [app_cfg.cdc_thread_stack]u8 align(8) = @splat(0);
var host_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var host_stack: [app_cfg.cdc_host_stack]u8 align(8) = @splat(0);
var usbx_pool: [app_cfg.cdc_usbx_pool_bytes]u8 align(8) = @splat(0);
var cdc_acm_state: ?*anyopaque = null;
var cdc_active_sem: [abi.tx_sem_bytes]u8 align(4) = @splat(0);
var echo_buf: [app_cfg.cdc_echo_buf]u8 = @splat(0);

var dbg_dev_echo_calls: u32 = 0;
var dbg_dev_last_len: u32 = 0;
var dbg_dev_step: u32 = 0;
var dbg_dev_err: u32 = 0;

var device_framework_fs: [256]u8 = @splat(0);
var string_framework: [256]u8 = @splat(0);
var language_id_framework: [4]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework_len: u32 = 0;
var language_id_framework_len: u32 = 0;

var sem_name = "cdc_active".*;
var dev_name = "cdc_device".*;
var host_name = "cdc_host".*;

const usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0017,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 CDC ECHO",
    .serial = "00000013",
    .langid = abi.ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};

const usb_cdc: abi.DescCdcAcm = .{
    .notify_ep = 0x83,
    .notify_bytes = 8,
    .notify_interval_ms = 255,
    .out_ep = 0x02,
    .in_ep = 0x81,
    .data_bytes = 64,
};

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn cdcActivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &cdc_acm_state).* = cdc_instance;
    abi.markDeviceConfigured();
    _ = tx_rt._tx_semaphore_put(@ptrCast(@alignCast(&cdc_active_sem)));
}

fn cdcDeactivate(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &cdc_acm_state).* = null;
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.ra8_usb_class_cdc_acm, .payload = .{ .cdc_acm = usb_cdc } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &usb_dev, .classes = &funcs, .class_count = 1 };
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
    var params: abi.CdcAcmParam = .{ .activate = cdcActivate, .deactivate = cdcDeactivate };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = app_cfg.cdc_usbx_pool_bytes,
        .pool = &usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.cdc_driver,
        .class_param = &params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn echoIter(cdc: ?*anyopaque) void {
    abi.markDeviceConfigured();
    var n: u32 = 0;
    if (abi._ux_device_class_cdc_acm_read(cdc, &echo_buf, echo_buf.len, &n) != abi.ux_success) {
        _ = tx_rt._tx_thread_sleep(1);
        return;
    }
    if (n == 0) return;
    if (abi._ux_device_class_cdc_acm_write(cdc, &echo_buf, n, &n) != abi.ux_success) return;
    @as(*volatile u32, &dbg_dev_echo_calls).* += 1;
    @as(*volatile u32, &dbg_dev_last_len).* = n;
    _ = abi.ra8_board_led_toggle(abi.ra8_board_led1);
}

fn cdcDeviceWorker(_: u32) callconv(.c) void {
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
    while (true) {
        const cdc = @as(*volatile ?*anyopaque, &cdc_acm_state).*;
        if (cdc == null) {
            _ = tx_rt._tx_semaphore_get(@ptrCast(@alignCast(&cdc_active_sem)), abi.tx_wait_forever);
            continue;
        }
        @as(*volatile u32, &dbg_dev_step).* = dev_step_echo;
        echoIter(cdc);
    }
}

fn txApplicationDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    _ = tx_rt._tx_semaphore_create(@ptrCast(@alignCast(&cdc_active_sem)), &sem_name, 0);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&device_thread)), &dev_name, @ptrCast(&cdcDeviceWorker), 0, &device_stack, app_cfg.cdc_thread_stack, app_cfg.cdc_dev_priority, app_cfg.cdc_dev_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&host_thread)), &host_name, @ptrCast(&steps.cdcHostWorker), 0, &host_stack, app_cfg.cdc_host_stack, app_cfg.cdc_host_priority, app_cfg.cdc_host_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = app_cfg.cdc_baud,
        .leds_mask = abi.ra8_board_bringup_led1 | abi.ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.ra8_board_usb_port_fs, abi.ra8_board_usb_role_device) != abi.ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "cdc.hs_vbus") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
    panicHalt();
}
