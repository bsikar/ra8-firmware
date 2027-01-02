const core = @import("fw_core");
const usb_rt = @import("ra8_usb_core_runtime");
const usb_dcd = @import("ra8_usb_dcd");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const usb_types = @import("usb_types");
const rtos_rt = @import("rtos_runtime");

const ra8_usb_speed_fs: u8 = 0;
const ra8_usb_device_port_fs: u8 = 0;
const ra8_usb_class_cdc_acm: u8 = 1;
const ra8_usb_desc_langid_en_us: u16 = 0x0409;
const ra8_usb_desc_framework_bytes_max: usize = 128;
const ra8_usb_desc_strings_bytes_max: usize = 204;
const ra8_usb_desc_langid_bytes: usize = 2;

const tz_usb_state_cdc_ready: u32 = 2;
const tz_usb_state_dcd_ready: u32 = 3;
const tz_usb_state_attached: u32 = 4;
const tz_usb_state_dispatched: u32 = 5;

const usb_device_configured_val: u32 = 3;

const ns_host_stack_bytes: u32 = 8192;
const ns_time_slice: u32 = 1;
const ns_usb_thread_stack: u32 = 8192;
const ns_usb_pool_bytes: u32 = 16384;
const ns_usb_thread_prio: u32 = 8;
const ns_usb_echo_out_pipe: u8 = 2;
const ns_usb_echo_in_pipe: u8 = 1;

const ns_usb_vid: u16 = 0x1209;
const ns_usb_pid: u16 = 0x000A;
const ns_usb_bcd_device: u16 = 0x0100;
const ns_usb_max_power_ma: u16 = 100;

const ns_usb_notify_ep: u8 = 0x83;
const ns_usb_notify_bytes: u16 = 8;
const ns_usb_notify_interval: u8 = 255;
const ns_usb_out_ep: u8 = 0x02;
const ns_usb_in_ep: u8 = 0x81;
const ns_usb_data_bytes: u16 = 64;
const ns_usb_functions: u8 = 1;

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
    entry: ?*const fn (?*anyopaque) u32 = null,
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

const CdcAcmConfig = usb_rt.types.CdcAcmConfig;

comptime {
    if (@sizeOf(Ra8UsbDescDevice) != 28) @compileError("Ra8UsbDescDevice size");
    if (@sizeOf(Ra8UsbDescCdcAcm) != 12) @compileError("Ra8UsbDescCdcAcm size");
    if (@sizeOf(Ra8UsbClass) != 14) @compileError("Ra8UsbClass size");
    if (@sizeOf(Ra8UsbDeviceCfg) != 12) @compileError("Ra8UsbDeviceCfg size");
    if (@sizeOf(Ra8UsbDeviceFrameworks) != 36) @compileError("Ra8UsbDeviceFrameworks size");
    if (@sizeOf(Ra8UsbDeviceOpenCfg) != 44) @compileError("Ra8UsbDeviceOpenCfg size");
    if (@sizeOf(CdcAcmConfig) != 12) @compileError("CdcAcmParam size");
}

extern var g_tz_nsc_cgc_usb_match: u32;
const ns_host = @import("ns_usb_host.zig");
const ns_host_worker = ns_host.ns_host_worker;

fn rtosTimeGet() u32 {
    return rtos_rt.currentTicks();
}

fn usbDevicePortStackOps() *const anyopaque {
    return @ptrCast(usb_dcd.portStackOps());
}
fn usbCdcAcmClassEntry(command: ?*anyopaque) u32 {
    return usb_rt.cdc_hid.cdcAcmClassEntry(@ptrCast(@alignCast(command)));
}
const usbDcdAutoEchoEnable = usb_dcd.ra8UsbDcdAutoEchoEnable;
const usbDcdInit = usb_dcd.ra8UsbDcdInit;

pub export var g_tz_usb_state: u32 = 0;
pub export var g_tz_usb_configured: u32 = 0;
pub export var g_tz_usb_dispatch_count: u32 = 0;
pub export var g_tz_usb_intsts_or: u32 = 0;

var ns_usb_thread: rtos_rt.Thread = .{};
var ns_usb_stack: [ns_usb_thread_stack]u8 align(8) = @splat(0);
var ns_usb_pool: [ns_usb_pool_bytes]u8 align(8) = @splat(0);
var ns_cdc_acm: ?*anyopaque = null;

const ns_usb_device: Ra8UsbDescDevice = .{
    .vid = ns_usb_vid,
    .pid = ns_usb_pid,
    .bcd_device = ns_usb_bcd_device,
    .manufacturer = "Brighton Sikarskie",
    .product = "EK-RA8D2 CDC Echo!",
    .serial = "00000001",
    .langid = ra8_usb_desc_langid_en_us,
    .max_power_ma = ns_usb_max_power_ma,
    .self_powered = false,
    .remote_wakeup = false,
};

const ns_usb_cdc: Ra8UsbDescCdcAcm = .{
    .notify_ep = ns_usb_notify_ep,
    .notify_bytes = ns_usb_notify_bytes,
    .notify_interval_ms = ns_usb_notify_interval,
    .out_ep = ns_usb_out_ep,
    .in_ep = ns_usb_in_ep,
    .data_bytes = ns_usb_data_bytes,
    .high_speed = false,
};

