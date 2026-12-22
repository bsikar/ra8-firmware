//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ThreadX + USBX HID boot-mouse demo for EK-RA8D2 (USB-FS).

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

const UxSlaveClassHidEvent = extern struct {
    ux_device_class_hid_event_report_id: u32 = 0,
    ux_device_class_hid_event_report_type: u32 = 0,
    ux_device_class_hid_event_length: u32 = 0,
    ux_device_class_hid_event_buffer: [32]u8 = @splat(0),
};

const UxSlaveClassHidParameter = extern struct {
    ux_slave_class_hid_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_hid_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_device_class_hid_parameter_report_address: [*]u8,
    ux_device_class_hid_parameter_report_id: u32 = 0,
    ux_device_class_hid_parameter_report_length: u32 = 0,
    ux_device_class_hid_parameter_callback: ?*const fn (?*anyopaque, *UxSlaveClassHidEvent) callconv(.c) u32 = null,
    ux_device_class_hid_parameter_get_callback: ?*const fn (?*anyopaque, *UxSlaveClassHidEvent) callconv(.c) u32 = null,
};

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;
const k_ra8_err_invalid_state: u16 = 260;

const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_role_device: u8 = 0;
const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_device_port_fs: u8 = 0;
const k_ra8_usb_class_hid: u8 = 2;
const k_ra8_usb_desc_hid_protocol_mouse: u8 = 2;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const UX_SUCCESS: u32 = 0;
const UX_DEVICE_CLASS_HID_REPORT_TYPE_INPUT: u32 = 1;

const k_demo_thread_stack: u32 = 4096;
const k_demo_usbx_pool_bytes: u32 = 32768;
const k_demo_jiggle_period_ticks: u32 = 100;

const k_demo_hid_report_bytes: usize = 3;
const k_demo_hid_idx_buttons: usize = 0;
const k_demo_hid_idx_dx: usize = 1;
const k_demo_hid_idx_dy: usize = 2;

