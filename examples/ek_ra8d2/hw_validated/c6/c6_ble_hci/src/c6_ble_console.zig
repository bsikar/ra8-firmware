//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded UART console formatters for the C6 BLE HCI example.

const k_c6_ble_uart_baud: u32 = 115200;
const k_c6_ble_sck_hz: u32 = 5000000;
const k_ra8_board_pmod1_sci_channel: u32 = 2;

const k_c6_ble_str_max: usize = 256;
const k_c6_ble_dec_digits: usize = 10;
const k_c6_ble_hex_digits: usize = 8;
const k_c6_ble_text_max: usize = 32;
const k_ra8_ble_addr_bytes: usize = 6;

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}

pub export fn c6_ble_puts(text: ?[*:0]const u8) callconv(.c) void {
    const t = text orelse return;
    var len: usize = 0;
    while (len < k_c6_ble_str_max and t[len] != 0) : (len += 1) {}
    _ = ra8_board_uart_console_write(t, len);
}

pub export fn c6_ble_put_u32(value: u32) callconv(.c) void {
    var digits: [k_c6_ble_dec_digits]u8 = @splat(0);
    var count: usize = 0;
    var rest = value;
    while (true) {
        digits[count] = '0' + @as(u8, @intCast(rest % 10));
        rest /= 10;
        count += 1;
        if (rest == 0 or count >= k_c6_ble_dec_digits) break;
    }
    var out: [k_c6_ble_dec_digits]u8 = @splat(0);
    for (0..count) |i| {
        out[i] = digits[count - 1 - i];
    }
    _ = ra8_board_uart_console_write(&out, count);
}

pub export fn c6_ble_put_hex(value: u32, digits: u8) callconv(.c) void {
    if (digits == 0 or digits > k_c6_ble_hex_digits) return;
    var out: [k_c6_ble_hex_digits]u8 = @splat(0);
    for (0..digits) |i| {
        const shift: u5 = @intCast((digits - 1 - i) * 4);
        const nibble: u8 = @intCast((value >> shift) & 0x0F);
        out[i] = if (nibble < 10) '0' + nibble else 'a' + (nibble - 10);
    }
    _ = ra8_board_uart_console_write(&out, digits);
}

pub export fn c6_ble_put_text(text: ?[*]const u8, len: usize) callconv(.c) void {
    const t = text orelse return;
    if (len == 0) return;
    var out: [k_c6_ble_text_max]u8 = @splat(0);
    const capped = @min(len, k_c6_ble_text_max);
    for (0..capped) |i| {
        const ch = t[i];
        out[i] = if (ch >= 0x20 and ch <= 0x7E) ch else '.';
    }
    _ = ra8_board_uart_console_write(&out, capped);
}

pub export fn c6_ble_put_bd_addr(bd_addr: ?[*]const u8) callconv(.c) void {
    const addr = bd_addr orelse return;
    for (0..k_ra8_ble_addr_bytes) |i| {
        if (i != 0) c6_ble_puts(":");
        c6_ble_put_hex(addr[k_ra8_ble_addr_bytes - 1 - i], 2);
    }
}

pub export fn c6_ble_print_banner(cpuclk_hz: u32, pclka_hz: u32) callconv(.c) void {
    c6_ble_puts("c6_ble: EK-RA8D2 <-> ESP32-C6 BLE HCI over fw_c6link\r\n");
    c6_ble_puts("c6_ble: cpuclk0_hz=");
    c6_ble_put_u32(cpuclk_hz);
    c6_ble_puts(" pclka_hz=");
    c6_ble_put_u32(pclka_hz);
    c6_ble_puts("\r\n");
    c6_ble_puts("c6_ble: spi sci=");
    c6_ble_put_u32(k_ra8_board_pmod1_sci_channel);
    c6_ble_puts(" sck_hz=");
    c6_ble_put_u32(k_c6_ble_sck_hz);
    c6_ble_puts(" format=esp-hosted-8B-header+H4-HCI\r\n");
}
