//! SCI8 console formatters for usb_host_keyboard.

const abi = @import("example_helpers").usb_api;

pub fn print(msg: []const u8) u32 {
    return abi.ra8_board_uart_console_write(msg.ptr, msg.len);
}

pub fn printCstr(text: [*:0]const u8) u32 {
    var len: usize = 0;
    while (len < 160 and text[len] != 0) : (len += 1) {}
    return abi.ra8_board_uart_console_write(text, len);
}

pub fn printDec(value: u32) u32 {
    var scratch: [10]u8 = undefined;
    var out: [10]u8 = undefined;
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return print(out[0..1]);
    }
    var count: usize = 0;
    while (v != 0 and count < 10) : (count += 1) {
        scratch[count] = @intCast('0' + (v % 10));
        v /= 10;
    }
    for (0..count) |i| out[i] = scratch[count - 1 - i];
    return print(out[0..count]);
}

pub fn printHex(value: u32, digits: u8) u32 {
    var out: [8]u8 = undefined;
    const width: usize = @min(digits, 8);
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        out[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    return print(out[0..width]);
}

pub fn printFail(what: []const u8, err: u32) u32 {
    var e = print("ra8d2 hid: FAIL ");
    if (e != abi.k_ra8_ok) return e;
    e = print(what);
    if (e != abi.k_ra8_ok) return e;
    e = print(" err=0x");
    if (e != abi.k_ra8_ok) return e;
    e = printHex(err, 8);
    if (e != abi.k_ra8_ok) return e;
    return print("\r\n");
}