var ns_device_framework_fs: [ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var ns_device_framework_fs_len: u32 = 0;
var ns_string_framework: [ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var ns_string_framework_len: u32 = 0;
var ns_language_id_framework: [ra8_usb_desc_langid_bytes]u8 = @splat(0);
var ns_language_id_framework_len: u32 = 0;

fn ns_cdc_acm_entry(command: ?*anyopaque) u32 {
    return usbCdcAcmClassEntry(command);
}

const ns_cdc_acm_driver: Ra8UsbDeviceClassDriver = .{
    .name = "ra8_usb_class_cdc_acm",
    .entry = ns_cdc_acm_entry,
};

fn nsUsbBuildFrameworks() u16 {
    const function: [1]Ra8UsbClass = .{.{
        .kind = ra8_usb_class_cdc_acm,
        .payload = .{ .cdc_acm = ns_usb_cdc },
    }};
    const cfg: Ra8UsbDeviceCfg = .{
        .desc = &ns_usb_device,
        .classes = &function,
        .class_count = ns_usb_functions,
    };
    var fw: Ra8UsbDeviceFrameworks = .{
        .device = &ns_device_framework_fs,
        .device_cap = ns_device_framework_fs.len,
        .strings = &ns_string_framework,
        .strings_cap = ns_string_framework.len,
        .langid = &ns_language_id_framework,
        .langid_cap = ns_language_id_framework.len,
    };
    const err = usb_pal.abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != core.err.ok) return err;
    ns_device_framework_fs_len = fw.device_len;
    ns_string_framework_len = fw.strings_len;
    ns_language_id_framework_len = fw.langid_len;
    return core.err.ok;
}

fn ns_cdc_activate(cdc_instance: ?*anyopaque) void {
    ns_cdc_acm = cdc_instance;
    if (usb_rt.system.deviceSystem()) |slave| {
        slave.device.state = usb_device_configured_val;
    }
    usbDcdAutoEchoEnable(ns_usb_echo_out_pipe, ns_usb_echo_in_pipe);
    const cfg_p: *volatile u32 = &g_tz_usb_configured;
    cfg_p.* += 1;
}

fn ns_cdc_deactivate(cdc_instance: ?*anyopaque) void {
    _ = cdc_instance;
    ns_cdc_acm = null;
}

fn nsUsbOpen() u16 {
    if (nsUsbBuildFrameworks() != core.err.ok) return core.err.invalid_arg;
    var fw: Ra8UsbDeviceFrameworks = .{
        .device = &ns_device_framework_fs,
        .device_cap = ns_device_framework_fs.len,
        .device_len = ns_device_framework_fs_len,
        .strings = &ns_string_framework,
        .strings_cap = ns_string_framework.len,
        .strings_len = ns_string_framework_len,
        .langid = &ns_language_id_framework,
        .langid_cap = ns_language_id_framework.len,
        .langid_len = ns_language_id_framework_len,
    };
    var cdc_params: CdcAcmConfig = .{
        .activate = ns_cdc_activate,
        .deactivate = ns_cdc_deactivate,
        .parameter_change = null,
    };
    const cfg: Ra8UsbDeviceOpenCfg = .{
        .port = ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = ns_usb_pool_bytes,
        .pool = &ns_usb_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .ops = usbDevicePortStackOps(),
        .class_driver = &ns_cdc_acm_driver,
        .class_param = &cdc_params,
    };
    return usb_pal.abi.ra8_usb_device_open(&cfg);
}

fn ns_usb_worker(arg: usize) void {
    _ = arg;
    const state_p: *volatile u32 = &g_tz_usb_state;
    const intsts_p: *volatile u32 = &g_tz_usb_intsts_or;
    const disp_p: *volatile u32 = &g_tz_usb_dispatch_count;
    const match_p: *volatile u32 = &g_tz_nsc_cgc_usb_match;

    if (nsUsbOpen() != core.err.ok) return;
    state_p.* = tz_usb_state_cdc_ready;

    if (usbDcdInit(ra8_usb_speed_fs) != core.err.ok) return;
    state_p.* = tz_usb_state_dcd_ready;

    if (hal.abi.ra8_usb_device_attach(ra8_usb_speed_fs, true) != core.err.ok) return;
    state_p.* = tz_usb_state_attached;

    state_p.* = tz_usb_state_dispatched;
    while (true) {
        hal.abi.ra8_usb_dispatch(ra8_usb_speed_fs);
        intsts_p.* |= hal.abi.ra8_usb_intsts0_snapshot(ra8_usb_speed_fs);
        disp_p.* += 1;
        match_p.* += 1;
    }
}

pub fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    ns_usb_thread.spawn(.{
        .name = "ns_usb",
        .entry = &ns_usb_worker,
        .stack = &ns_usb_stack,
        .priority = 8,
    }) catch {};
    ns_host.s_ns_host_thread.spawn(.{
        .name = "ns_usb_host",
        .entry = &ns_host.ns_host_worker,
        .stack = &ns_host.s_ns_host_stack,
        .priority = 24,
    }) catch {};
}
