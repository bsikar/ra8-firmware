//! USB self-loop: HS host writes and reads back a writable OSPI FS MSC device.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");
const ospi_dev = @import("usb_selftest_ospi_rw_device.zig");
const steps = @import("usb_selftest_ospi_rw_steps.zig");

const dev_step_class: u32 = 2;
const dev_step_dcd: u32 = 3;
const dev_step_attach: u32 = 4;
const dev_step_parked: u32 = 5;

var tx_kernel_up: bool = false;
var device_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var device_stack: [app_cfg.ospirw_thread_stack]u8 align(8) = @splat(0);
var host_thread: [abi.tx_thread_bytes]u8 align(4) = @splat(0);
var host_stack: [app_cfg.ospirw_host_stack]u8 align(8) = @splat(0);
var usbx_pool: [app_cfg.ospirw_usbx_pool_bytes]u8 align(8) = @splat(0);
var msc_vendor_id = "RA8D2   ".*;
var msc_product_id = "WRITABLE OSPI RW".*;
var msc_product_rev = "0001".*;
var dbg_read_calls: u32 = 0;
var dbg_write_calls: u32 = 0;
var dbg_write_blocks: u32 = 0;
var dbg_dev_step: u32 = 0;
var dbg_dev_err: u32 = 0;

const usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0016,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 MULTILUN",
    .serial = "00000013",
    .langid = abi.ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};
const usb_msc: abi.DescMsc = .{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 64, .high_speed = false };
var device_framework_fs: [256]u8 = @splat(0);
var string_framework: [256]u8 = @splat(0);
var language_id_framework: [4]u8 = @splat(0);
var device_framework_len: u32 = 0;
var string_framework_len: u32 = 0;
var language_id_framework_len: u32 = 0;

var dev_name = "ospirw_device".*;
var host_name = "ospirw_host".*;

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn mscRead(_: ?*anyopaque, _: u32, data_pointer: [*]u8, number_blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
    @as(*volatile u32, &dbg_read_calls).* += 1;
    if ((lba + number_blocks) > app_cfg.ospirw_sectors) {
        media_status.* = abi.senseStatus(0x05, 0x21, 0x00);
        return abi.ux_error;
    }
    const addr = app_cfg.ospirw_offset + (lba * app_cfg.ospirw_block_size);
    const bytes = number_blocks * app_cfg.ospirw_block_size;
    if (abi.ra8_xspi_flash_read(app_cfg.ospirw_instance, addr, data_pointer, bytes) != abi.ra8_ok_u16) {
        media_status.* = abi.senseStatus(0x05, 0x21, 0x00);
        return abi.ux_error;
    }
    media_status.* = 0;
    _ = abi.ra8_board_led_toggle(abi.ra8_board_led1);
    return abi.ux_success;
}

fn mscWrite(_: ?*anyopaque, _: u32, data_pointer: [*]u8, number_blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
    @as(*volatile u32, &dbg_write_calls).* += 1;
    if ((lba + number_blocks) > app_cfg.ospirw_sectors) {
        media_status.* = abi.senseStatus(0x05, 0x21, 0x00);
        return abi.ux_error;
    }
    const addr = app_cfg.ospirw_offset + (lba * app_cfg.ospirw_block_size);
    const bytes = number_blocks * app_cfg.ospirw_block_size;
    if (abi.ra8_xspi_flash_program(app_cfg.ospirw_instance, addr, data_pointer, bytes) != abi.ra8_ok_u16) {
        media_status.* = abi.senseStatus(0x05, 0x21, 0x00);
        return abi.ux_error;
    }
    @as(*volatile u32, &dbg_write_blocks).* += number_blocks;
    media_status.* = 0;
    _ = abi.ra8_board_led_toggle(abi.ra8_board_led2);
    return abi.ux_success;
}

fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.ux_success;
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.ra8_usb_class_msc, .payload = .{ .msc = usb_msc } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &usb_dev, .classes = &funcs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    const err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.ok) return err;
    device_framework_len = fw.device_len;
    string_framework_len = fw.strings_len;
    language_id_framework_len = fw.langid_len;
    return abi.ok;
}

fn usbOpen() u32 {
    const built = buildFrameworks();
    if (built != abi.ok) return built;
    var msc_params: abi.StorageParam = .{
        .number_lun = app_cfg.ospirw_count,
        .vendor_id = &msc_vendor_id,
        .product_id = &msc_product_id,
        .product_rev = &msc_product_rev,
    };
    for (0..app_cfg.ospirw_count) |idx| {
        msc_params.lun[idx] = .{
            .last_lba = app_cfg.ospirw_sectors - 1,
            .block_length = app_cfg.ospirw_block_size,
            .media_type = abi.ux_media_fat_disk,
            .removable_flag = abi.ux_media_is_removable,
            .read_only_flag = abi.ux_false,
            .media_read = mscRead,
            .media_write = mscWrite,
            .media_status = mscStatus,
        };
    }
    var fw: abi.UsbFrameworks = .{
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
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = app_cfg.ospirw_usbx_pool_bytes,
        .pool = &usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops(),
        .class_driver = &abi.msc_driver,
        .class_param = &msc_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn ospirwDeviceWorker(_: u32) callconv(.c) void {
    if (ospi_dev.ospiProvision() != abi.ra8_ok_u16) return;
    var e = usbOpen();
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_class;
    e = abi.ux_dcd_ra8_usb_initialize(abi.ra8_usb_speed_fs);
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_dcd;
    e = abi.ra8_usb_device_attach(abi.ra8_usb_speed_fs, true);
    if (e != abi.ok) {
        @as(*volatile u32, &dbg_dev_err).* = e;
        return;
    }
    @as(*volatile u32, &dbg_dev_step).* = dev_step_attach;
    while (true) {
        @as(*volatile u32, &dbg_dev_step).* = dev_step_parked;
        _ = tx_rt._tx_thread_sleep(app_cfg.ospirw_idle_ticks);
    }
}

fn txApplicationDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&device_thread)), &dev_name, @ptrCast(&ospirwDeviceWorker), 0, &device_stack, app_cfg.ospirw_thread_stack, app_cfg.ospirw_dev_priority, app_cfg.ospirw_dev_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&host_thread)), &host_name, @ptrCast(&steps.ospirwHostWorker), 0, &host_stack, app_cfg.ospirw_host_stack, app_cfg.ospirw_host_priority, app_cfg.ospirw_host_priority, abi.tx_no_time_slice, abi.tx_auto_start, abi.tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = app_cfg.ospirw_baud,
        .leds_mask = abi.ra8_board_bringup_led1 | abi.ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.ra8_board_usb_port_fs, abi.ra8_board_usb_role_device) != abi.ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "ospirw.hs_vbus") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
    panicHalt();
}
