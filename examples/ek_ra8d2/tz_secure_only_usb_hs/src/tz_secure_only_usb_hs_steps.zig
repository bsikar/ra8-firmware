//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_rtos + ra8_usb_core CDC-ACM worker steps for tz_secure_only_usb_hs.

const rtos_rt = @import("rtos_runtime");
const board = @import("ra8_board");
const usb_rt = @import("ra8_usb_core_runtime");
const usb_dcd = @import("ra8_usb_dcd");
const hal = @import("ra8_hal");
const tz = @import("ra8_tz_secure_boot");
const usb_pal = @import("ra8_usb_pal");
const desc = @import("tz_secure_only_usb_hs_descriptors.zig");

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
    device_cfg: ?*const desc.Ra8UsbDeviceCfg = null,
    frameworks: ?*desc.Ra8UsbDeviceFrameworks = null,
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
const invalid_state: u16 = 260;

const ra8_board_led1: u8 = 0;
const ra8_usb_speed_hs: u8 = 1;
const ra8_usb_device_port_hs: u8 = 1;

const ra8_int0_full_mask: u16 = 0x9F00;

const usb_status_ok: u32 = 0;
const usb_device_configured: u32 = 3;

const demo_thread_stack: u32 = 8192;
const demo_usb_pool_bytes: u32 = 32768;
const demo_echo_buf_bytes: usize = 512;
const demo_idle_ticks: u32 = 1;

fn usbDevicePortStackOps() ?*const anyopaque {
    return @ptrCast(usb_dcd.portStackOps());
}
const usbDcdInit = usb_dcd.ra8UsbDcdInit;
const usbDcdAutoEchoEnable = usb_dcd.ra8UsbDcdAutoEchoEnable;
fn usbCdcAcmClassEntry(command: ?*anyopaque) u32 {
    return usb_rt.cdc_hid.cdcAcmClassEntry(@ptrCast(@alignCast(command)));
}
fn usbCdcAcmRead(cdc_acm: ?*anyopaque, buffer: [*]u8, requested_length: u32, actual_length: *u32) u32 {
    return usb_rt.cdc_hid.cdcAcmRead(@ptrCast(@alignCast(cdc_acm)), buffer, requested_length, actual_length);
}
fn usbCdcAcmWrite(cdc_acm: ?*anyopaque, buffer: [*]u8, requested_length: u32, actual_length: *u32) u32 {
    return usb_rt.cdc_hid.cdcAcmWrite(@ptrCast(@alignCast(cdc_acm)), buffer, requested_length, actual_length);
}

const cdc_driver_val = Ra8UsbDeviceClassDriver{
    .name = "ra8_usb_class_cdc_acm",
    .entry = usbCdcAcmClassEntry,
};

var demo_thread: rtos_rt.Thread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = @splat(0);
var intenb0_watchdog_thread: rtos_rt.Thread = .{};
var intenb0_watchdog_stack: [1024]u8 align(8) = @splat(0);
var usb_pool: [demo_usb_pool_bytes]u8 align(8) = @splat(0);
var cdc_acm_val: ?*anyopaque = null;
var cdc_active_sem: rtos_rt.RtSemaphore = .{};
var boot_probe: u32 = 0;

pub export var s_intenb0_rearm_count: u32 = 0;
pub export var s_intenb0_watchdog_started: u32 = 0;
pub export var s_host_kick_done: u32 = 0;
pub export var s_cdc_activate_count: u32 = 0;
pub export var s_cdc_activate_post_put: u32 = 0;
pub export var s_cdc_deactivate_count: u32 = 0;
pub export var s_pendsv_observed_run_count: u32 = 0;
pub export var s_demo_diag = DemoDiag{};
pub export var s_syscfg_in_echo_loop: u16 = 0;
pub export var s_lpsts_in_echo_loop: u16 = 0;
pub export var s_psar_state: u32 = 0;
pub export var s_ppar_state: u32 = 0;

fn pinConfiguredState() void {
    if (usb_rt.system.deviceSystem()) |slave| {
        slave.device.state = usb_device_configured;
    }
}

fn demoCdcActivate(cdc_instance: ?*anyopaque) void {
    @as(*volatile ?*anyopaque, &cdc_acm_val).* = cdc_instance;
    pinConfiguredState();
    @as(*volatile u32, &s_cdc_activate_count).* +%= 1;
    usbDcdAutoEchoEnable(2, 1);
    cdc_active_sem.release() catch {};
    @as(*volatile u32, &s_cdc_activate_post_put).* +%= 1;
}

fn demoCdcDeactivate(cdc_instance: ?*anyopaque) void {
    _ = cdc_instance;
    @as(*volatile u32, &s_cdc_deactivate_count).* +%= 1;
    @as(*volatile ?*anyopaque, &cdc_acm_val).* = null;
}

fn cdcRead(cdc_acm: ?*anyopaque, buf: []u8, actual_len: *u32) u16 {
    if (cdc_acm == null) return 259;
    var actual: u32 = 0;
    const status = usbCdcAcmRead(cdc_acm, buf.ptr, @intCast(buf.len), &actual);
    actual_len.* = actual;
    return if (status == usb_status_ok) ok else invalid_state;
}

fn cdcWrite(cdc_acm: ?*anyopaque, buf: []const u8, actual_len: *u32) u16 {
    if (cdc_acm == null) return 259;
    var actual: u32 = 0;
    const status = usbCdcAcmWrite(cdc_acm, @constCast(buf.ptr), @intCast(buf.len), &actual);
    actual_len.* = actual;
    return if (status == usb_status_ok) ok else invalid_state;
}

