const core = @import("fw_core");
const usb_rt = @import("ra8_usb_core_runtime");
const ux_dcd = @import("ux_dcd_ra8_usb");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const usb_types = @import("usb_types");
const net_types = @import("net_types");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_invalid_arg: u16 = core.err.invalid_arg;

const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_device_port_fs: u8 = 0;
const k_ra8_usb_class_cdc_acm: u8 = 1;
const k_ra8_usb_desc_langid_en_us: u16 = 0x0409;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;

const k_tz_usb_state_cdc_ready: u32 = 2;
const k_tz_usb_state_dcd_ready: u32 = 3;
const k_tz_usb_state_attached: u32 = 4;
const k_tz_usb_state_dispatched: u32 = 5;

const k_ux_device_configured: u32 = 3;
const k_ux_sys_slave_device_offset: usize = 32;

const k_tx_thread_size: u32 = 176;
const k_tx_auto_start: u32 = 1;

const k_ns_host_stack_bytes: u32 = 8192;
const k_ns_time_slice: u32 = 1;
const k_ns_usb_thread_stack: u32 = 8192;
const k_ns_usb_pool_bytes: u32 = 16384;
const k_ns_usb_thread_prio: u32 = 8;
const k_ns_usb_echo_out_pipe: u8 = 2;
const k_ns_usb_echo_in_pipe: u8 = 1;

const k_ns_usb_vid: u16 = 0x1209;
const k_ns_usb_pid: u16 = 0x000A;
const k_ns_usb_bcd_device: u16 = 0x0100;
const k_ns_usb_max_power_ma: u16 = 100;

const k_ns_usb_notify_ep: u8 = 0x83;
const k_ns_usb_notify_bytes: u16 = 8;
const k_ns_usb_notify_interval: u8 = 255;
const k_ns_usb_out_ep: u8 = 0x02;
const k_ns_usb_in_ep: u8 = 0x81;
const k_ns_usb_data_bytes: u16 = 64;
const k_ns_usb_functions: u8 = 1;

const Ra8UsbDescDevice = extern struct {
    vid: u16,
    pid: u16,
    bcd_device: u16,
    manufacturer: ?[*:0]const u8,
    product: ?[*:0]const u8,
    serial: ?[*:0]const u8,
    langid: u16,
    max_power_ma: u16,
    self_powered: bool,
    remote_wakeup: bool,
};

const Ra8UsbDescCdcAcm = extern struct {
    notify_ep: u8,
    notify_bytes: u16,
    notify_interval_ms: u8,
    out_ep: u8,
    in_ep: u8,
    data_bytes: u16,
    high_speed: bool,
};

const Ra8UsbDescMsc = extern struct {
    in_ep: u8,
    out_ep: u8,
    data_bytes: u16,
    high_speed: bool,
};

const Ra8UsbClassPayload = extern union {
    cdc_acm: Ra8UsbDescCdcAcm,
    msc: Ra8UsbDescMsc,
};

const Ra8UsbClass = extern struct {
    kind: u8,
    payload: Ra8UsbClassPayload,
};

const Ra8UsbDeviceCfg = extern struct {
    desc: *const Ra8UsbDescDevice,
    classes: [*]const Ra8UsbClass,
    class_count: u8,
};

const Ra8UsbDeviceFrameworks = extern struct {
    device: [*]u8,
    device_cap: u32,
    device_len: u32 = 0,
    strings: [*]u8,
    strings_cap: u32,
    strings_len: u32 = 0,
    langid: [*]u8,
    langid_cap: u32,
    langid_len: u32 = 0,
};

const Ra8UsbDeviceClassDriver = extern struct {
    name: [*:0]const u8,
    entry: *const fn (?*anyopaque) callconv(.c) u32,
};

const Ra8UsbDeviceOpenCfg = extern struct {
    port: u8,
    configuration: u8,
    interface: u8,
    pool_bytes: u32,
    pool: *anyopaque,
    device_cfg: ?*const Ra8UsbDeviceCfg,
    frameworks: *Ra8UsbDeviceFrameworks,
    hs_device_framework: ?[*]u8 = null,
    ops: *const anyopaque,
    class_driver: *const Ra8UsbDeviceClassDriver,
    class_param: *anyopaque,
    error_cb: ?*const anyopaque = null,
    hs_device_framework_len: u32 = 0,
};

const UxSlaveClassCdcAcmParameter = extern struct {
    instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    parameter_change: ?*const fn (?*anyopaque) callconv(.c) void = null,
};