const DemoPhase = enum(u8) {
    right = 0,
    down = 1,
    left = 2,
    up = 3,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
inline fn ra8_board_usb_port_init(port: u8, role: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: u8, role: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_usb_device_compose(cfg: *const Ra8UsbDeviceCfg, fw: *Ra8UsbDeviceFrameworks) callconv(.c) u16;
extern fn ra8_usb_device_open(cfg: *const Ra8UsbDeviceOpenCfg) callconv(.c) u16;
extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) u16;
extern fn ux_device_port_stack_ops() callconv(.c) ?*const anyopaque;
extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16;
extern fn _ux_device_class_hid_entry(command: ?*anyopaque) callconv(.c) u32;
extern fn _ux_device_class_hid_event_set(hid: ?*anyopaque, hid_event: *UxSlaveClassHidEvent) callconv(.c) u32;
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

const s_hid_driver = Ra8UsbDeviceClassDriver{
    .name = "ux_slave_class_hid",
    .entry = _ux_device_class_hid_entry,
};

var s_demo_thread = TxThread{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [k_demo_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_hid_class: ?*anyopaque = null;

pub export var g_usb_hid_match: u32 = 0;
pub export var g_usb_hid_mismatch: u32 = 0;

var s_report_descriptor = [_]u8{
    0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x09, 0x01,
    0xA1, 0x00, 0x05, 0x09, 0x19, 0x01, 0x29, 0x03,
    0x15, 0x00, 0x25, 0x01, 0x95, 0x03, 0x75, 0x01,
    0x81, 0x02, 0x95, 0x01, 0x75, 0x05, 0x81, 0x03,
    0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x15, 0x81,
    0x25, 0x7F, 0x75, 0x08, 0x95, 0x02, 0x81, 0x06,
    0xC0, 0xC0,
};

var s_device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_language_id_framework_len: u32 = 0;

const k_demo_usb_dev = Ra8UsbDescDevice{
    .vid = 0x1209,
    .pid = 0x0001,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "EK-RA8D2 HID Mouse",
    .serial = "00000001",
    .langid = 0,
    .max_power_ma = 100,
    .self_powered = false,
    .remote_wakeup = false,
};

const k_demo_usb_hid = Ra8UsbDescHid{
    .in_ep = 0x81,
    .data_bytes = 8,
    .poll_interval_ms = 10,
    .report_bytes = s_report_descriptor.len,
    .boot_interface = true,
    .protocol = k_ra8_usb_desc_hid_protocol_mouse,
};

fn demoHidActivate(hid_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &s_hid_class).* = hid_instance;
}

fn demoHidDeactivate(hid_instance: ?*anyopaque) callconv(.c) void {
    _ = hid_instance;
    @as(*volatile ?*anyopaque, &s_hid_class).* = null;
}

fn demoHidGetCallback(hid: ?*anyopaque, hid_event: *UxSlaveClassHidEvent) callconv(.c) u32 {
    _ = hid;
    hid_event.ux_device_class_hid_event_length = k_demo_hid_report_bytes;
    hid_event.ux_device_class_hid_event_report_id = 0;
    hid_event.ux_device_class_hid_event_report_type = UX_DEVICE_CLASS_HID_REPORT_TYPE_INPUT;
    hid_event.ux_device_class_hid_event_buffer[k_demo_hid_idx_buttons] = 0;
    hid_event.ux_device_class_hid_event_buffer[k_demo_hid_idx_dx] = 0;
    hid_event.ux_device_class_hid_event_buffer[k_demo_hid_idx_dy] = 0;
    return UX_SUCCESS;
}

fn demoBuildJiggle(phase: DemoPhase, report: *[32]u8) void {
    const step: i8 = 4;
    const neg: i8 = -4;
    var dx: i8 = 0;
    var dy: i8 = 0;
    switch (phase) {
        .right => dx = step,
        .down => dy = step,
        .left => dx = neg,
        .up => dy = neg,
    }
    report[k_demo_hid_idx_buttons] = 0;
    report[k_demo_hid_idx_dx] = @bitCast(dx);
    report[k_demo_hid_idx_dy] = @bitCast(dy);
}

fn demoUsbBuildFrameworks() u16 {
    const functions = [_]Ra8UsbClass{.{
        .kind = k_ra8_usb_class_hid,
        .payload = .{ .hid = k_demo_usb_hid },
    }};
    const cfg = Ra8UsbDeviceCfg{
        .desc = &k_demo_usb_dev,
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

fn demoUsbOpen() u16 {
    if (demoUsbBuildFrameworks() != k_ra8_ok) return k_ra8_err_invalid_arg;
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
    var hid_params = UxSlaveClassHidParameter{
        .ux_slave_class_hid_instance_activate = demoHidActivate,
        .ux_slave_class_hid_instance_deactivate = demoHidDeactivate,
        .ux_device_class_hid_parameter_report_address = &s_report_descriptor,
        .ux_device_class_hid_parameter_report_id = 0,
        .ux_device_class_hid_parameter_report_length = s_report_descriptor.len,
        .ux_device_class_hid_parameter_callback = null,
        .ux_device_class_hid_parameter_get_callback = demoHidGetCallback,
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
        .class_driver = &s_hid_driver,
        .class_param = &hid_params,
    };
    return ra8_usb_device_open(&cfg);
}

fn demoJiggleSend(phase: *DemoPhase) void {
    const hid = @as(*const volatile ?*anyopaque, &s_hid_class).* orelse {
        @as(*volatile u32, &g_usb_hid_mismatch).* +%= 1;
        return;
    };
    var hid_event = UxSlaveClassHidEvent{
        .ux_device_class_hid_event_report_id = 0,
        .ux_device_class_hid_event_report_type = UX_DEVICE_CLASS_HID_REPORT_TYPE_INPUT,
        .ux_device_class_hid_event_length = k_demo_hid_report_bytes,
    };
    demoBuildJiggle(phase.*, &hid_event.ux_device_class_hid_event_buffer);
    const status: u16 = if (_ux_device_class_hid_event_set(hid, &hid_event) == UX_SUCCESS) k_ra8_ok else k_ra8_err_invalid_state;
    if (status == k_ra8_ok) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        phase.* = @fromBackingInt(@intCast((@backingInt(phase.*) + 1) % 4));
        @as(*volatile u32, &g_usb_hid_match).* +%= 1;
    } else {
        @as(*volatile u32, &g_usb_hid_mismatch).* +%= 1;
    }
}

fn demoWorker(arg: u32) callconv(.c) void {
    _ = arg;
    if (demoUsbOpen() != k_ra8_ok) return;
    if (ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs) != k_ra8_ok) return;
    if (ra8_usb_device_attach(k_ra8_usb_speed_fs, true) != k_ra8_ok) return;
    var phase: DemoPhase = .right;
    while (true) {
        if (@as(*const volatile ?*anyopaque, &s_hid_class).* == null) {
            _ = _tx_thread_sleep(k_demo_jiggle_period_ticks);
            continue;
        }
        demoJiggleSend(&phase);
        _ = _tx_thread_sleep(k_demo_jiggle_period_ticks);
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    var thread_name = "usb_hid_device".*;
    _ = first_unused_memory;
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
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
}
