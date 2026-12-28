//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_rtos + ra8_usb_core CDC-ACM worker steps for tz_secure_only_usb_hs.

const board = @import("ra8_board");
const usb_rt = @import("ra8_usb_core_runtime");
const ux_dcd = @import("ux_dcd_ra8_usb");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const desc = @import("tz_secure_only_usb_hs_descriptors.zig");

const TxThread = extern struct {
    words: [44]u32 = @splat(0),
};

const TxSemaphore = extern struct {
    words: [7]u32 = @splat(0),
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
    device_cfg: ?*const desc.Ra8UsbDeviceCfg = null,
    frameworks: ?*desc.Ra8UsbDeviceFrameworks = null,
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
const k_ra8_err_invalid_state: u16 = 260;

const k_ra8_board_led1: u8 = 0;
const k_ra8_usb_speed_hs: u8 = 1;
const k_ra8_usb_device_port_hs: u8 = 1;

const k_ra8_usb_hs0_base_addr: usize = 0x4035_1000;
const k_ra8_usb_off_intenb0: usize = 0x030;
const k_ra8_usbhs_off_lpsts: usize = 0x102;
const k_ra8_int0_full_mask: u16 = 0x9F00;
const k_usbhs_psarb_addr: usize = 0x4020_4004;
const k_usbhs_pparb_addr: usize = 0x4020_401C;

const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const UX_SUCCESS: u32 = 0;
const UX_DEVICE_CONFIGURED: u32 = 3;

const k_demo_thread_stack: u32 = 8192;
const k_demo_usbx_pool_bytes: u32 = 32768;
const k_demo_echo_buf_bytes: usize = 512;
const k_demo_idle_ticks: u32 = 1;

fn ux_device_port_stack_ops() ?*const anyopaque {
    return @ptrCast(ux_dcd.ux_device_port_stack_ops());
}
const ux_dcd_ra8_usb_initialize = ux_dcd.ux_dcd_ra8_usb_initialize;
const ux_dcd_ra8_usb_auto_echo_enable = ux_dcd.ux_dcd_ra8_usb_auto_echo_enable;
fn _ux_device_class_cdc_acm_entry(command: ?*anyopaque) callconv(.c) u32 {
    return usb_rt.cdc_hid._ux_device_class_cdc_acm_entry(@ptrCast(@alignCast(command)));
}
fn _ux_device_class_cdc_acm_read(cdc_acm: ?*anyopaque, buffer: [*]u8, requested_length: u32, actual_length: *u32) u32 {
    return usb_rt.cdc_hid._ux_device_class_cdc_acm_read(@ptrCast(@alignCast(cdc_acm)), buffer, requested_length, actual_length);
}
fn _ux_device_class_cdc_acm_write(cdc_acm: ?*anyopaque, buffer: [*]u8, requested_length: u32, actual_length: *u32) u32 {
    return usb_rt.cdc_hid._ux_device_class_cdc_acm_write(@ptrCast(@alignCast(cdc_acm)), buffer, requested_length, actual_length);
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
extern fn _txe_semaphore_put(semaphore_ptr: *TxSemaphore) callconv(.c) u32;

const s_cdc_driver = Ra8UsbDeviceClassDriver{
    .name = "ux_slave_class_cdc_acm",
    .entry = _ux_device_class_cdc_acm_entry,
};

var s_demo_thread = TxThread{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = @splat(0);
var s_intenb0_watchdog_thread = TxThread{};
var s_intenb0_watchdog_stack: [1024]u8 align(8) = @splat(0);
var s_usbx_pool: [k_demo_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_cdc_acm: ?*anyopaque = null;
var s_cdc_active_sem = TxSemaphore{};
var s_boot_probe: u32 = 0;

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
    if (usb_rt.system.slave()) |slave| {
        slave.ux_system_slave_device.ux_slave_device_state = UX_DEVICE_CONFIGURED;
    }
}

fn demoCdcActivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    @as(*volatile ?*anyopaque, &s_cdc_acm).* = cdc_instance;
    pinConfiguredState();
    @as(*volatile u32, &s_cdc_activate_count).* +%= 1;
    ux_dcd_ra8_usb_auto_echo_enable(2, 1);
    _ = _txe_semaphore_put(&s_cdc_active_sem);
    @as(*volatile u32, &s_cdc_activate_post_put).* +%= 1;
}

fn demoCdcDeactivate(cdc_instance: ?*anyopaque) callconv(.c) void {
    _ = cdc_instance;
    @as(*volatile u32, &s_cdc_deactivate_count).* +%= 1;
    @as(*volatile ?*anyopaque, &s_cdc_acm).* = null;
}

fn cdcRead(cdc_acm: ?*anyopaque, buf: []u8, actual_len: *u32) u16 {
    if (cdc_acm == null) return 259;
    var actual: u32 = 0;
    const status = _ux_device_class_cdc_acm_read(cdc_acm, buf.ptr, @intCast(buf.len), &actual);
    actual_len.* = actual;
    return if (status == UX_SUCCESS) k_ra8_ok else k_ra8_err_invalid_state;
}

fn cdcWrite(cdc_acm: ?*anyopaque, buf: []const u8, actual_len: *u32) u16 {
    if (cdc_acm == null) return 259;
    var actual: u32 = 0;
    const status = _ux_device_class_cdc_acm_write(cdc_acm, @constCast(buf.ptr), @intCast(buf.len), &actual);
    actual_len.* = actual;
    return if (status == UX_SUCCESS) k_ra8_ok else k_ra8_err_invalid_state;
}

fn demoWorkerUsbOpen() bool {
    if (desc.buildFrameworks() != k_ra8_ok) return false;
    var fw = desc.Ra8UsbDeviceFrameworks{
        .device = &desc.s_device_framework_fs,
        .device_cap = desc.s_device_framework_fs.len,
        .device_len = desc.s_device_framework_fs_len,
        .strings = &desc.s_string_framework,
        .strings_cap = desc.s_string_framework.len,
        .strings_len = desc.s_string_framework_len,
        .langid = &desc.s_language_id_framework,
        .langid_cap = desc.s_language_id_framework.len,
        .langid_len = desc.s_language_id_framework_len,
    };
    var cdc_params = UxSlaveClassCdcAcmParameter{
        .ux_slave_class_cdc_acm_instance_activate = demoCdcActivate,
        .ux_slave_class_cdc_acm_instance_deactivate = demoCdcDeactivate,
        .ux_slave_class_cdc_acm_parameter_change = null,
    };
    const cfg = Ra8UsbDeviceOpenCfg{
        .port = k_ra8_usb_device_port_hs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = k_demo_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .device_cfg = null,
        .frameworks = &fw,
        .hs_device_framework = &desc.s_device_framework_hs,
        .ops = ux_device_port_stack_ops(),
        .class_driver = &s_cdc_driver,
        .class_param = &cdc_params,
        .hs_device_framework_len = desc.s_device_framework_hs_len,
    };
    @as(*volatile u32, &s_boot_probe).* = 4;
    return usb_pal.abi.ra8_usb_device_open(&cfg) == k_ra8_ok;
}

fn demoWorkerStartDcd() bool {
    @as(*volatile u32, &s_boot_probe).* = 7;
    @as(*volatile u32, &s_host_kick_done).* = 0;
    @as(*volatile u32, &s_boot_probe).* = 8;
    if (ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_hs) != k_ra8_ok) return false;
    @as(*volatile u32, &s_boot_probe).* = 10;
    if (hal.abi.ra8_usb_device_attach(k_ra8_usb_speed_hs, true) != k_ra8_ok) return false;
    @as(*volatile u32, &s_boot_probe).* = 11;
    return true;
}

fn intenb0WatchdogEntry(arg: u32) callconv(.c) void {
    _ = arg;
    const intenb0: *volatile u16 = @ptrFromInt(k_ra8_usb_hs0_base_addr + k_ra8_usb_off_intenb0);
    @as(*volatile u32, &s_intenb0_watchdog_started).* = 1;
    while (true) {
        if (intenb0.* != k_ra8_int0_full_mask) {
            intenb0.* = k_ra8_int0_full_mask;
            @as(*volatile u32, &s_intenb0_rearm_count).* +%= 1;
        }
        _ = _tx_thread_sleep(1);
    }
}

fn demoWorkerSpawnIntenb0Watchdog() void {
    var thread_name = "usbhs_intenb0_wdog".*;
    _ = _txe_thread_create(
        &s_intenb0_watchdog_thread,
        &thread_name,
        intenb0WatchdogEntry,
        0,
        &s_intenb0_watchdog_stack,
        s_intenb0_watchdog_stack.len,
        15,
        15,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    );
}

fn demoWorkerCaptureEchoProbes() void {
    const syscfg: *const volatile u16 = @ptrFromInt(k_ra8_usb_hs0_base_addr);
    const lpsts: *const volatile u16 = @ptrFromInt(k_ra8_usb_hs0_base_addr + k_ra8_usbhs_off_lpsts);
    const psarb: *const volatile u32 = @ptrFromInt(k_usbhs_psarb_addr);
    const pparb: *const volatile u32 = @ptrFromInt(k_usbhs_pparb_addr);
    @as(*volatile u16, &s_syscfg_in_echo_loop).* = syscfg.*;
    @as(*volatile u16, &s_lpsts_in_echo_loop).* = lpsts.*;
    @as(*volatile u32, &s_psar_state).* = psarb.*;
    @as(*volatile u32, &s_ppar_state).* = pparb.*;
}

fn demoWorkerEchoLoop() void {
    var buf: [k_demo_echo_buf_bytes]u8 = @splat(0);
    while (true) {
        @as(*volatile u32, &s_demo_diag.loop_iter).* +%= 1;
        const cdc_snap = @as(*const volatile ?*anyopaque, &s_cdc_acm).* orelse {
            @as(*volatile u32, &s_demo_diag.loop_cdc_null).* +%= 1;
            _ = _tx_thread_sleep(k_demo_idle_ticks);
            continue;
        };
        pinConfiguredState();
        @as(*volatile u32, &s_demo_diag.loop_pre_read).* +%= 1;
        var n: u32 = 0;
        const read_status = cdcRead(cdc_snap, &buf, &n);
        @as(*volatile u32, &s_demo_diag.loop_post_read).* +%= 1;
        if (read_status != k_ra8_ok) {
            _ = _tx_thread_sleep(k_demo_idle_ticks);
            continue;
        }
        @as(*volatile u32, &s_demo_diag.loop_read_ok).* +%= 1;
        if (n == 0) {
            @as(*volatile u32, &s_demo_diag.loop_read_zero).* +%= 1;
            continue;
        }
        @as(*volatile u32, &s_demo_diag.loop_pre_write).* +%= 1;
        var written: u32 = 0;
        if (cdcWrite(cdc_snap, buf[0..n], &written) != k_ra8_ok) continue;
        @as(*volatile u32, &s_demo_diag.loop_post_write).* +%= 1;
        for (0..written) |_| {
            _ = board.leds.toggle(k_ra8_board_led1);
        }
    }
}

fn demoWorker(arg: u32) callconv(.c) void {
    _ = arg;
    @as(*volatile u32, &s_boot_probe).* = 1;
    if (!demoWorkerUsbOpen()) return;
    if (!demoWorkerStartDcd()) return;
    demoWorkerSpawnIntenb0Watchdog();
    @as(*volatile u32, &s_boot_probe).* = 12;
    demoWorkerCaptureEchoProbes();
    demoWorkerEchoLoop();
}

pub export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    var sem_name = "cdc_active".*;
    var thread_name = "usb_cdc_echo_hs".*;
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