comptime {
    if (@sizeOf(Ra8UsbDescDevice) != 28) @compileError("Ra8UsbDescDevice size");
    if (@sizeOf(Ra8UsbDescCdcAcm) != 12) @compileError("Ra8UsbDescCdcAcm size");
    if (@sizeOf(Ra8UsbClass) != 14) @compileError("Ra8UsbClass size");
    if (@sizeOf(Ra8UsbDeviceCfg) != 12) @compileError("Ra8UsbDeviceCfg size");
    if (@sizeOf(Ra8UsbDeviceFrameworks) != 36) @compileError("Ra8UsbDeviceFrameworks size");
    if (@sizeOf(Ra8UsbDeviceOpenCfg) != 44) @compileError("Ra8UsbDeviceOpenCfg size");
    if (@sizeOf(UxSlaveClassCdcAcmParameter) != 12) @compileError("CdcAcmParam size");
}

extern var g_tz_nsc_cgc_usb_match: u32;
extern var s_ns_host_thread: [k_tx_thread_size]u8;
extern var s_ns_host_stack: [k_ns_host_stack_bytes]u8;
extern var s_ns_host_thread_name: [11:0]u8;
extern fn ns_host_worker(arg: u32) callconv(.c) void;

extern fn _tx_time_get() callconv(.c) u32;
inline fn _txe_thread_create(
    thread_ptr: *anyopaque,
    name_ptr: [*:0]u8,
    entry_function: *const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    tcb_size: u32,
) u32 {
    return net_types._txe_thread_create(@ptrCast(@alignCast(thread_ptr)), name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start, tcb_size);
}

fn ux_device_port_stack_ops() *const anyopaque {
    return @ptrCast(ux_dcd.ux_device_port_stack_ops());
}
fn _ux_device_class_cdc_acm_entry(command: ?*anyopaque) callconv(.c) u32 {
    return usb_rt.cdc_hid._ux_device_class_cdc_acm_entry(@ptrCast(@alignCast(command)));
}
const ux_dcd_ra8_usb_auto_echo_enable = ux_dcd.ux_dcd_ra8_usb_auto_echo_enable;
const ux_dcd_ra8_usb_initialize = ux_dcd.ux_dcd_ra8_usb_initialize;

pub export var g_tz_usb_state: u32 = 0;
pub export var g_tz_usb_configured: u32 = 0;
pub export var g_tz_usb_dispatch_count: u32 = 0;
pub export var g_tz_usb_intsts_or: u32 = 0;

pub export fn ra8_delay_ms(ms: u32) callconv(.c) void {
    _ = usb_types._tx_thread_sleep(if (ms == 0) 1 else ms);
}

pub export fn ra8_time_ms() callconv(.c) u32 {
    return _tx_time_get();
}

var s_ns_usb_thread: [k_tx_thread_size]u8 align(4) = @splat(0);
var s_ns_usb_stack: [k_ns_usb_thread_stack]u8 align(8) = @splat(0);
var s_ns_usbx_pool: [k_ns_usb_pool_bytes]u8 align(8) = @splat(0);
var s_ns_usb_thread_name: [13:0]u8 = "ns_usb_worker".*;
var s_ns_cdc_acm: ?*anyopaque = null;

const k_ns_usb_device: Ra8UsbDescDevice = .{
    .vid = k_ns_usb_vid,
    .pid = k_ns_usb_pid,
    .bcd_device = k_ns_usb_bcd_device,
    .manufacturer = "Brighton Sikarskie",
    .product = "EK-RA8D2 CDC Echo!",
    .serial = "00000001",
    .langid = k_ra8_usb_desc_langid_en_us,
    .max_power_ma = k_ns_usb_max_power_ma,
    .self_powered = false,
    .remote_wakeup = false,
};

const k_ns_usb_cdc: Ra8UsbDescCdcAcm = .{
    .notify_ep = k_ns_usb_notify_ep,
    .notify_bytes = k_ns_usb_notify_bytes,
    .notify_interval_ms = k_ns_usb_notify_interval,
    .out_ep = k_ns_usb_out_ep,
    .in_ep = k_ns_usb_in_ep,
    .data_bytes = k_ns_usb_data_bytes,
    .high_speed = false,
};

var s_ns_device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_ns_device_framework_fs_len: u32 = 0;
var s_ns_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_ns_string_framework_len: u32 = 0;
var s_ns_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_ns_language_id_framework_len: u32 = 0;

fn ns_cdc_acm_entry(command: ?*anyopaque) callconv(.c) u32 {
    return _ux_device_class_cdc_acm_entry(command);
}

const s_ns_cdc_acm_driver: Ra8UsbDeviceClassDriver = .{
    .name = "ux_slave_class_cdc_acm",
    .entry = ns_cdc_acm_entry,
};

