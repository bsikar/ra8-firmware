//! USB self-loop config A: HS host reads the FS device's MSC MRAM disk.

const abi = @import("usb_abi.zig");
const steps = @import("usb_selftest_hs_host_steps.zig");

var s_tx_kernel_up: bool = false;
var s_device_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_device_stack: [abi.k_thread_stack]u8 align(8) = @splat(0);
var s_host_thread: [abi.k_tx_thread_bytes]u8 align(4) = @splat(0);
var s_host_stack: [abi.k_host_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [abi.k_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_msc_vendor_id = "RA8D2   ".*;
var s_msc_product_id = "SELFTEST MRAM RO".*;
var s_msc_product_rev = "0001".*;
const s_fat_oem_name = "RA8D2FW ".*;
const s_fat_volume_label = "RA8D2 MRAM ".*;
const s_fat_fs_type = "FAT16   ".*;
const s_fat_file_name = "MRAM    BIN".*;
var s_dbg_read_calls: u32 = 0;

const k_usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x000E,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SELFTEST",
    .serial = "00000004",
    .langid = abi.k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};
const k_usb_msc_fs: abi.DescMsc = .{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 64, .high_speed = false };
var s_device_framework_fs: [256]u8 = @splat(0);
var s_device_framework_fs_len: u32 = 0;
var s_string_framework: [256]u8 = @splat(0);
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [4]u8 = @splat(0);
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

fn put16(dst: []u8, value: u16) void {
    dst[0] = @truncate(value);
    dst[1] = @truncate(value >> 8);
}

fn put32(dst: []u8, value: u32) void {
    put16(dst[0..2], @truncate(value));
    put16(dst[2..4], @truncate(value >> 16));
}

fn fatFillBoot(out: []u8) void {
    out[0] = 0xEB;
    out[1] = 0x3C;
    out[2] = 0x90;
    @memcpy(out[3..11], &s_fat_oem_name);
    put16(out[11..13], abi.k_block_size);
    out[13] = 1;
    put16(out[14..16], abi.k_fat_reserved_sectors);
    out[16] = abi.k_fat_num_fats;
    put16(out[17..19], abi.k_fat_root_entries);
    put16(out[19..21], @truncate(abi.k_fat_total_sectors));
    out[21] = 0xF8;
    put16(out[22..24], abi.k_fat_fat_sectors);
    put16(out[24..26], 32);
    put16(out[26..28], 16);
    out[36] = 0x80;
    out[38] = 0x29;
    put32(out[39..43], 0x52A8D20A);
    @memcpy(out[43..54], &s_fat_volume_label);
    @memcpy(out[54..62], &s_fat_fs_type);
    out[510] = 0x55;
    out[511] = 0xAA;
}

fn fatFillFat(fat_sector: u32, out: []u8) void {
    const first_entry = fat_sector * 256;
    for (0..256) |j| {
        const entry = first_entry + @as(u32, @intCast(j));
        const val: u16 = if (entry == 0)
            0xFFF8
        else if (entry == 1)
            0xFFFF
        else if (entry < abi.k_fat_last_mram_clus)
            @truncate(entry + 1)
        else if (entry == abi.k_fat_last_mram_clus)
            0xFFFF
        else
            0;
        put16(out[j * 2 ..][0..2], val);
    }
}

fn fatFillRoot(root_sector: u32, out: []u8) void {
    if (root_sector != 0) return;
    @memcpy(out[0..11], &s_fat_volume_label);
    out[11] = 0x08;
    @memcpy(out[32..43], &s_fat_file_name);
    out[32 + 11] = 0x01;
    put16(out[32 + 26 ..][0..2], @truncate(abi.k_fat_first_cluster));
    put32(out[32 + 28 ..][0..4], abi.k_mram_bytes);
}

fn fatFillSector(lba: u32, out: []u8) void {
    @memset(out, 0);
    if (lba == 0) {
        fatFillBoot(out);
        return;
    }
    if (lba < abi.k_fat_root_lba) {
        fatFillFat(lba - abi.k_fat_fat_lba, out);
        return;
    }
    if (lba < abi.k_fat_data_lba) {
        fatFillRoot(lba - abi.k_fat_root_lba, out);
        return;
    }
    const cluster = (lba - abi.k_fat_data_lba) + abi.k_fat_first_cluster;
    if (cluster <= abi.k_fat_last_mram_clus) {
        const offset = (cluster - abi.k_fat_first_cluster) * abi.k_block_size;
        const mram: [*]const u8 = @ptrFromInt(abi.k_mram_base_addr + offset);
        @memcpy(out, mram[0..abi.k_block_size]);
    }
}

fn mscRead(_: ?*anyopaque, _: u32, data_pointer: [*]u8, number_blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
    @as(*volatile u32, &s_dbg_read_calls).* += 1;
    if ((lba + number_blocks) > abi.k_fat_total_sectors) {
        media_status.* = abi.senseStatus(0x05, 0x21, 0x00);
        return abi.k_ux_error;
    }
    for (0..number_blocks) |i| {
        const idx: u32 = @intCast(i);
        fatFillSector(lba + idx, data_pointer[idx * abi.k_block_size ..][0..abi.k_block_size]);
    }
    media_status.* = 0;
    _ = abi.ra8_board_led_toggle(abi.k_ra8_board_led1);
    return abi.k_ux_success;
}

fn mscWrite(_: ?*anyopaque, _: u32, _: [*]u8, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = abi.senseStatus(0x07, 0x27, 0x00);
    return abi.k_ux_error;
}

fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.k_ux_success;
}

fn buildFrameworks() u32 {
    const fs = [_]abi.UsbClass{.{ .kind = abi.k_ra8_usb_class_msc, .payload = .{ .msc = k_usb_msc_fs } }};
    const cfg: abi.UsbDeviceCfg = .{ .desc = &k_usb_dev, .classes = &fs, .class_count = 1 };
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
    s_device_framework_fs_len = fw.device_len;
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
        .media_read = mscRead,
        .media_write = mscWrite,
        .media_status = mscStatus,
    };
    var fw: abi.UsbFrameworks = .{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .device_len = s_device_framework_fs_len,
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

fn selftestDeviceWorker(_: u32) callconv(.c) void {
    if (usbOpen() != abi.k_ra8_ok) return;
    if (abi.ra8_usb_device_attach(abi.k_ra8_usb_speed_fs, true) != abi.k_ra8_ok) return;
    while (true) _ = abi._tx_thread_sleep(abi.k_idle_ticks);
}

fn selftestHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.k_boot_wait_ticks);
    while (true) {
        if (steps.selftestHostPass() == abi.k_ra8_ok) break;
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

export fn main() callconv(.c) void {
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
