//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded console formatters for the fw_c6link bring-up application.

pub const Ra8C6linkMac = extern struct {
    octet: [6]u8 = @splat(0),
};

pub const Ra8C6linkStats = extern struct {
    transfers: u16 = 0,
    data: u16 = 0,
    idle: u16 = 0,
    bad_checksum: u16 = 0,
    malformed: u16 = 0,
    rpc_in: u16 = 0,
    events: u16 = 0,
    eth_in: u16 = 0,
    undecodable: u16 = 0,
    unrouted: u16 = 0,
    hs_timeouts: u16 = 0,
};

pub const k_c6_wifi_sck_hz: u32 = 5_000_000;
const k_ra8_board_pmod1_sci_channel: u32 = 2;
const k_ra8_c6link_frame_bytes: u32 = 1600;
const k_ra8_c6link_max_payload: u32 = 1588;
const k_ra8_c6link_mac_bytes: usize = 6;
const k_c6_wifi_str_max: usize = 256;
const k_c6_wifi_dec_radix: u32 = 10;
const k_c6_wifi_dec_digits: usize = 10;
const k_c6_wifi_hex_digits: u8 = 8;
const k_c6_wifi_hex_bits: u3 = 4;
const k_c6_wifi_hex_mask: u32 = 0x0F;
const k_c6_wifi_hex_alpha: u8 = 10;
pub const k_c6_wifi_hex_byte: u8 = 2;
const k_c6_wifi_text_max: usize = 32;
const k_c6_wifi_ascii_low: u8 = 0x20;
const k_c6_wifi_ascii_high: u8 = 0x7E;
const k_c6_wifi_ascii_sub: u8 = '.';

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}

pub export fn c6_wifi_puts(text: ?[*:0]const u8) callconv(.c) void {
    const ptr = text orelse return;
    var len: usize = 0;
    while (len < k_c6_wifi_str_max and ptr[len] != 0) : (len += 1) {}
    _ = ra8_board_uart_console_write(ptr, len);
}

pub export fn c6_wifi_put_u32(value: u32) callconv(.c) void {
    var digits: [k_c6_wifi_dec_digits]u8 = @splat(0);
    var count: usize = 0;
    var rest = value;
    while (true) {
        digits[count] = '0' + @as(u8, @intCast(rest % k_c6_wifi_dec_radix));
        rest /= k_c6_wifi_dec_radix;
        count += 1;
        if (rest == 0 or count >= k_c6_wifi_dec_digits) break;
    }
    var out: [k_c6_wifi_dec_digits]u8 = @splat(0);
    for (0..count) |i| out[i] = digits[count - 1 - i];
    _ = ra8_board_uart_console_write(&out, count);
}

pub export fn c6_wifi_put_i32(value: i32) callconv(.c) void {
    var mag: u32 = @bitCast(value);
    if (value < 0) {
        c6_wifi_puts("-");
        mag = (~mag) +% 1;
    }
    c6_wifi_put_u32(mag);
}

pub export fn c6_wifi_put_hex(value: u32, digits: u8) callconv(.c) void {
    if (digits == 0 or digits > k_c6_wifi_hex_digits) return;
    var out: [k_c6_wifi_hex_digits]u8 = @splat(0);
    var i: u8 = 0;
    while (i < digits) : (i += 1) {
        const shift: u5 = @as(u5, @intCast(digits - 1 - i)) * k_c6_wifi_hex_bits;
        const nib: u8 = @intCast((value >> shift) & k_c6_wifi_hex_mask);
        out[i] = if (nib < k_c6_wifi_hex_alpha) '0' + nib else 'a' + (nib - k_c6_wifi_hex_alpha);
    }
    _ = ra8_board_uart_console_write(&out, digits);
}

pub export fn c6_wifi_put_text(text: ?[*]const u8, len: usize) callconv(.c) void {
    const ptr = text orelse return;
    if (len == 0) return;
    const take = @min(len, k_c6_wifi_text_max);
    var out: [k_c6_wifi_text_max]u8 = @splat(0);
    for (0..take) |i| {
        const b = ptr[i];
        out[i] = if (b >= k_c6_wifi_ascii_low and b <= k_c6_wifi_ascii_high) b else k_c6_wifi_ascii_sub;
    }
    _ = ra8_board_uart_console_write(&out, take);
}

pub export fn c6_wifi_put_mac(mac: ?*const Ra8C6linkMac) callconv(.c) void {
    const m = mac orelse return;
    for (0..k_ra8_c6link_mac_bytes) |i| {
        if (i != 0) c6_wifi_puts(":");
        c6_wifi_put_hex(m.octet[i], k_c6_wifi_hex_byte);
    }
}

pub export fn c6_wifi_print_banner(cpuclk_hz: u32, pclka_hz: u32) callconv(.c) void {
    c6_wifi_puts("c6_wifi: EK-RA8D2 <-> ESP32-C6 station bring-up through fw_c6link\r\n");
    c6_wifi_puts("c6_wifi: cpuclk0_hz=");
    c6_wifi_put_u32(cpuclk_hz);
    c6_wifi_puts(" pclka_hz=");
    c6_wifi_put_u32(pclka_hz);
    c6_wifi_puts("\r\n");
    c6_wifi_puts("c6_wifi: spi sci=");
    c6_wifi_put_u32(k_ra8_board_pmod1_sci_channel);
    c6_wifi_puts(" sck_hz=");
    c6_wifi_put_u32(k_c6_wifi_sck_hz);
    c6_wifi_puts(" frame_bytes=");
    c6_wifi_put_u32(k_ra8_c6link_frame_bytes);
    c6_wifi_puts(" max_payload=");
    c6_wifi_put_u32(k_ra8_c6link_max_payload);
    c6_wifi_puts("\r\n");
}

pub export fn c6_wifi_print_stats(label: ?[*:0]const u8, stats: ?*const Ra8C6linkStats) callconv(.c) void {
    const lbl = label orelse return;
    const st = stats orelse return;
    c6_wifi_puts("c6_wifi: poll ");
    c6_wifi_puts(lbl);
    c6_wifi_puts(" xfers=");
    c6_wifi_put_u32(st.transfers);
    c6_wifi_puts(" data=");
    c6_wifi_put_u32(st.data);
    c6_wifi_puts(" idle=");
    c6_wifi_put_u32(st.idle);
    c6_wifi_puts(" badcsum=");
    c6_wifi_put_u32(st.bad_checksum);
    c6_wifi_puts(" malformed=");
    c6_wifi_put_u32(st.malformed);
    c6_wifi_puts(" rpc_in=");
    c6_wifi_put_u32(st.rpc_in);
    c6_wifi_puts(" events=");
    c6_wifi_put_u32(st.events);
    c6_wifi_puts(" eth_in=");
    c6_wifi_put_u32(st.eth_in);
    c6_wifi_puts(" undecodable=");
    c6_wifi_put_u32(st.undecodable);
    c6_wifi_puts(" unrouted=");
    c6_wifi_put_u32(st.unrouted);
    c6_wifi_puts(" hs_timeouts=");
    c6_wifi_put_u32(st.hs_timeouts);
    c6_wifi_puts("\r\n");
}
