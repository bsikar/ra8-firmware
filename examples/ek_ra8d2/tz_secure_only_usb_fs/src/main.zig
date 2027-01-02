//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-world-only fw_rtos + ra8_usb_core CDC ACM echo for EK-RA8D2 (USB-FS).

const rtos_rt = @import("rtos_runtime");
const core = @import("fw_core");
const usb_rt = @import("ra8_usb_core_runtime");
const usb_dcd = @import("ra8_usb_dcd");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");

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
    entry: ?*const fn (?*anyopaque) u32 = null,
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
    error_cb: ?*const fn (u32, u32, u32) void = null,
    hs_device_framework_len: u32 = 0,
};

const CdcAcmConfig = usb_rt.types.CdcAcmConfig;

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

const ok: u16 = 0;
const invalid_arg: u16 = 259;

const ra8_board_bringup_led1: u32 = 1;
const ra8_board_usb_port_fs: u8 = 0;
const ra8_board_usb_role_device: u8 = 0;
const ra8_usb_speed_fs: u8 = 0;
const ra8_usb_device_port_fs: u8 = 0;
const ra8_usb_class_cdc_acm: u8 = 1;
const ra8_usb_desc_langid_en_us: u16 = 0x0409;
const ra8_usb_desc_framework_bytes_max: usize = 128;
const ra8_usb_desc_strings_bytes_max: usize = 204;
const ra8_usb_desc_langid_bytes: usize = 2;

const usb_device_configured: u32 = 3;

const demo_thread_stack: u32 = 8192;
const demo_usb_pool_bytes: u32 = 32768;
const demo_idle_ticks: u32 = 1;

fn usbDevicePortStackOps() ?*const anyopaque {
    return @ptrCast(usb_dcd.portStackOps());
}
const usbDcdInit = usb_dcd.ra8UsbDcdInit;
const usbDcdAutoEchoEnable = usb_dcd.ra8UsbDcdAutoEchoEnable;
fn usbCdcAcmClassEntry(command: ?*anyopaque) u32 {
    return usb_rt.cdc_hid.cdcAcmClassEntry(@ptrCast(@alignCast(command)));
}

const cdc_driver_val = Ra8UsbDeviceClassDriver{
    .name = "ra8_usb_class_cdc_acm",
    .entry = usbCdcAcmClassEntry,
};

var demo_thread: rtos_rt.Thread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = @splat(0);
var usb_pool: [demo_usb_pool_bytes]u8 align(8) = @splat(0);
var cdc_acm_val: ?*anyopaque = null;
var cdc_active_sem: rtos_rt.RtSemaphore = .{};
pub export var s_demo_diag = DemoDiag{};

var device_framework_fs: [ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var string_framework: [ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var language_id_framework: [ra8_usb_desc_langid_bytes]u8 = @splat(0);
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
    .langid = ra8_usb_desc_langid_en_us,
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
    if (usb_rt.system.deviceSystem()) |slave| {
        slave.device.state = usb_device_configured;
    }
}

fn demoUsdBuildFrameworks() u16 {
    const functions = [_]Ra8UsbClass{.{
        .kind = ra8_usb_class_cdc_acm,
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
    if (err != ok) return err;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return ok;
}

fn demoCdcActivate(cdc_instance: ?*anyopaque) void {
    @as(*volatile ?*anyopaque, &cdc_acm_val).* = cdc_instance;
    pinConfiguredState();
    cdc_active_sem.release() catch {};
    usbDcdAutoEchoEnable(2, 1);
}

fn demoCdcDeactivate(cdc_instance: ?*anyopaque) void {
    _ = cdc_instance;
    @as(*volatile ?*anyopaque, &cdc_acm_val).* = null;
}

fn demoUsbOpen() u16 {
    if (demoUsdBuildFrameworks() != ok) return invalid_arg;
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
    var cdc_params = CdcAcmConfig{
        .activate = demoCdcActivate,
        .deactivate = demoCdcDeactivate,
        .parameter_change = null,
    };
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = demo_usb_pool_bytes,
        .pool = &usb_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = usbDevicePortStackOps(),
        .class_driver = &cdc_driver_val,
        .class_param = &cdc_params,
    };
    return usb_pal.abi.ra8_usb_device_open(&cfg);
}

fn demoWorker(arg: usize) void {
    _ = arg;
    if (demoUsbOpen() != ok) return;
    if (usbDcdInit(ra8_usb_speed_fs) != ok) return;
    if (hal.abi.ra8_usb_device_attach(ra8_usb_speed_fs, true) != ok) return;
    while (true) {
        @as(*volatile u32, &s_demo_diag.loop_iter).* +%= 1;
        if (@as(*const volatile ?*anyopaque, &cdc_acm_val).* == null) {
            @as(*volatile u32, &s_demo_diag.loop_cdc_null).* +%= 1;
            cdc_active_sem.acquire(rtos_rt.wait_forever) catch {};
            continue;
        }
        rtos_rt.sleepTicks(demo_idle_ticks);
    }
}

fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    cdc_active_sem.init(0) catch {};
    demo_thread.spawn(.{ .name = "usb_cdc_echo", .entry = &demoWorker, .stack = &demo_stack, .priority = 8 }) catch {};
}

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bringup_cfg = board.bringup.Cfg{ .leds_mask = ra8_board_bringup_led1 };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) demoPanicHalt();
    if (hal.abi.ra8_cgc_usbfs_clock_enable() != ok) demoPanicHalt();
    if (board.usb.portInit(ra8_board_usb_port_fs, ra8_board_usb_role_device) != ok) demoPanicHalt();
    core.log.init();
    core.log.emitInfo("TZSECONLY", "tz_secure_only_usb_fs boot, CGC PLL2 enable OK");
    hal.isr.enableGlobals();
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
}
