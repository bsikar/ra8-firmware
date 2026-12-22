//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded, thread-safe UART console formatters for c6_ble_nimble.

const TxMutex = extern struct {
    words: [13]u32 = @splat(0),
};

const k_c6_ble_nimble_str_max: usize = 256;
const k_c6_ble_nimble_dec_digits: usize = 10;
const k_c6_ble_nimble_hex_digits: usize = 8;
const k_ra8_ble_addr_bytes: usize = 6;

const TX_SUCCESS: u32 = 0;
const TX_INHERIT: u32 = 1;
const TX_WAIT_FOREVER: u32 = 0xFFFFFFFF;

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn _tx_thread_identify() callconv(.c) ?*anyopaque;
extern fn _txe_mutex_create(mutex_ptr: *TxMutex, name_ptr: [*:0]u8, inherit: u32, size: u32) callconv(.c) u32;
extern fn _txe_mutex_get(mutex_ptr: *TxMutex, wait_option: u32) callconv(.c) u32;
extern fn _txe_mutex_put(mutex_ptr: *TxMutex) callconv(.c) u32;

var s_console_mtx = TxMutex{};
var s_console_mtx_ready: u8 = 0;

pub export fn c6_ble_nimble_console_lock_init() callconv(.c) void {
    var mtx_name = "c6_con".*;
    if (s_console_mtx_ready == 0) {
        if (_txe_mutex_create(&s_console_mtx, &mtx_name, TX_INHERIT, @sizeOf(TxMutex)) == TX_SUCCESS) {
            s_console_mtx_ready = 1;
        }
    }
}

pub export fn c6_ble_nimble_console_lock() callconv(.c) void {
    if (s_console_mtx_ready != 0 and _tx_thread_identify() != null) {
        _ = _txe_mutex_get(&s_console_mtx, TX_WAIT_FOREVER);
    }
}

pub export fn c6_ble_nimble_console_unlock() callconv(.c) void {
    if (s_console_mtx_ready != 0 and _tx_thread_identify() != null) {
        _ = _txe_mutex_put(&s_console_mtx);
    }
}

pub export fn c6_ble_nimble_puts(text: ?[*:0]const u8) callconv(.c) void {
    const t = text orelse return;
    var len: usize = 0;
    while (len < k_c6_ble_nimble_str_max and t[len] != 0) : (len += 1) {}
    _ = ra8_board_uart_console_write(t, len);
}

pub export fn c6_ble_nimble_put_u32(value: u32) callconv(.c) void {
    var digits: [k_c6_ble_nimble_dec_digits]u8 = @splat(0);
    var count: usize = 0;
    var rest = value;
    while (true) {
        digits[count] = '0' + @as(u8, @intCast(rest % 10));
        rest /= 10;
        count += 1;
        if (rest == 0 or count >= k_c6_ble_nimble_dec_digits) break;
    }
    var out: [k_c6_ble_nimble_dec_digits]u8 = @splat(0);
    for (0..count) |i| {
        out[i] = digits[count - 1 - i];
    }
    _ = ra8_board_uart_console_write(&out, count);
}

pub export fn c6_ble_nimble_put_i32(value: i32) callconv(.c) void {
    if (value < 0) {
        c6_ble_nimble_puts("-");
        const mag: u32 = @intCast(-@as(i64, value));
        c6_ble_nimble_put_u32(mag);
        return;
    }
    c6_ble_nimble_put_u32(@intCast(value));
}

pub export fn c6_ble_nimble_put_hex(value: u32, digits: u8) callconv(.c) void {
    if (digits == 0 or digits > k_c6_ble_nimble_hex_digits) return;
    var out: [k_c6_ble_nimble_hex_digits]u8 = @splat(0);
    for (0..digits) |i| {
        const shift: u5 = @intCast((digits - 1 - i) * 4);
        const nibble: u8 = @intCast((value >> shift) & 0x0F);
        out[i] = if (nibble < 10) '0' + nibble else 'a' + (nibble - 10);
    }
    _ = ra8_board_uart_console_write(&out, digits);
}

pub export fn c6_ble_nimble_put_bd_addr_le(bd_addr: ?[*]const u8) callconv(.c) void {
    const addr = bd_addr orelse return;
    for (0..k_ra8_ble_addr_bytes) |i| {
        if (i != 0) c6_ble_nimble_puts(":");
        c6_ble_nimble_put_hex(addr[k_ra8_ble_addr_bytes - 1 - i], 2);
    }
}

pub export fn c6_ble_nimble_print_banner(cpuclk_hz: u32, pclka_hz: u32) callconv(.c) void {
    c6_ble_nimble_puts("\\r\\n============================================================\\r\\n");
    c6_ble_nimble_puts("c6_ble_nimble: NimBLE 1.10.0 over C6 SPI HCI (ble_hci_c6link)\\r\\n");
    c6_ble_nimble_puts("c6_ble_nimble: CPUCLK=");
    c6_ble_nimble_put_u32(cpuclk_hz);
    c6_ble_nimble_puts(" Hz PCLKA=");
    c6_ble_nimble_put_u32(pclka_hz);
    c6_ble_nimble_puts(" Hz\\r\\n");
    c6_ble_nimble_puts("============================================================\\r\\n");
}
