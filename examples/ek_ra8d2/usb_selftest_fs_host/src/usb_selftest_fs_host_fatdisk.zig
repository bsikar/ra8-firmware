//! Device-side synthesized FAT16 MRAM disk & USB-HS MSC worker for usb_selftest_fs_host.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;

var usbx_pool: [abi.usbx_pool_bytes]u8 align(8) = @splat(0);
var msc_vendor_id = "RA8D2   ".*;
var msc_product_id = "SELFTEST MRAM RO".*;
var msc_product_rev = "0001".*;
const fat_oem_name = "RA8D2FW ".*;
const fat_volume_label = "RA8D2 MRAM ".*;
const fat_fs_type = "FAT16   ".*;
const fat_file_name = "MRAM    BIN".*;

var dbg_read_calls: u32 = 0;
var dbg_dev_state: u32 = 0;
var dbg_ux_speed: u32 = 0;
var dbg_thr_runs: u32 = 0;
var dbg_thr_state: u32 = 0;
var dbg_state3_seen: u32 = 0;
var dbg_framework: u32 = 0;
var dbg_fw_len: u32 = 0;
var dbg_fw_fs_addr: u32 = 0;
var dbg_fw_hs_addr: u32 = 0;

const usb_dev: abi.DescDevice = .{
    .vid = 0x1209,
    .pid = 0x000F,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 SELFTEST",
    .serial = "00000006",
    .langid = abi.ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
};
const usb_msc_hs: abi.DescMsc = .{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 512, .high_speed = true };
const usb_msc_fs: abi.DescMsc = .{ .in_ep = 0x81, .out_ep = 0x02, .data_bytes = 64, .high_speed = false };

var device_framework_hs: [256]u8 = @splat(0);
var device_framework_hs_len: u32 = 0;
var device_framework_fs: [256]u8 = @splat(0);
var device_framework_fs_len: u32 = 0;
var string_framework: [256]u8 = @splat(0);
var string_framework_len: u32 = 0;
var language_id_framework: [4]u8 = @splat(0);
var language_id_framework_len: u32 = 0;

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
    @memcpy(out[3..11], &fat_oem_name);
    put16(out[11..13], abi.block_size_val);
    out[13] = 1;
    put16(out[14..16], abi.fat_reserved_sectors_val);
    out[16] = abi.fat_num_fats_val;
    put16(out[17..19], abi.fat_root_entries_val);
    put16(out[19..21], @truncate(abi.fat_total_sectors));
    out[21] = 0xF8;
    put16(out[22..24], abi.fat_fat_sectors_val);
    put16(out[24..26], 32);
    put16(out[26..28], 16);
    out[36] = 0x80;
    out[38] = 0x29;
    put32(out[39..43], 0x52A8D20A);
    @memcpy(out[43..54], &fat_volume_label);
    @memcpy(out[54..62], &fat_fs_type);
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
        else if (entry < abi.fat_last_mram_clus_val)
            @truncate(entry + 1)
        else if (entry == abi.fat_last_mram_clus_val)
            0xFFFF
        else
            0;
        put16(out[j * 2 ..][0..2], val);
    }
}

fn fatFillRoot(root_sector: u32, out: []u8) void {
    if (root_sector != 0) return;
    @memcpy(out[0..11], &fat_volume_label);
    out[11] = 0x08;
    @memcpy(out[32..43], &fat_file_name);
    out[32 + 11] = 0x01;
    put16(out[32 + 26 ..][0..2], @truncate(abi.fat_first_cluster_val));
    put32(out[32 + 28 ..][0..4], abi.mram_bytes_val);
}

fn fatFillSector(lba: u32, out: []u8) void {
    @memset(out, 0);
    if (lba == 0) {
        fatFillBoot(out);
        return;
    }
    if (lba < abi.fat_root_lba_val) {
        fatFillFat(lba - abi.fat_fat_lba_val, out);
        return;
    }
    if (lba < abi.fat_data_lba_val) {
        fatFillRoot(lba - abi.fat_root_lba_val, out);
        return;
    }
    const cluster = (lba - abi.fat_data_lba_val) + abi.fat_first_cluster_val;
    if (cluster <= abi.fat_last_mram_clus_val) {
        const offset = (cluster - abi.fat_first_cluster_val) * abi.block_size_val;
        const mram: [*]const u8 = @ptrFromInt(abi.mram_base_addr_val + offset);
        @memcpy(out, mram[0..abi.block_size_val]);
    }
}

