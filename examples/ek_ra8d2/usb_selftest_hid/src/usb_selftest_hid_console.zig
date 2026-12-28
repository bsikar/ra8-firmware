//! SCI8 console formatters & report pattern helper for usb_selftest_hid.

const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");

pub const hex_chars_u16: u8 = 4;
pub const hex_chars_u32: u8 = 8;
const dec_chars_u32: usize = 10;

pub fn fillReportBody(out: []u8) void {
    var i: usize = app_cfg.hid_body_idx;
    while (i < out.len) : (i += 1) {
        const idx: u32 = @intCast(i);
        out[i] = @truncate((idx * app_cfg.hid_pat_idx_mul) + app_cfg.hid_pat_bias);
    }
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
    _ = printStr("ra8d2 hid: FAIL ");
    _ = printStr(what);
    _ = printStr(" err=0x");
    _ = printHex(err, hex_chars_u32);
    _ = printStr("\r\n");
}
