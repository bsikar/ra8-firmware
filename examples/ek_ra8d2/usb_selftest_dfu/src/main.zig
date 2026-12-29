//! USB self-loop: HS host DFU-downloads firmware to an FS DFU device, uploads + verifies.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");
const steps = @import("usb_selftest_dfu_steps.zig");

var tx_kernel_up: bool = false;
var device_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var device_stack: [app_cfg.dfu_thread_stack]u8 align(8) = @splat(0);
var host_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var host_stack: [app_cfg.dfu_host_stack]u8 align(8) = @splat(0);
var usbx_pool: [app_cfg.dfu_usbx_pool_bytes]u8 align(8) = @splat(0);
var dfu_image: [app_cfg.dfu_image_bytes]u8 = @splat(0);
var dfu_image_len: u32 = 0;

var dbg_dev_writes: u32 = 0;
var dbg_dev_step: u32 = 0;
var dbg_host_err: u32 = 0;

var device_framework: [256]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework: [256]u8 = @splat(0);
var string_framework_len: u32 = 0;
var language_id_framework: [4]u8 = @splat(0);
var language_id_framework_len: u32 = 0;

var dev_name = "dfu_device".*;
var host_name = "dfu_host".*;

const demo_usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0019,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 DFU",
    .serial = "00000019",
    .langid = 0,
    .max_power_ma = 100,
};

const demo_usb_dfu: abi.DescDfu = .{
    .can_download = true,
    .can_upload = true,
    .manifestation_tolerant = true,
    .will_detach = false,
    .dfu_mode = true,
    .detach_timeout_ms = 255,
    .transfer_bytes = 64,
    .bcd_dfu = 0x0110,
};

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn dfuActivate(_: ?*anyopaque) callconv(.c) void {}
fn dfuDeactivate(_: ?*anyopaque) callconv(.c) void {}

fn dfuWrite(_: ?*anyopaque, block_number: u32, data: [*]u8, length: u32, media_status: *u32) callconv(.c) u32 {
    const off = block_number * app_cfg.dfu_xfer_size;
    if (length > 0 and off + length <= dfu_image.len) {
        @memcpy(dfu_image[off..][0..length], data[0..length]);
        if (off + length > @as(*volatile u32, &dfu_image_len).*) {
            @as(*volatile u32, &dfu_image_len).* = off + length;
        }
        @as(*volatile u32, &dbg_dev_writes).* += 1;
    }
    media_status.* = abi.ux_dfu_media_status_ok;
    return abi.ux_success;
}

fn dfuRead(_: ?*anyopaque, block_number: u32, data: [*]u8, length: u32, actual_length: *u32) callconv(.c) u32 {
    const off = block_number * app_cfg.dfu_xfer_size;
    const cur_len = @as(*volatile u32, &dfu_image_len).*;
    if (off >= cur_len) {
        actual_length.* = 0;
        return abi.ux_success;
    }
    var remain = cur_len - off;
    if (remain > length) remain = length;
    @memcpy(data[0..remain], dfu_image[off..][0..remain]);
    actual_length.* = remain;
    return abi.ux_success;
}

fn dfuGetStatus(_: ?*anyopaque, media_status: *u32) callconv(.c) u32 {
    media_status.* = abi.ux_dfu_media_status_ok;
    return abi.ux_success;
}

fn dfuNotify(_: ?*anyopaque, _: u32) callconv(.c) u32 {
    return abi.ux_success;
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.ra8_usb_class_dfu, .payload = .{ .dfu = demo_usb_dfu } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &demo_usb_dev, .classes = &funcs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework,
        .device_cap = device_framework.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const composed = abi.ra8_usb_device_compose(&cfg, &fw);
    if (composed != abi.ok) return composed;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return abi.ok;
}

fn usbOpen() u32 {
    if (buildFrameworks() != abi.ok) return abi.invalid_arg;
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework,
        .device_cap = device_framework.len,
        .device_len = device_framework_len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .strings_len = string_framework_len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
        .langid_len = language_id_framework_len,
    };
    var params: abi.DfuParam = .{
        .will_detach = 0,
        .capabilities = abi.ux_dfu_cap_can_download | abi.ux_dfu_cap_can_upload,
        .activate = dfuActivate,
        .deactivate = dfuDeactivate,
        .read = dfuRead,
        .write = dfuWrite,
        .get_status = dfuGetStatus,
        .notify = dfuNotify,
        .framework = &device_framework,
        .framework_length = device_framework_len,
    };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = app_cfg.dfu_usbx_pool_bytes,
        .pool = &usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.dfu_driver,
        .class_param = &params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn dfuDeviceWorker(_: u32) callconv(.c) void {
    var e = usbOpen();
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_host_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = 2;
    e = abi.ux_dcd_ra8_usb_initialize(abi.ra8_usb_speed_fs);
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_host_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = 3;
    e = abi.ra8_usb_device_attach(abi.ra8_usb_speed_fs, true);
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_host_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = 4;
    while (true) _ = tx_rt._tx_thread_sleep(app_cfg.dfu_idle_ticks);
}

fn dfuHostWorker(_: u32) callconv(.c) void {
    _ = tx_rt._tx_thread_sleep(app_cfg.dfu_boot_wait_ticks);
    while (true) {
        const err = steps.dfuHostPass();
        if (err == abi.ok) break;
        @as(*volatile u32, &dbg_host_err).* = err;
        _ = tx_rt._tx_thread_sleep(app_cfg.dfu_retry_ticks);
    }
    while (true) _ = tx_rt._tx_thread_sleep(app_cfg.dfu_idle_ticks);
}

fn txApplicationDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&device_thread)), &dev_name, @ptrCast(&dfuDeviceWorker), 0, &device_stack, app_cfg.dfu_thread_stack, app_cfg.dfu_dev_priority, app_cfg.dfu_dev_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&host_thread)), &host_name, @ptrCast(&dfuHostWorker), 0, &host_stack, app_cfg.dfu_host_stack, app_cfg.dfu_host_priority, app_cfg.dfu_host_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = app_cfg.dfu_baud,
        .leds_mask = abi.ra8_board_bringup_led1 | abi.ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.ra8_board_usb_port_fs, abi.ra8_board_usb_role_device) != abi.ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "dfu.hs_vbus") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
    panicHalt();
}
