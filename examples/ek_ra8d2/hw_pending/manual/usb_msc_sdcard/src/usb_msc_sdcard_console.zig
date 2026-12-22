//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SCI8 (J-Link OB CDC) console formatters for the live-SD MSC device.

const k_ra8_ok: u16 = 0;

const k_sdmsc_print_cap: u32 = 160;
const k_sdmsc_hex_chars_u32: u8 = 8;
const k_sdmsc_dec_chars_u32: u8 = 10;
const k_sdmsc_nibble_bits: u5 = 4;
const k_sdmsc_hex_digit_split: u32 = 10;
const k_sdmsc_nibble_mask: u32 = 0xF;
const k_sdmsc_dec_radix: u32 = 10;

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}

fn nibbleToHex(nibble: u32) u8 {
    if (nibble < k_sdmsc_hex_digit_split) {
        return @intCast('0' + nibble);
    }
    return @intCast('A' + nibble - k_sdmsc_hex_digit_split);
}

fn boundedStrLen(text: [*:0]const u8) u32 {
    var len: u32 = 0;
    while (len < k_sdmsc_print_cap) : (len += 1) {
        if (text[len] == 0) break;
    }
    return len;
}

fn sciWrite(data: [*]const u8, len: u32) u16 {
    return ra8_board_uart_console_write(data, len);
}

pub export fn sdmsc_print(text: [*:0]const u8) callconv(.c) u16 {
    return sciWrite(@ptrCast(text), boundedStrLen(text));
}

pub export fn sdmsc_print_dec(value: u32) callconv(.c) u16 {
    var scratch: [k_sdmsc_dec_chars_u32]u8 = @splat(0);
    var out: [k_sdmsc_dec_chars_u32]u8 = @splat(0);
    var count: u8 = 0;
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return sciWrite(&out, 1);
    }
    while (v != 0) {
        if (count >= k_sdmsc_dec_chars_u32) break;
        scratch[count] = @intCast('0' + (v % k_sdmsc_dec_radix));
        v /= k_sdmsc_dec_radix;
        count += 1;
    }
    for (0..count) |i| {
        out[i] = scratch[count - 1 - i];
    }
    return sciWrite(&out, count);
}

pub export fn sdmsc_print_hex(value: u32, digits: u8) callconv(.c) u16 {
    var out: [k_sdmsc_hex_chars_u32]u8 = @splat(0);
    const width: u8 = @min(digits, k_sdmsc_hex_chars_u32);
    for (0..width) |i| {
        const shift: u5 = @intCast((@as(u32, width) - 1 - @as(u32, @intCast(i))) * k_sdmsc_nibble_bits);
        out[i] = nibbleToHex((value >> shift) & k_sdmsc_nibble_mask);
    }
    return sciWrite(&out, width);
}

pub export fn sdmsc_print_fail(what: [*:0]const u8, err: u16) callconv(.c) u16 {
    var e = sdmsc_print("usb_msc_sdcard: FAIL ");
    if (e != k_ra8_ok) return e;
    e = sdmsc_print(what);
    if (e != k_ra8_ok) return e;
    e = sdmsc_print(" err=0x");
    if (e != k_ra8_ok) return e;
    e = sdmsc_print_hex(err, k_sdmsc_hex_chars_u32);
    if (e != k_ra8_ok) return e;
    return sdmsc_print("\r\n");
}