fn nsUsbBuildFrameworks() u16 {
    const function: [1]Ra8UsbClass = .{.{
        .kind = k_ra8_usb_class_cdc_acm,
        .payload = .{ .cdc_acm = k_ns_usb_cdc },
    }};
    const cfg: Ra8UsbDeviceCfg = .{
        .desc = &k_ns_usb_device,
        .classes = &function,
        .class_count = k_ns_usb_functions,
    };
    var fw: Ra8UsbDeviceFrameworks = .{
        .device = &s_ns_device_framework_fs,
        .device_cap = s_ns_device_framework_fs.len,
        .strings = &s_ns_string_framework,
        .strings_cap = s_ns_string_framework.len,
        .langid = &s_ns_language_id_framework,
        .langid_cap = s_ns_language_id_framework.len,
    };
    const err = usb_pal.abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    s_ns_device_framework_fs_len = fw.device_len;
    s_ns_string_framework_len = fw.strings_len;
    s_ns_language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn ns_cdc_activate(cdc_instance: ?*anyopaque) callconv(.c) void {
    s_ns_cdc_acm = cdc_instance;
    if (usb_rt.system.slave()) |slave| {
        slave.ux_system_slave_device.ux_slave_device_state = k_ux_device_configured;
    }
    ux_dcd_ra8_usb_auto_echo_enable(k_ns_usb_echo_out_pipe, k_ns_usb_echo_in_pipe);
    const cfg_p: *volatile u32 = &g_tz_usb_configured;
    cfg_p.* += 1;
}

fn ns_cdc_deactivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    _ = cdc_instance;
    s_ns_cdc_acm = null;
}

fn nsUsbOpen() u16 {
    if (nsUsbBuildFrameworks() != k_ra8_ok) return k_ra8_err_invalid_arg;
    var fw: Ra8UsbDeviceFrameworks = .{
        .device = &s_ns_device_framework_fs,
        .device_cap = s_ns_device_framework_fs.len,
        .device_len = s_ns_device_framework_fs_len,
        .strings = &s_ns_string_framework,
        .strings_cap = s_ns_string_framework.len,
        .strings_len = s_ns_string_framework_len,
        .langid = &s_ns_language_id_framework,
        .langid_cap = s_ns_language_id_framework.len,
        .langid_len = s_ns_language_id_framework_len,
    };
    var cdc_params: UxSlaveClassCdcAcmParameter = .{
        .instance_activate = ns_cdc_activate,
        .instance_deactivate = ns_cdc_deactivate,
        .parameter_change = null,
    };
    const cfg: Ra8UsbDeviceOpenCfg = .{
        .port = k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = k_ns_usb_pool_bytes,
        .pool = &s_ns_usbx_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = ux_device_port_stack_ops(),
        .class_driver = &s_ns_cdc_acm_driver,
        .class_param = &cdc_params,
    };
    return usb_pal.abi.ra8_usb_device_open(&cfg);
}

fn ns_usb_worker(arg: u32) callconv(.c) void {
    _ = arg;
    const state_p: *volatile u32 = &g_tz_usb_state;
    const intsts_p: *volatile u32 = &g_tz_usb_intsts_or;
    const disp_p: *volatile u32 = &g_tz_usb_dispatch_count;
    const match_p: *volatile u32 = &g_tz_nsc_cgc_usb_match;

    if (nsUsbOpen() != k_ra8_ok) return;
    state_p.* = k_tz_usb_state_cdc_ready;

    if (ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs) != k_ra8_ok) return;
    state_p.* = k_tz_usb_state_dcd_ready;

    if (hal.abi.ra8_usb_device_attach(k_ra8_usb_speed_fs, true) != k_ra8_ok) return;
    state_p.* = k_tz_usb_state_attached;

    state_p.* = k_tz_usb_state_dispatched;
    while (true) {
        hal.abi.ra8_usb_dispatch(k_ra8_usb_speed_fs);
        intsts_p.* |= hal.abi.ra8_usb_intsts0_snapshot(k_ra8_usb_speed_fs);
        disp_p.* += 1;
        match_p.* += 1;
    }
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    _ = _txe_thread_create(
        &s_ns_usb_thread,
        @ptrCast(&s_ns_usb_thread_name),
        ns_usb_worker,
        0,
        &s_ns_usb_stack,
        k_ns_usb_thread_stack,
        k_ns_usb_thread_prio,
        k_ns_usb_thread_prio,
        k_ns_time_slice,
        k_tx_auto_start,
        k_tx_thread_size,
    );
    _ = _txe_thread_create(
        &s_ns_host_thread,
        @ptrCast(&s_ns_host_thread_name),
        ns_host_worker,
        0,
        &s_ns_host_stack,
        k_ns_host_stack_bytes,
        k_ns_usb_thread_prio,
        k_ns_usb_thread_prio,
        k_ns_time_slice,
        k_tx_auto_start,
        k_tx_thread_size,
    );
}
