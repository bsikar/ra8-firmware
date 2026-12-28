//! Synthesized FAT16 disk over OSPI NOR, SCSI callbacks, and console formatters.

const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");

pub const hex_chars_u16: u8 = 4;
pub const hex_chars_u32: u8 = 8;
const dec_chars_u32: usize = 10;

const fat_oem_name = "RA8D2FW ".*;
const fat_volume_label = "RA8D2 OSPI ".*;
const fat_fs_type = "FAT16   ".*;
const fat_file_name = "OSPI    BIN".*;

var dbg_read_calls: u32 = 0;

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
        else if (entry < app_cfg.fat_last_data_clus)
            @truncate(entry + 1)
        else if (entry == app_cfg.fat_last_data_clus)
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
    put32(out[32 + 28 ..][0..4], app_cfg.ospi_bytes);
}

pub fn patternFill(win_sector: u32, out: []u8) void {
    for (out, 0..) |*slot, i| {
        const idx: u32 = @intCast(i);
        slot.* = @truncate((win_sector * app_cfg.ospi_pat_smul) + (idx * app_cfg.ospi_pat_imul) + app_cfg.ospi_pat_bias);
    }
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
    if (cluster <= app_cfg.fat_last_data_clus) {
        const win_sector = cluster - abi.fat_first_cluster_val;
        const flash_addr = app_cfg.ospi_test_offset + (win_sector * abi.block_size_val);
        _ = abi.ra8_xspi_flash_read(app_cfg.ospi_instance, flash_addr, out.ptr, abi.block_size_val);
    }
}

pub fn mscRead(_: ?*anyopaque, _: u32, data_pointer: [*]u8, number_blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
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

pub fn mscWrite(_: ?*anyopaque, _: u32, _: [*]u8, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = abi.senseStatus(0x07, 0x27, 0x00);
    return abi.ux_error;
}

pub fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.ux_success;
}

fn nibbleToHex(nibble: u32) u8 {
    return if (nibble < 10) @intCast('0' + nibble) else @intCast('A' + nibble - 10);
}

pub fn printStr(text: []const u8) u32 {
    return abi.ra8_board_uart_console_write(text.ptr, text.len);
}

pub fn printDec(value: u32) u32 {
    var scratch: [dec_chars_u32]u8 = @splat(0);
    var out: [dec_chars_u32]u8 = @splat(0);
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return abi.ra8_board_uart_console_write(&out, 1);
    }
    var count: usize = 0;
    while (v != 0 and count < dec_chars_u32) : (count += 1) {
        scratch[count] = @intCast('0' + (v % 10));
        v /= 10;
    }
    for (0..count) |i| {
        out[i] = scratch[count - 1 - i];
    }
    return abi.ra8_board_uart_console_write(&out, count);
}

pub fn printHex(value: u32, digits: u8) u32 {
    var out: [hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > hex_chars_u32) hex_chars_u32 else digits;
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - @as(u8, @intCast(i))) * 4);
        out[i] = nibbleToHex((value >> shift) & 0xF);
    }
    return abi.ra8_board_uart_console_write(&out, width);
}

pub fn printFail(what: []const u8, err: u32) void {
    _ = printStr("ra8d2 selftest: FAIL ");
    _ = printStr(what);
    _ = printStr(" err=0x");
    _ = printHex(err, hex_chars_u32);
    _ = printStr("\r\n");
}