fn demoWorkerUsbOpen() bool {
    if (desc.buildFrameworks() != ok) return false;
    var fw = desc.Ra8UsbDeviceFrameworks{
        .device = &desc.device_framework_fs,
        .device_cap = desc.device_framework_fs.len,
        .device_len = desc.device_framework_fs_len,
        .strings = &desc.string_framework,
        .strings_cap = desc.string_framework.len,
        .strings_len = desc.string_framework_len,
        .langid = &desc.language_id_framework,
        .langid_cap = desc.language_id_framework.len,
        .langid_len = desc.language_id_framework_len,
    };
    var cdc_params = CdcAcmConfig{
        .activate = demoCdcActivate,
        .deactivate = demoCdcDeactivate,
        .parameter_change = null,
    };
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = ra8_usb_device_port_hs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = demo_usb_pool_bytes,
        .pool = &usb_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .hs_device_framework = &desc.device_framework_hs,
        .ops = usbDevicePortStackOps(),
        .class_driver = &cdc_driver_val,
        .class_param = &cdc_params,
        .hs_device_framework_len = desc.device_framework_hs_len,
    };
    @as(*volatile u32, &boot_probe).* = 4;
    return usb_pal.abi.ra8_usb_device_open(&cfg) == ok;
}

fn demoWorkerStartDcd() bool {
    @as(*volatile u32, &boot_probe).* = 7;
    @as(*volatile u32, &s_host_kick_done).* = 0;
    @as(*volatile u32, &boot_probe).* = 8;
    if (usbDcdInit(ra8_usb_speed_hs) != ok) return false;
    @as(*volatile u32, &boot_probe).* = 10;
    if (hal.abi.ra8_usb_device_attach(ra8_usb_speed_hs, true) != ok) return false;
    @as(*volatile u32, &boot_probe).* = 11;
    return true;
}

fn intenb0WatchdogEntry(arg: usize) void {
    _ = arg;
    const usbhs = hal.regs.usb.ra8_usb_hs();
    @as(*volatile u32, &s_intenb0_watchdog_started).* = 1;
    while (true) {
        if (usbhs.INTENB0 != ra8_int0_full_mask) {
            usbhs.INTENB0 = ra8_int0_full_mask;
            @as(*volatile u32, &s_intenb0_rearm_count).* +%= 1;
        }
        rtos_rt.sleepTicks(1);
    }
}

fn demoWorkerSpawnIntenb0Watchdog() void {
    intenb0_watchdog_thread.spawn(.{ .name = "usbhs_intenb0_wdog", .entry = &intenb0WatchdogEntry, .stack = &intenb0_watchdog_stack, .priority = 15 }) catch {};
}

fn demoWorkerCaptureEchoProbes() void {
    const usbhs = hal.regs.usb.ra8_usb_hs();
    @as(*volatile u16, &s_syscfg_in_echo_loop).* = usbhs.SYSCFG;
    @as(*volatile u16, &s_lpsts_in_echo_loop).* = hal.regs.usb.ra8_usbhs_lpsts().*;
    @as(*volatile u32, &s_psar_state).* = tz.abi.ra8_tz_read_psarb();
    @as(*volatile u32, &s_ppar_state).* = tz.abi.ra8_tz_read_pparb();
}

fn demoWorkerEchoLoop() void {
    var buf: [demo_echo_buf_bytes]u8 = @splat(0);
    while (true) {
        @as(*volatile u32, &s_demo_diag.loop_iter).* +%= 1;
        const cdc_snap = @as(*const volatile ?*anyopaque, &cdc_acm_val).* orelse {
            @as(*volatile u32, &s_demo_diag.loop_cdc_null).* +%= 1;
            rtos_rt.sleepTicks(demo_idle_ticks);
            continue;
        };
        pinConfiguredState();
        @as(*volatile u32, &s_demo_diag.loop_pre_read).* +%= 1;
        var n: u32 = 0;
        const read_status = cdcRead(cdc_snap, &buf, &n);
        @as(*volatile u32, &s_demo_diag.loop_post_read).* +%= 1;
        if (read_status != ok) {
            rtos_rt.sleepTicks(demo_idle_ticks);
            continue;
        }
        @as(*volatile u32, &s_demo_diag.loop_read_ok).* +%= 1;
        if (n == 0) {
            @as(*volatile u32, &s_demo_diag.loop_read_zero).* +%= 1;
            continue;
        }
        @as(*volatile u32, &s_demo_diag.loop_pre_write).* +%= 1;
        var written: u32 = 0;
        if (cdcWrite(cdc_snap, buf[0..n], &written) != ok) continue;
        @as(*volatile u32, &s_demo_diag.loop_post_write).* +%= 1;
        for (0..written) |_| {
            _ = board.leds.toggle(ra8_board_led1);
        }
    }
}

fn demoWorker(arg: usize) void {
    _ = arg;
    @as(*volatile u32, &boot_probe).* = 1;
    if (!demoWorkerUsbOpen()) return;
    if (!demoWorkerStartDcd()) return;
    demoWorkerSpawnIntenb0Watchdog();
    @as(*volatile u32, &boot_probe).* = 12;
    demoWorkerCaptureEchoProbes();
    demoWorkerEchoLoop();
}

pub fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    cdc_active_sem.init(0) catch {};
    demo_thread.spawn(.{ .name = "usb_cdc_echo_hs", .entry = &demoWorker, .stack = &demo_stack, .priority = 8 }) catch {};
}
