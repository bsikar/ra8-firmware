//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-world-only fw_rtos + ra8_usb_core CDC ACM echo for EK-RA8D2 (USB-FS).

const core = @import("fw_core");
const example_helpers = @import("example_helpers");
const usb_rt = @import("ra8_usb_core_runtime");
const ux_dcd = @import("ux_dcd_ra8_usb");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");

const TxThread = extern struct {
    words: [44]u32 = @splat(0),
};

const TxSemaphore = extern struct {
    words: [7]u32 = @splat(0),
};

const Ra8UsbDescDevice = extern struct {
    vid: u16 = 0,
    pid: u16 = 0,
    bcd_device: u16 = 0,
    manufacturer: [*:0]const u8,
    product: [*:0]const u8,
    serial: [*:0]const u8,
    langid: u16 = 0,
    max_power_ma: u16 = 0,
    self_powered: bool = false,
    remote_wakeup: bool = false,
};

const Ra8UsbDescCdcAcm = extern struct {
    notify_ep: u8 = 0,
    notify_bytes: u16 = 0,
    notify_interval_ms: u8 = 0,
    out_ep: u8 = 0,
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const Ra8UsbDescHid = extern struct {
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    poll_interval_ms: u8 = 0,
    report_bytes: u16 = 0,
    boot_interface: bool = false,
    protocol: u8 = 0,
};

const Ra8UsbDescMsc = extern struct {
    in_ep: u8 = 0,
    out_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const Ra8UsbDescDfu = extern struct {
    can_download: bool = false,
    can_upload: bool = false,
    manifestation_tolerant: bool = false,
    will_detach: bool = false,
    dfu_mode: bool = false,
    detach_timeout_ms: u16 = 0,
    transfer_bytes: u16 = 0,
    bcd_dfu: u16 = 0,
};

const Ra8UsbClass = extern struct {
    kind: u8 = 0,
    payload: extern union {
        cdc_acm: Ra8UsbDescCdcAcm,
        hid: Ra8UsbDescHid,
        msc: Ra8UsbDescMsc,
        dfu: Ra8UsbDescDfu,
    },
};

const Ra8UsbDeviceCfg = extern struct {
    desc: *const Ra8UsbDescDevice,
    classes: [*]const Ra8UsbClass,
    class_count: u8 = 0,
};

const Ra8UsbDeviceFrameworks = extern struct {
    device: [*]u8,
    device_cap: u32 = 0,
    device_len: u32 = 0,
    strings: [*]u8,
    strings_cap: u32 = 0,
    strings_len: u32 = 0,
    langid: [*]u8,
    langid_cap: u32 = 0,
    langid_len: u32 = 0,
};

const Ra8UsbDeviceClassDriver = extern struct {
    name: [*:0]const u8,
    entry: ?*const fn (?*anyopaque) callconv(.c) u32 = null,
};

const Ra8UsbDeviceOpenCfg = extern struct {
    port: u8 = 0,
    configuration: u8 = 0,
    interface: u8 = 0,
    pool_bytes: u32 = 0,
    pool: ?*anyopaque = null,
    device_cfg: ?*const Ra8UsbDeviceCfg = null,
    frameworks: ?*Ra8UsbDeviceFrameworks = null,
    hs_device_framework: ?[*]u8 = null,
    ops: ?*const anyopaque = null,
    class_driver: ?*const Ra8UsbDeviceClassDriver = null,
    class_param: ?*anyopaque = null,
    error_cb: ?*const fn (u32, u32, u32) callconv(.c) void = null,
    hs_device_framework_len: u32 = 0,
};

const UxSlaveClassCdcAcmParameter = extern struct {
    ux_slave_class_cdc_acm_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_cdc_acm_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_cdc_acm_parameter_change: ?*const fn (?*anyopaque) callconv(.c) void = null,
};

const DemoDiag = extern struct {
    loop_iter: u32 = 0,
    loop_cdc_null: u32 = 0,
    loop_pre_read: u32 = 0,
    loop_post_read: u32 = 0,
    loop_read_ok: u32 = 0,
    loop_read_zero: u32 = 0,
    loop_pre_write: u32 = 0,
    loop_post_write: u32 = 0,
};

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;

const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_role_device: u8 = 0;
const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_device_port_fs: u8 = 0;
const k_ra8_usb_class_cdc_acm: u8 = 1;
const k_ra8_usb_desc_langid_en_us: u16 = 0x0409;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const TX_WAIT_FOREVER: u32 = 0xFFFF_FFFF;
const UX_DEVICE_CONFIGURED: u32 = 3;

const demo_thread_stack: u32 = 8192;
const demo_usbx_pool_bytes: u32 = 32768;
const demo_idle_ticks: u32 = 1;

fn ux_device_port_stack_ops() ?*const anyopaque {
    return @ptrCast(ux_dcd.ux_device_port_stack_ops());
}
const ux_dcd_ra8_usb_initialize = ux_dcd.ux_dcd_ra8_usb_initialize;
const ux_dcd_ra8_usb_auto_echo_enable = ux_dcd.ux_dcd_ra8_usb_auto_echo_enable;
fn _ux_device_class_cdc_acm_entry(command: ?*anyopaque) callconv(.c) u32 {
    return usb_rt.cdc_hid._ux_device_class_cdc_acm_entry(@ptrCast(@alignCast(command)));
}

const cdc_driver_val = Ra8UsbDeviceClassDriver{
    .name = "ux_slave_class_cdc_acm",
    .entry = _ux_device_class_cdc_acm_entry,
};

var demo_thread = TxThread{};
var demo_stack: [demo_thread_stack]u8 align(8) = @splat(0);
var usbx_pool: [demo_usbx_pool_bytes]u8 align(8) = @splat(0);
var cdc_acm_val: ?*anyopaque = null;
var cdc_active_sem = TxSemaphore{};
pub export var s_demo_diag = DemoDiag{};

var device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework_len: u32 = 0;
var language_id_framework_len: u32 = 0;

const demo_usb_device = Ra8UsbDescDevice{
    .vid = 0x1209,
    .pid = 0x000A,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "EK-RA8D2 CDC Echo!",
    .serial = "00000001",
    .langid = k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
    .self_powered = false,
    .remote_wakeup = false,
};

const demo_usb_cdc = Ra8UsbDescCdcAcm{
    .notify_ep = 0x83,
    .notify_bytes = 8,
    .notify_interval_ms = 255,
    .out_ep = 0x02,
    .in_ep = 0x81,
    .data_bytes = 64,
};

fn pinConfiguredState() void {
    if (usb_rt.system.slave()) |slave| {
        slave.ux_system_slave_device.ux_slave_device_state = UX_DEVICE_CONFIGURED;
    }
}

fn demoUsdBuildFrameworks() u16 {
    const functions = [_]Ra8UsbClass{.{
        .kind = k_ra8_usb_class_cdc_acm,
        .payload = .{ .cdc_acm = demo_usb_cdc },
    }};
    const cfg = Ra8UsbDeviceCfg{
        .desc = &demo_usb_device,
        .classes = &functions,
        .class_count = 1,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const err = usb_pal.abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn demoCdcActivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &cdc_acm_val).* = cdc_instance;
    pinConfiguredState();
    _ = example_helpers.usb_api._txe_semaphore_put(&cdc_active_sem);
    ux_dcd_ra8_usb_auto_echo_enable(2, 1);
}

fn demoCdcDeactivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    _ = cdc_instance;
    @as(*volatile ?*anyopaque, &cdc_acm_val).* = null;
}

fn demoUsbOpen() u16 {
    if (demoUsdBuildFrameworks() != k_ra8_ok) return k_ra8_err_invalid_arg;
    var fw = Ra8UsbDeviceFrameworks{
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
    var cdc_params = UxSlaveClassCdcAcmParameter{
        .ux_slave_class_cdc_acm_instance_activate = demoCdcActivate,
        .ux_slave_class_cdc_acm_instance_deactivate = demoCdcDeactivate,
        .ux_slave_class_cdc_acm_parameter_change = null,
    };
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = demo_usbx_pool_bytes,
        .pool = &usbx_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = ux_device_port_stack_ops(),
        .class_driver = &cdc_driver_val,
        .class_param = &cdc_params,
    };
    return usb_pal.abi.ra8_usb_device_open(&cfg);
}

fn demoWorker(arg: u32) callconv(.c) void {
    _ = arg;
    if (demoUsbOpen() != k_ra8_ok) return;
    if (ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs) != k_ra8_ok) return;
    if (hal.abi.ra8_usb_device_attach(k_ra8_usb_speed_fs, true) != k_ra8_ok) return;
    while (true) {
        @as(*volatile u32, &s_demo_diag.loop_iter).* +%= 1;
        if (@as(*const volatile ?*anyopaque, &cdc_acm_val).* == null) {
            @as(*volatile u32, &s_demo_diag.loop_cdc_null).* +%= 1;
            _ = example_helpers.usb_api._txe_semaphore_get(&cdc_active_sem, TX_WAIT_FOREVER);
            continue;
        }
        _ = example_helpers.usb_api._tx_thread_sleep(demo_idle_ticks);
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    var sem_name = "cdc_active".*;
    var thread_name = "usb_cdc_echo".*;
    _ = first_unused_memory;
    _ = example_helpers.usb_api._txe_semaphore_create(&cdc_active_sem, &sem_name, 0, @sizeOf(TxSemaphore));
    _ = example_helpers.usb_api._txe_thread_create(
        &demo_thread,
        &thread_name,
        demoWorker,
        0,
        &demo_stack,
        demo_thread_stack,
        8,
        8,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    );
}

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bringup_cfg = board.bringup.Cfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (hal.abi.ra8_cgc_usbfs_clock_enable() != k_ra8_ok) demoPanicHalt();
    if (board.usb.portInit(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) demoPanicHalt();
    core.log.init();
    core.log.emitInfo("TZSECONLY", "tz_secure_only_usb_fs boot, CGC PLL2 enable OK");
    hal.isr.enableGlobals();
    example_helpers.usb_api._tx_initialize_kernel_enter();
}
