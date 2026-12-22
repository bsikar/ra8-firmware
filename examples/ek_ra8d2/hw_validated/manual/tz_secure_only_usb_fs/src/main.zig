//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-world-only ThreadX + USBX CDC ACM echo for EK-RA8D2 (USB-FS).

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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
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

const k_demo_thread_stack: u32 = 8192;
const k_demo_usbx_pool_bytes: u32 = 32768;
const k_demo_idle_ticks: u32 = 1;

extern var _ux_system_slave: ?[*]u8;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_usb_port_init(port: u8, role: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: u8, role: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
extern fn ra8_usb_device_compose(cfg: *const Ra8UsbDeviceCfg, fw: *Ra8UsbDeviceFrameworks) callconv(.c) u16;
extern fn ra8_usb_device_open(cfg: *const Ra8UsbDeviceOpenCfg) callconv(.c) u16;
extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) u16;
extern fn ux_device_port_stack_ops() callconv(.c) ?*const anyopaque;
extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16;
extern fn ux_dcd_ra8_usb_auto_echo_enable(out_pipe: u8, in_pipe: u8) callconv(.c) void;
extern fn _ux_device_class_cdc_acm_entry(command: ?*anyopaque) callconv(.c) u32;
inline fn _tx_initialize_kernel_enter() noreturn {
    const Abi = struct {
        extern fn _tx_initialize_kernel_enter() callconv(.c) void;
    };
    Abi._tx_initialize_kernel_enter();
    while (true) {}
}
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]u8,
    entry_function: ?*const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: ?*anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    thread_control_block_size: u32,
) callconv(.c) u32;
extern fn _txe_semaphore_create(
    semaphore_ptr: *TxSemaphore,
    name_ptr: [*:0]u8,
    initial_count: u32,
    semaphore_control_block_size: u32,
) callconv(.c) u32;
extern fn _txe_semaphore_get(semaphore_ptr: *TxSemaphore, wait_option: u32) callconv(.c) u32;
extern fn _txe_semaphore_put(semaphore_ptr: *TxSemaphore) callconv(.c) u32;

const s_cdc_driver = Ra8UsbDeviceClassDriver{
    .name = "ux_slave_class_cdc_acm",
    .entry = _ux_device_class_cdc_acm_entry,
};

var s_demo_thread = TxThread{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [k_demo_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_cdc_acm: ?*anyopaque = null;
var s_cdc_active_sem = TxSemaphore{};
pub export var s_demo_diag = DemoDiag{};

var s_device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework_len: u32 = 0;
var s_language_id_framework_len: u32 = 0;

const k_demo_usb_device = Ra8UsbDescDevice{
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

const k_demo_usb_cdc = Ra8UsbDescCdcAcm{
    .notify_ep = 0x83,
    .notify_bytes = 8,
    .notify_interval_ms = 255,
    .out_ep = 0x02,
    .in_ep = 0x81,
    .data_bytes = 64,
};

fn pinConfiguredState() void {
    if (_ux_system_slave) |slave| {
        const state_ptr: *volatile u32 = @ptrCast(@alignCast(&slave[32]));
        state_ptr.* = UX_DEVICE_CONFIGURED;
    }
}

fn demoUsdBuildFrameworks() u16 {
    const functions = [_]Ra8UsbClass{.{
        .kind = k_ra8_usb_class_cdc_acm,
        .payload = .{ .cdc_acm = k_demo_usb_cdc },
    }};
    const cfg = Ra8UsbDeviceCfg{
        .desc = &k_demo_usb_device,
        .classes = &functions,
        .class_count = 1,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const err = ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn demoCdcActivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &s_cdc_acm).* = cdc_instance;
    pinConfiguredState();
    _ = _txe_semaphore_put(&s_cdc_active_sem);
    ux_dcd_ra8_usb_auto_echo_enable(2, 1);
}

fn demoCdcDeactivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    _ = cdc_instance;
    @as(*volatile ?*anyopaque, &s_cdc_acm).* = null;
}

fn demoUsbOpen() u16 {
    if (demoUsdBuildFrameworks() != k_ra8_ok) return k_ra8_err_invalid_arg;
    var fw = Ra8UsbDeviceFrameworks{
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
    var cdc_params = UxSlaveClassCdcAcmParameter{
        .ux_slave_class_cdc_acm_instance_activate = demoCdcActivate,
        .ux_slave_class_cdc_acm_instance_deactivate = demoCdcDeactivate,
        .ux_slave_class_cdc_acm_parameter_change = null,
    };
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = k_demo_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = ux_device_port_stack_ops(),
        .class_driver = &s_cdc_driver,
        .class_param = &cdc_params,
    };
    return ra8_usb_device_open(&cfg);
}

fn demoWorker(arg: u32) callconv(.c) void {
    _ = arg;
    if (demoUsbOpen() != k_ra8_ok) return;
    if (ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs) != k_ra8_ok) return;
    if (ra8_usb_device_attach(k_ra8_usb_speed_fs, true) != k_ra8_ok) return;
    while (true) {
        @as(*volatile u32, &s_demo_diag.loop_iter).* +%= 1;
        if (@as(*const volatile ?*anyopaque, &s_cdc_acm).* == null) {
            @as(*volatile u32, &s_demo_diag.loop_cdc_null).* +%= 1;
            _ = _txe_semaphore_get(&s_cdc_active_sem, TX_WAIT_FOREVER);
            continue;
        }
        _ = _tx_thread_sleep(k_demo_idle_ticks);
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    var sem_name = "cdc_active".*;
    var thread_name = "usb_cdc_echo".*;
    _ = first_unused_memory;
    _ = _txe_semaphore_create(&s_cdc_active_sem, &sem_name, 0, @sizeOf(TxSemaphore));
    _ = _txe_thread_create(
        &s_demo_thread,
        &thread_name,
        demoWorker,
        0,
        &s_demo_stack,
        k_demo_thread_stack,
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
    const bringup_cfg = Ra8BoardBringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) demoPanicHalt();
    if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) demoPanicHalt();
    ra8_log_init();
    ra8_log_emit_info("TZSECONLY", "tz_secure_only_usb_fs boot, CGC PLL2 enable OK");
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
}
