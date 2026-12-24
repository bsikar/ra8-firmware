//! Synthesized FAT16 disk over OSPI NOR, SCSI callbacks, and console formatters.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");

pub const k_hex_chars_u16: u8 = 4;
pub const k_hex_chars_u32: u8 = 8;
const k_dec_chars_u32: usize = 10;

const s_fat_oem_name = "RA8D2FW ".*;
const s_fat_volume_label = "RA8D2 OSPI ".*;
const s_fat_fs_type = "FAT16   ".*;
const s_fat_file_name = "OSPI    BIN".*;

var s_dbg_read_calls: u32 = 0;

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
        else if (entry < app_cfg.k_fat_last_data_clus)
            @truncate(entry + 1)
        else if (entry == app_cfg.k_fat_last_data_clus)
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
    put32(out[32 + 28 ..][0..4], app_cfg.k_ospi_bytes);
}

pub fn patternFill(win_sector: u32, out: []u8) void {
    for (out, 0..) |*slot, i| {
        const idx: u32 = @intCast(i);
        slot.* = @truncate((win_sector * app_cfg.k_ospi_pat_smul) + (idx * app_cfg.k_ospi_pat_imul) + app_cfg.k_ospi_pat_bias);
    }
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
    if (cluster <= app_cfg.k_fat_last_data_clus) {
        const win_sector = cluster - abi.k_fat_first_cluster;
        const flash_addr = app_cfg.k_ospi_test_offset + (win_sector * abi.k_block_size);
        _ = abi.ra8_xspi_flash_read(app_cfg.k_ospi_instance, flash_addr, out.ptr, abi.k_block_size);
    }
}

pub fn mscRead(_: ?*anyopaque, _: u32, data_pointer: [*]u8, number_blocks: u32, lba: u32, media_status: *u32) callconv(.c) u32 {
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

pub fn mscWrite(_: ?*anyopaque, _: u32, _: [*]u8, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = abi.senseStatus(0x07, 0x27, 0x00);
    return abi.k_ux_error;
}

pub fn mscStatus(_: ?*anyopaque, _: u32, _: u32, media_status: *u32) callconv(.c) u32 {
    media_status.* = 0;
    return abi.k_ux_success;
}

fn nibbleToHex(nibble: u32) u8 {
    return if (nibble < 10) @intCast('0' + nibble) else @intCast('A' + nibble - 10);
}

fn cStrSlice(text: [*:0]const u8) []const u8 {
    var len: usize = 0;
    while (len < abi.k_print_cap and text[len] != 0) : (len += 1) {}
    return text[0..len];
}

pub fn printStr(text: []const u8) u32 {
    return abi.ra8_board_uart_console_write(text.ptr, text.len);
}

pub fn printDec(value: u32) u32 {
    var scratch: [k_dec_chars_u32]u8 = @splat(0);
    var out: [k_dec_chars_u32]u8 = @splat(0);
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return abi.ra8_board_uart_console_write(&out, 1);
    }
    var count: usize = 0;
    while (v != 0 and count < k_dec_chars_u32) : (count += 1) {
        scratch[count] = @intCast('0' + (v % 10));
        v /= 10;
    }
    for (0..count) |i| {
        out[i] = scratch[count - 1 - i];
    }
    return abi.ra8_board_uart_console_write(&out, count);
}

pub fn printHex(value: u32, digits: u8) u32 {
    var out: [k_hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > k_hex_chars_u32) k_hex_chars_u32 else digits;
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - @as(u8, @intCast(i))) * 4);
        out[i] = nibbleToHex((value >> shift) & 0xF);
    }
    return abi.ra8_board_uart_console_write(&out, width);
}

pub fn printFail(what: [*:0]const u8, err: u32) void {
    _ = printStr("ra8d2 selftest: FAIL ");
    _ = printStr(cStrSlice(what));
    _ = printStr(" err=0x");
    _ = printHex(err, k_hex_chars_u32);
    _ = printStr("\r\n");
}
