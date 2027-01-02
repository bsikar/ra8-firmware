//! USB self-loop: HS host verifies 1 MiB OSPI NOR FAT16 volume on FS MSC device.

const rtos_rt = @import("rtos_runtime");
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");
const fmt = @import("usb_selftest_ospi_format.zig");
const host = @import("usb_selftest_ospi_host.zig");

var tx_kernel_up: bool = false;
var device_thread: rtos_rt.Thread = .{};
var device_stack: [abi.thread_stack_val]u8 align(8) = @splat(0);
var host_thread: rtos_rt.Thread = .{};
var host_stack: [abi.host_stack_val]u8 align(8) = @splat(0);
var usb_pool: [abi.usb_pool_bytes]u8 align(8) = @splat(0);
var msc_vendor_id = "RA8D2   ".*;
var msc_product_id = "SELFTEST OSPI RO".*;
var msc_product_rev = "0001".*;
var dbg_ospi_id: u32 = 0;
var dbg_ospi_prov: u32 = abi.no_mismatch_val;
var ospi_chunk: [app_cfg.ospi_erase_sector]u8 = @splat(0);

const usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x0010,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SELFTEST",
    .serial = "00000010",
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

export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    if (@as(*volatile bool, &tx_kernel_up).*) {
        abi.timerInterrupt();
        abi.usb_dcd_irq_reenable();
    }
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
        .number_lun = 1,
        .vendor_id = &msc_vendor_id,
        .product_id = &msc_product_id,
        .product_rev = &msc_product_rev,
    };
    msc_params.lun[0] = .{
        .last_lba = abi.fat_total_sectors - 1,
        .block_length = abi.block_size_val,
        .media_type = abi.usb_media_fat_disk,
        .removable_flag = abi.usb_media_is_removable,
        .read_only_flag = abi.usb_true,
        .media_read = fmt.mscRead,
        .media_write = fmt.mscWrite,
        .media_status = fmt.mscStatus,
    };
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
        .pool_bytes = abi.usb_pool_bytes,
        .pool = &usb_pool,
        .frameworks = &fw,
        .ops = abi.usb_device_port_stack_ops_with_dcd(),
        .class_driver = &abi.msc_driver,
        .class_param = &msc_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

fn ospiWritePattern() u16 {
    const sec_per_erase = app_cfg.ospi_erase_sector / abi.block_size_val;
    for (0..app_cfg.ospi_erase_count) |e| {
        const addr = app_cfg.ospi_test_offset + (@as(u32, @intCast(e)) * app_cfg.ospi_erase_sector);
        const err = abi.ra8_xspi_flash_erase_sector(app_cfg.ospi_instance, addr);
        if (err != abi.ra8_ok_u16) return err;
    }
    for (0..app_cfg.ospi_erase_count) |e| {
        for (0..sec_per_erase) |s| {
            const win_sec = (@as(u32, @intCast(e)) * sec_per_erase) + @as(u32, @intCast(s));
            fmt.patternFill(win_sec, ospi_chunk[s * abi.block_size_val ..][0..abi.block_size_val]);
        }
        const addr = app_cfg.ospi_test_offset + (@as(u32, @intCast(e)) * app_cfg.ospi_erase_sector);
        const err = abi.ra8_xspi_flash_program(app_cfg.ospi_instance, addr, &ospi_chunk, app_cfg.ospi_erase_sector);
        if (err != abi.ra8_ok_u16) return err;
    }
    return abi.ra8_ok_u16;
}

fn ospiProvision() u16 {
    _ = abi.ra8_board_io_expander_set_octospi_active();
    var err = abi.ra8_board_xspi_pins_init();
    if (err != abi.ra8_ok_u16) {
        @as(*volatile u32, &dbg_ospi_prov).* = err;
        return err;
    }
    err = abi.ra8_xspi_init(app_cfg.ospi_instance, abi.ra8_xspi_lio_1s1s1s);
    if (err != abi.ra8_ok_u16) {
        @as(*volatile u32, &dbg_ospi_prov).* = err;
        return err;
    }
    var id: u32 = 0;
    _ = abi.ra8_xspi_flash_read_id(app_cfg.ospi_instance, &id);
    @as(*volatile u32, &dbg_ospi_id).* = id;
    err = ospiWritePattern();
    @as(*volatile u32, &dbg_ospi_prov).* = err;
    return err;
}

fn selftestDeviceWorker(_: usize) void {
    if (ospiProvision() != abi.ra8_ok_u16) return;
    if (usbOpen() != abi.ok) return;
    if (abi.ra8_usb_device_attach(abi.ra8_usb_speed_fs, true) != abi.ok) return;
    while (true) rtos_rt.sleepTicks(abi.idle_ticks);
}

fn selftestHostWorker(_: usize) void {
    rtos_rt.sleepTicks(abi.boot_wait_ticks);
    while (true) {
        if (host.selftestHostPass() == abi.ok) break;
        rtos_rt.sleepTicks(abi.retry_ticks);
    }
    while (true) rtos_rt.sleepTicks(abi.idle_ticks);
}

fn appDefine(_: ?*anyopaque) void {
    @as(*volatile bool, &tx_kernel_up).* = true;
    device_thread.spawn(.{ .name = "device_thread", .entry = &selftestDeviceWorker, .stack = &device_stack, .priority = abi.dev_priority }) catch {};
    host_thread.spawn(.{ .name = "host_thread", .entry = &selftestHostWorker, .stack = &host_stack, .priority = abi.host_priority }) catch {};
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.baud_val,
        .leds_mask = abi.ra8_board_bringup_led1 | abi.ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.ra8_board_usb_port_fs, abi.ra8_board_usb_role_device) != abi.ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.ra8_board_usbhs_pin_vbus, abi.ra8_psel_usb_hs, "selftest.hs_vbus") != abi.ok) panicHalt();
    abi.ra8_isr_globals_enable();
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
    panicHalt();
}
