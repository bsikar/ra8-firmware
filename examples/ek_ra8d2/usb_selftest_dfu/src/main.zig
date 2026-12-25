//! USB self-loop: HS host DFU-downloads firmware to an FS DFU device, uploads + verifies.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const steps = @import("usb_selftest_dfu_steps.zig");

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_device_stack: [app_cfg.k_dfu_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_host_stack: [app_cfg.k_dfu_host_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [app_cfg.k_dfu_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_dfu_image: [app_cfg.k_dfu_image_bytes]u8 = @splat(0);
var s_dfu_image_len: u32 = 0;

var s_dbg_dev_writes: u32 = 0;
var s_dbg_dev_step: u32 = 0;
var s_dbg_host_err: u32 = 0;

var s_device_framework: [256]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework: [256]u8 = @splat(0);
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [4]u8 = @splat(0);
var s_language_id_framework_len: u32 = 0;

var s_dev_name = "dfu_device".*;
var s_host_name = "dfu_host".*;

const k_demo_usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0019,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 DFU",
    .serial = "00000019",
    .langid = 0,
    .max_power_ma = 100,
};

const k_demo_usb_dfu: abi.DescDfu = .{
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
    if (@as(*volatile bool, &s_tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn dfuActivate(_: ?*anyopaque) callconv(.c) void {}
fn dfuDeactivate(_: ?*anyopaque) callconv(.c) void {}

fn dfuWrite(_: ?*anyopaque, block_number: u32, data: [*]u8, length: u32, media_status: *u32) callconv(.c) u32 {
    const off = block_number * app_cfg.k_dfu_xfer_size;
    if (length > 0 and off + length <= s_dfu_image.len) {
        @memcpy(s_dfu_image[off..][0..length], data[0..length]);
        if (off + length > @as(*volatile u32, &s_dfu_image_len).*) {
            @as(*volatile u32, &s_dfu_image_len).* = off + length;
        }
        @as(*volatile u32, &s_dbg_dev_writes).* += 1;
    }
    media_status.* = abi.k_ux_dfu_media_status_ok;
    return abi.k_ux_success;
}

fn dfuRead(_: ?*anyopaque, block_number: u32, data: [*]u8, length: u32, actual_length: *u32) callconv(.c) u32 {
    const off = block_number * app_cfg.k_dfu_xfer_size;
    const cur_len = @as(*volatile u32, &s_dfu_image_len).*;
    if (off >= cur_len) {
        actual_length.* = 0;
        return abi.k_ux_success;
    }
    var remain = cur_len - off;
    if (remain > length) remain = length;
    @memcpy(data[0..remain], s_dfu_image[off..][0..remain]);
    actual_length.* = remain;
    return abi.k_ux_success;
}

fn dfuGetStatus(_: ?*anyopaque, media_status: *u32) callconv(.c) u32 {
    media_status.* = abi.k_ux_dfu_media_status_ok;
    return abi.k_ux_success;
}

fn dfuNotify(_: ?*anyopaque, _: u32) callconv(.c) u32 {
    return abi.k_ux_success;
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.k_ra8_usb_class_dfu, .payload = .{ .dfu = k_demo_usb_dfu } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &k_demo_usb_dev, .classes = &funcs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework,
        .device_cap = s_device_framework.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const composed = abi.ra8_usb_device_compose(&cfg, &fw);
    if (composed != abi.k_ra8_ok) return composed;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return abi.k_ra8_ok;
}

fn usbOpen() u32 {
    if (buildFrameworks() != abi.k_ra8_ok) return abi.k_ra8_err_invalid_arg;
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework,
        .device_cap = s_device_framework.len,
        .device_len = s_device_framework_len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .strings_len = s_string_framework_len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
        .langid_len = s_language_id_framework_len,
    };
    var params: abi.DfuParam = .{
        .will_detach = 0,
        .capabilities = abi.k_ux_dfu_cap_can_download | abi.k_ux_dfu_cap_can_upload,
        .activate = dfuActivate,
        .deactivate = dfuDeactivate,
        .read = dfuRead,
        .write = dfuWrite,
        .get_status = dfuGetStatus,
        .notify = dfuNotify,
        .framework = &s_device_framework,
        .framework_length = s_device_framework_len,
    };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = app_cfg.k_dfu_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.k_dfu_driver,
        .class_param = &params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn dfuDeviceWorker(_: u32) callconv(.c) void {
    var e = usbOpen();
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &s_dbg_host_err).* = e;
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = 2;
    e = abi.ux_dcd_ra8_usb_initialize(abi.k_ra8_usb_speed_fs);
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &s_dbg_host_err).* = e;
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = 3;
    e = abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true);
    if (e != abi.k_ra8_ok) {
        @as(*volatile u32, &s_dbg_host_err).* = e;
        return;
    }
    @as(*volatile u32, &s_dbg_dev_step).* = 4;
    while (true) _ = abi._tx_thread_sleep(app_cfg.k_dfu_idle_ticks);
}

fn dfuHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(app_cfg.k_dfu_boot_wait_ticks);
    while (true) {
        const err = steps.dfuHostPass();
        if (err == abi.k_ra8_ok) break;
        @as(*volatile u32, &s_dbg_host_err).* = err;
        _ = abi._tx_thread_sleep(app_cfg.k_dfu_retry_ticks);
    }
    while (true) _ = abi._tx_thread_sleep(app_cfg.k_dfu_idle_ticks);
}

export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = abi._txe_thread_create(&s_device_thread, &s_dev_name, dfuDeviceWorker, 0, &s_device_stack, app_cfg.k_dfu_thread_stack, app_cfg.k_dfu_dev_priority, app_cfg.k_dfu_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, &s_host_name, dfuHostWorker, 0, &s_host_stack, app_cfg.k_dfu_host_stack, app_cfg.k_dfu_host_priority, app_cfg.k_dfu_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = app_cfg.k_dfu_baud,
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "dfu.hs_vbus") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