fn mscRead(_: ?*anyopaque, _: u32, data_pointer: [*]u8, number_blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
    @as(*volatile u32, &dbg_read_calls).* += 1;
    if ((lba + number_blocks) > abi.fat_total_sectors) {
        media_status.* = abi.senseStatus(0x05, 0x21, 0x00);
        return abi.ux_error;
    }
    for (0..number_blocks) |i| {
        const idx: u32 = @intCast(i);
        fatFillSector(lba + idx, data_pointer[idx * abi.block_size_val ..][0..abi.block_size_val]);
    }
    media_status.* = 0;
    _ = abi.ra8_board_led_toggle(abi.ra8_board_led1);
    return abi.ux_success;
}

fn mscWrite(_: ?*anyopaque, _: u32, _: [*]u8, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = abi.senseStatus(0x07, 0x27, 0x00);
    return abi.ux_error;
}

fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.ux_success;
}

fn buildFrameworks() u32 {
    const hs = [_]abi.UsbClass{.{ .kind = abi.ra8_usb_class_msc, .payload = .{ .msc = usb_msc_hs } }};
    const fs = [_]abi.UsbClass{.{ .kind = abi.ra8_usb_class_msc, .payload = .{ .msc = usb_msc_fs } }};
    var cfg: abi.UsbDeviceCfg = .{ .desc = &usb_dev, .classes = &hs, .class_count = 1 };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_hs,
        .device_cap = device_framework_hs.len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
    };
    var err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.ok) return err;
    device_framework_hs_len = fw.device_len;
    cfg.classes = &fs;
    fw.device = &device_framework_fs;
    fw.device_cap = device_framework_fs.len;
    err = abi.ra8_usb_device_compose(&cfg, &fw);
    if (err != abi.ok) return err;
    device_framework_fs_len = fw.device_len;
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
        .media_type = abi.ux_media_fat_disk,
        .removable_flag = abi.ux_media_is_removable,
        .read_only_flag = abi.ux_true,
        .media_read = mscRead,
        .media_write = mscWrite,
        .media_status = mscStatus,
    };
    var fw: abi.UsbFrameworks = .{
        .device = &device_framework_fs,
        .device_cap = device_framework_fs.len,
        .device_len = device_framework_fs_len,
        .strings = &string_framework,
        .strings_cap = string_framework.len,
        .strings_len = string_framework_len,
        .langid = &language_id_framework,
        .langid_cap = language_id_framework.len,
        .langid_len = language_id_framework_len,
    };
    const cfg: abi.DeviceOpenCfg = .{
        .port = abi.ra8_usb_device_port_hs,
        .configuration = 1,
        .interface = 0,
        .pool_bytes = abi.usbx_pool_bytes,
        .pool = &usbx_pool,
        .frameworks = &fw,
        .hs_device_framework = &device_framework_hs,
        .hs_device_framework_len = device_framework_hs_len,
        .ops = abi.ux_device_port_stack_ops_with_dcd(),
        .class_driver = &abi.msc_driver,
        .class_param = &msc_params,
    };
    return abi.ra8_usb_device_open(&cfg);
}

pub fn selftestDeviceWorker(_: u32) callconv(.c) void {
    if (usbOpen() != abi.ok) return;
    if (abi.ra8_usb_device_attach(abi.ra8_usb_speed_hs, true) != abi.ok) return;
    @as(*volatile u32, &dbg_fw_fs_addr).* = @intFromPtr(&device_framework_fs);
    @as(*volatile u32, &dbg_fw_hs_addr).* = @intFromPtr(&device_framework_hs);
    while (true) {
        if (@import("ra8_usb_core_runtime").system.system_slave) |slave| {
            const base = @intFromPtr(slave);
            const dev_st = @as(*volatile u32, @ptrFromInt(base + 32)).*;
            @as(*volatile u32, &dbg_dev_state).* = dev_st;
            @as(*volatile u32, &dbg_ux_speed).* = @as(*volatile u32, @ptrFromInt(base + 348)).*;
            @as(*volatile u32, &dbg_framework).* = @as(*volatile u32, @ptrFromInt(base + 228)).*;
            @as(*volatile u32, &dbg_fw_len).* = @as(*volatile u32, @ptrFromInt(base + 232)).*;
            const thr_addr = base + 280 + 80;
            const thr_state = @as(*volatile u32, @ptrFromInt(thr_addr + 48)).*;
            @as(*volatile u32, &dbg_thr_state).* = thr_state;
            @as(*volatile u32, &dbg_thr_runs).* = @as(*volatile u32, @ptrFromInt(thr_addr + 4)).*;
            if (dev_st == abi.ux_device_configured) {
                @as(*volatile u32, &dbg_state3_seen).* += 1;
                if (thr_state == abi.tx_suspended) {
                    _ = abi._txe_thread_resume(@ptrFromInt(thr_addr));
                }
            }
        }
        _ = tx_rt._tx_thread_sleep(1);
    }
}
