//! USB self-loop: HS host verifies 1 MiB OSPI NOR FAT16 volume on FS MSC device.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const fmt = @import("usb_selftest_ospi_format.zig");
const host = @import("usb_selftest_ospi_host.zig");

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_device_stack: [abi.k_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_host_stack: [abi.k_host_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [abi.k_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_msc_vendor_id = "RA8D2   ".*;
var s_msc_product_id = "SELFTEST OSPI RO".*;
var s_msc_product_rev = "0001".*;
var s_dbg_ospi_id: u32 = 0;
var s_dbg_ospi_prov: u32 = abi.k_no_mismatch;
var s_ospi_chunk: [app_cfg.k_ospi_erase_sector]u8 = @splat(0);

const k_usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0010,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SELFTEST",
    .serial = "00000010",
    .langid = abi.k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};
const k_usb_msc: abi.DescMsc = .{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 64, .high_speed = false };
var s_device_framework_fs: [256]u8 = @splat(0);
var s_string_framework: [256]u8 = @splat(0);
var s_language_id_framework: [4]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework_len: u32 = 0;
var s_language_id_framework_len: u32 = 0;

var s_dev_name = "selftest_device".*;
var s_host_name = "selftest_host".*;

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &s_tx_kernel_up).*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn buildFrameworks() u32 {
    const funcs = [_]abi.UsbClass{.{ .kind = abi.k_ra8_usb_class_msc, .payload = .{ .msc = k_usb_msc } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &k_usb_dev, .classes = &funcs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    const err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.k_ra8_ok) return err;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return abi.k_ra8_ok;
}

fn usbOpen() u32 {
    const built = buildFrameworks();
    if (built != abi.k_ra8_ok) return built;
    var msc_params: abi.StorageParam = .{
        .number_lun = 1,
        .vendor_id = &s_msc_vendor_id,
        .product_id = &s_msc_product_id,
        .product_rev = &s_msc_product_rev,
    };
    msc_params.lun[0] = .{
        .last_lba = abi.k_fat_total_sectors - 1,
        .block_length = abi.k_block_size,
        .media_type = abi.k_ux_media_fat_disk,
        .removable_flag = abi.k_ux_media_is_removable,
        .read_only_flag = abi.k_ux_true,
        .media_read = fmt.mscRead,
        .media_write = fmt.mscWrite,
        .media_status = fmt.mscStatus,
    };
    var fw: abi.UsbFrameworks = .{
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
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.k_ra8_usb_device_port_fs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = abi.k_usbx_pool_bytes,
        .pool = &s_usbx_pool,
        .frameworks = &fw,
        .ops = abi.ux_device_port_stack_ops_with_dcd(),
        .class_driver = &abi.k_msc_driver,
        .class_param = &msc_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn ospiWritePattern() u16 {
    const sec_per_erase = app_cfg.k_ospi_erase_sector / abi.k_block_size;
    for (0..app_cfg.k_ospi_erase_count) |e| {
        const addr = app_cfg.k_ospi_test_offset + (@as(u32, @intCast(e)) * app_cfg.k_ospi_erase_sector);
        const err = abi.ra8_xspi_flash_erase_sector(app_cfg.k_ospi_instance, addr);
        if (err != abi.k_ra8_ok_u16) return err;
    }
    for (0..app_cfg.k_ospi_erase_count) |e| {
        for (0..sec_per_erase) |s| {
            const win_sec = (@as(u32, @intCast(e)) * sec_per_erase) + @as(u32, @intCast(s));
            fmt.patternFill(win_sec, s_ospi_chunk[s * abi.k_block_size ..][0..abi.k_block_size]);
        }
        const addr = app_cfg.k_ospi_test_offset + (@as(u32, @intCast(e)) * app_cfg.k_ospi_erase_sector);
        const err = abi.ra8_xspi_flash_program(app_cfg.k_ospi_instance, addr, &s_ospi_chunk, app_cfg.k_ospi_erase_sector);
        if (err != abi.k_ra8_ok_u16) return err;
    }
    return abi.k_ra8_ok_u16;
}

fn ospiProvision() u16 {
    _ = abi.ra8_board_io_expander_set_octospi_active();
    var err = abi.ra8_board_xspi_pins_init();
    if (err != abi.k_ra8_ok_u16) {
        @as(*volatile u32, &s_dbg_ospi_prov).* = err;
        return err;
    }
    err = abi.ra8_xspi_init(app_cfg.k_ospi_instance, abi.k_ra8_xspi_lio_1s1s1s);
    if (err != abi.k_ra8_ok_u16) {
        @as(*volatile u32, &s_dbg_ospi_prov).* = err;
        return err;
    }
    var id: u32 = 0;
    _ = abi.ra8_xspi_flash_read_id(app_cfg.k_ospi_instance, &id);
    @as(*volatile u32, &s_dbg_ospi_id).* = id;
    err = ospiWritePattern();
    @as(*volatile u32, &s_dbg_ospi_prov).* = err;
    return err;
}

fn selftestDeviceWorker(_: u32) callconv(.c) void {
    if (ospiProvision() != abi.k_ra8_ok_u16) return;
    if (usbOpen() != abi.k_ra8_ok) return;
    if (abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true) != abi.k_ra8_ok) return;
    while (true) _ = abi._tx_thread_sleep(abi.k_idle_ticks);
}

fn selftestHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.k_boot_wait_ticks);
    while (true) {
        if (host.selftestHostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(abi.k_retry_ticks);
    }
    while (true) _ = abi._tx_thread_sleep(abi.k_idle_ticks);
}

export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    @as(*volatile bool, &s_tx_kernel_up).* = true;
    _ = abi._txe_thread_create(&s_device_thread, &s_dev_name, selftestDeviceWorker, 0, &s_device_stack, abi.k_thread_stack, abi.k_dev_priority, abi.k_dev_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
    _ = abi._txe_thread_create(&s_host_thread, &s_host_name, selftestHostWorker, 0, &s_host_stack, abi.k_host_stack, abi.k_host_priority, abi.k_host_priority, abi.k_tx_no_time_slice, abi.k_tx_auto_start, abi.k_tx_thread_bytes);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.k_baud,
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "selftest.hs_vbus") != abi.k_ra8_ok) panicHalt();
    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
