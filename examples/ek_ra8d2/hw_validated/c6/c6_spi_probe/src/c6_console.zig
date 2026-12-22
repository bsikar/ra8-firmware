//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded console formatters for the ESP32-C6 SPI probe.

const k_c6_probe_str_max: usize = 96;
const k_c6_fmt_dec_radix: u32 = 10;
const k_c6_fmt_dec_digits: usize = 10;
const k_c6_fmt_hex_max: u8 = 8;
const k_c6_fmt_hex_bits: u3 = 4;
const k_c6_fmt_hex_mask: u32 = 0x0F;
const k_c6_fmt_hex_alpha: u8 = 10;

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}

pub export fn c6_probe_puts(text: ?[*:0]const u8) callconv(.c) void {
    const ptr = text orelse return;
    var len: usize = 0;
    while (len < k_c6_probe_str_max and ptr[len] != 0) : (len += 1) {}
    _ = ra8_board_uart_console_write(ptr, len);
}

pub export fn c6_probe_put_u32(value: u32) callconv(.c) void {
    var digits: [k_c6_fmt_dec_digits]u8 = @splat(0);
    var count: usize = 0;
    var rest = value;
    while (true) {
        digits[count] = '0' + @as(u8, @intCast(rest % k_c6_fmt_dec_radix));
        rest /= k_c6_fmt_dec_radix;
        count += 1;
        if (rest == 0 or count >= k_c6_fmt_dec_digits) break;
    }
    var out: [k_c6_fmt_dec_digits]u8 = @splat(0);
    for (0..count) |i| out[i] = digits[count - 1 - i];
    _ = ra8_board_uart_console_write(&out, count);
}

pub export fn c6_probe_put_hex(value: u32, digits: u8) callconv(.c) void {
    if (digits == 0 or digits > k_c6_fmt_hex_max) return;
    var out: [k_c6_fmt_hex_max]u8 = @splat(0);
    var i: u8 = 0;
    while (i < digits) : (i += 1) {
        const shift: u5 = @as(u5, @intCast(digits - 1 - i)) * k_c6_fmt_hex_bits;
        const nib: u8 = @intCast((value >> shift) & k_c6_fmt_hex_mask);
        out[i] = if (nib < k_c6_fmt_hex_alpha) '0' + nib else 'a' + (nib - k_c6_fmt_hex_alpha);
    }
    _ = ra8_board_uart_console_write(&out, digits);
}
