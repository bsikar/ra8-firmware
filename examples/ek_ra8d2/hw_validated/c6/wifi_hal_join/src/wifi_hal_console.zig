//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded console formatters for the HAL Wi-Fi join application.

pub const Ra8WifiMac = extern struct {
    octet: [6]u8 = @splat(0),
};

const k_ra8_wifi_mac_bytes: usize = 6;
const k_wifi_hal_sck_hz: u32 = 5000000;
const k_wifi_hal_str_max: usize = 256;
const k_wifi_hal_dec_digits: usize = 10;
const k_wifi_hal_hex_digits: usize = 8;
const k_ra8_c6link_frame_bytes: u32 = 1600;
const k_ra8_board_pmod1_sci_channel: u32 = 2;

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}

pub export fn wifi_hal_puts(text: ?[*:0]const u8) callconv(.c) void {
    const t = text orelse return;
    var len: usize = 0;
    while (len < k_wifi_hal_str_max and t[len] != 0) : (len += 1) {}
    _ = ra8_board_uart_console_write(t, len);
}

pub export fn wifi_hal_put_u32(value: u32) callconv(.c) void {
    var digits: [k_wifi_hal_dec_digits]u8 = @splat(0);
    var count: usize = 0;
    var rest = value;
    while (true) {
        digits[count] = '0' + @as(u8, @intCast(rest % 10));
        rest /= 10;
        count += 1;
        if (rest == 0 or count >= k_wifi_hal_dec_digits) break;
    }
    var out: [k_wifi_hal_dec_digits]u8 = @splat(0);
    for (0..count) |i| {
        out[i] = digits[count - 1 - i];
    }
    _ = ra8_board_uart_console_write(&out, count);
}

pub export fn wifi_hal_put_i32(value: i32) callconv(.c) void {
    var magnitude: u32 = @bitCast(value);
    if (value < 0) {
        wifi_hal_puts("-");
        magnitude = ~magnitude +% 1;
    }
    wifi_hal_put_u32(magnitude);
}

pub export fn wifi_hal_put_text(text: ?[*]const u8, len: usize) callconv(.c) void {
    const t = text orelse return;
    if (len == 0) return;
    var out: [k_wifi_hal_str_max]u8 = @splat(0);
    const capped = @min(len, k_wifi_hal_str_max);
    for (0..capped) |i| {
        const ch = t[i];
        out[i] = if (ch >= 0x20 and ch <= 0x7E) ch else '.';
    }
    _ = ra8_board_uart_console_write(&out, capped);
}

pub export fn wifi_hal_put_hex(value: u32, digits: u8) callconv(.c) void {
    if (digits == 0 or digits > k_wifi_hal_hex_digits) return;
    var out: [k_wifi_hal_hex_digits]u8 = @splat(0);
    for (0..digits) |i| {
        const shift: u5 = @intCast((digits - 1 - i) * 4);
        const nibble: u8 = @intCast((value >> shift) & 0x0F);
        out[i] = if (nibble < 10) '0' + nibble else 'a' + (nibble - 10);
    }
    _ = ra8_board_uart_console_write(&out, digits);
}

pub export fn wifi_hal_put_ip(ip: u32) callconv(.c) void {
    const shifts = [_]u5{ 24, 16, 8, 0 };
    for (shifts, 0..) |sh, i| {
        if (i != 0) wifi_hal_puts(".");
        wifi_hal_put_u32((ip >> sh) & 0xFF);
    }
}

pub export fn wifi_hal_put_mac(mac_opt: ?*const Ra8WifiMac) callconv(.c) void {
    const mac = mac_opt orelse return;
    for (0..k_ra8_wifi_mac_bytes) |i| {
        if (i != 0) wifi_hal_puts(":");
        wifi_hal_put_hex(mac.octet[i], 2);
    }
}

pub export fn wifi_hal_print_banner(cpuclk_hz: u32, pclka_hz: u32) callconv(.c) void {
    wifi_hal_puts("wifi_hal: EK-RA8D2 <-> ESP32-C6 Wi-Fi join + DHCP via fw_wifi\r\n");
    wifi_hal_puts("wifi_hal: cpuclk0_hz=");
    wifi_hal_put_u32(cpuclk_hz);
    wifi_hal_puts(" pclka_hz=");
    wifi_hal_put_u32(pclka_hz);
    wifi_hal_puts("\r\n");
    wifi_hal_puts("wifi_hal: spi sci=");
    wifi_hal_put_u32(k_ra8_board_pmod1_sci_channel);
    wifi_hal_puts(" sck_hz=");
    wifi_hal_put_u32(k_wifi_hal_sck_hz);
    wifi_hal_puts(" frame_bytes=");
    wifi_hal_put_u32(k_ra8_c6link_frame_bytes);
    wifi_hal_puts("\r\n");
}
