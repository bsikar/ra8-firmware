//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded console formatters for the C6 Wi-Fi join application.

pub const Ra8C6linkMac = extern struct {
    octet: [6]u8 = @splat(0),
};

pub const k_c6_join_sck_hz: u32 = 5_000_000;
const k_ra8_board_pmod1_sci_channel: u32 = 2;
const k_ra8_c6link_frame_bytes: u32 = 1600;
const k_ra8_c6link_max_payload: u32 = 1588;
const k_ra8_c6link_mac_bytes: usize = 6;
const k_c6_join_str_max: usize = 256;
const k_c6_join_dec_radix: u32 = 10;
const k_c6_join_dec_digits: usize = 10;
const k_c6_join_hex_digits: u8 = 8;
const k_c6_join_hex_bits: u3 = 4;
const k_c6_join_hex_mask: u32 = 0x0F;
const k_c6_join_hex_alpha: u8 = 10;
pub const k_c6_join_hex_byte: u8 = 2;
const k_c6_join_ip_shifts = [4]u5{ 24, 16, 8, 0 };
const k_c6_join_ip_mask: u32 = 0xFF;

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}

pub export fn c6_join_puts(text: ?[*:0]const u8) callconv(.c) void {
    const ptr = text orelse return;
    var len: usize = 0;
    while (len < k_c6_join_str_max and ptr[len] != 0) : (len += 1) {}
    _ = ra8_board_uart_console_write(ptr, len);
}

pub export fn c6_join_put_u32(value: u32) callconv(.c) void {
    var digits: [k_c6_join_dec_digits]u8 = @splat(0);
    var count: usize = 0;
    var rest = value;
    while (true) {
        digits[count] = '0' + @as(u8, @intCast(rest % k_c6_join_dec_radix));
        rest /= k_c6_join_dec_radix;
        count += 1;
        if (rest == 0 or count >= k_c6_join_dec_digits) break;
    }
    var out: [k_c6_join_dec_digits]u8 = @splat(0);
    for (0..count) |i| out[i] = digits[count - 1 - i];
    _ = ra8_board_uart_console_write(&out, count);
}

pub export fn c6_join_put_hex(value: u32, digits: u8) callconv(.c) void {
    if (digits == 0 or digits > k_c6_join_hex_digits) return;
    var out: [k_c6_join_hex_digits]u8 = @splat(0);
    var i: u8 = 0;
    while (i < digits) : (i += 1) {
        const shift: u5 = @as(u5, @intCast(digits - 1 - i)) * k_c6_join_hex_bits;
        const nib: u8 = @intCast((value >> shift) & k_c6_join_hex_mask);
        out[i] = if (nib < k_c6_join_hex_alpha) '0' + nib else 'a' + (nib - k_c6_join_hex_alpha);
    }
    _ = ra8_board_uart_console_write(&out, digits);
}

pub export fn c6_join_put_ip(ip: u32) callconv(.c) void {
    for (k_c6_join_ip_shifts, 0..) |shift, i| {
        if (i != 0) c6_join_puts(".");
        c6_join_put_u32((ip >> shift) & k_c6_join_ip_mask);
    }
}

pub export fn c6_join_put_mac(mac: ?*const Ra8C6linkMac) callconv(.c) void {
    const m = mac orelse return;
    for (0..k_ra8_c6link_mac_bytes) |i| {
        if (i != 0) c6_join_puts(":");
        c6_join_put_hex(m.octet[i], k_c6_join_hex_byte);
    }
}

pub export fn c6_join_print_banner(cpuclk_hz: u32, pclka_hz: u32) callconv(.c) void {
    c6_join_puts("c6_join: EK-RA8D2 <-> ESP32-C6 Wi-Fi join + DHCP + reachability\r\n");
    c6_join_puts("c6_join: cpuclk0_hz=");
    c6_join_put_u32(cpuclk_hz);
    c6_join_puts(" pclka_hz=");
    c6_join_put_u32(pclka_hz);
    c6_join_puts("\r\n");
    c6_join_puts("c6_join: spi sci=");
    c6_join_put_u32(k_ra8_board_pmod1_sci_channel);
    c6_join_puts(" sck_hz=");
    c6_join_put_u32(k_c6_join_sck_hz);
    c6_join_puts(" frame_bytes=");
    c6_join_put_u32(k_ra8_c6link_frame_bytes);
    c6_join_puts(" max_payload=");
    c6_join_put_u32(k_ra8_c6link_max_payload);
    c6_join_puts("\r\n");
}
