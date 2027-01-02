//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded, thread-safe UART console formatters for c6_ble_host.

const fw_rtos = @import("fw_rtos");
const rtos_rt = @import("rtos_runtime");
const board = @import("ra8_board");

const c6_ble_host_str_max: usize = 256;
const c6_ble_host_dec_digits: usize = 10;
const c6_ble_host_hex_digits: usize = 8;
const ra8_ble_addr_bytes: usize = 6;

var console_mtx: fw_rtos.fw_os_rtos.MutexStorage = .{};
var console_mtx_ready: bool = false;

pub fn consoleLockInit() void {
    if (!console_mtx_ready) {
        rtos_rt.ensureInit();
        if (rtos_rt.FwOs.mutexInit(&console_mtx, false) == fw_rtos.fw_os_rtos.Err.ok) {
            console_mtx_ready = true;
        }
    }
}

pub fn consoleLock() void {
    if (console_mtx_ready) {
        _ = rtos_rt.FwOs.mutexLock(&console_mtx, fw_rtos.fw_os_rtos.wait_forever);
    }
}

pub fn consoleUnlock() void {
    if (console_mtx_ready) {
        _ = rtos_rt.FwOs.mutexUnlock(&console_mtx);
    }
}

pub fn puts(text: []const u8) void {
    const len = @min(text.len, c6_ble_host_str_max);
    _ = board.console.write(text[0..len]);
}

pub fn putU32(value: u32) void {
    var digits: [c6_ble_host_dec_digits]u8 = @splat(0);
    var count: usize = 0;
    var rest = value;
    while (true) {
        digits[count] = '0' + @as(u8, @intCast(rest % 10));
        rest /= 10;
        count += 1;
        if (rest == 0 or count >= c6_ble_host_dec_digits) break;
    }
    var out: [c6_ble_host_dec_digits]u8 = @splat(0);
    for (0..count) |i| {
        out[i] = digits[count - 1 - i];
    }
    _ = board.console.write(out[0..count]);
}

pub fn putI32(value: i32) void {
    if (value < 0) {
        puts("-");
        const mag: u32 = @intCast(-@as(i64, value));
        putU32(mag);
        return;
    }
    putU32(@intCast(value));
}

fn putHex(value: u32, digits: u8) void {
    if (digits == 0 or digits > c6_ble_host_hex_digits) return;
    var out: [c6_ble_host_hex_digits]u8 = @splat(0);
    for (0..digits) |i| {
        const shift: u5 = @intCast((digits - 1 - i) * 4);
        const nibble: u8 = @intCast((value >> shift) & 0x0F);
        out[i] = if (nibble < 10) '0' + nibble else 'a' + (nibble - 10);
    }
    _ = board.console.write(out[0..digits]);
}

pub fn putBdAddrLe(bd_addr: ?[*]const u8) void {
    const addr = bd_addr orelse return;
    for (0..ra8_ble_addr_bytes) |i| {
        if (i != 0) puts(":");
        putHex(addr[ra8_ble_addr_bytes - 1 - i], 2);
    }
}

pub fn printBanner(cpuclk_hz: u32, pclka_hz: u32) void {
    puts("\r\n============================================================\r\n");
    puts("c6_ble_host: ra8_ble_host over C6 SPI HCI (ble_hci_c6link)\r\n");
    puts("c6_ble_host: CPUCLK=");
    putU32(cpuclk_hz);
    puts(" Hz PCLKA=");
    putU32(pclka_hz);
    puts(" Hz\r\n");
    puts("============================================================\r\n");
}
