//! C ABI membrane for `fw_if_uart.h`: delegates to `fw_if_api.uart`.

const api = @import("fw_if_api");
const impl = api.uart;
const Err = api.err.Err;

pub const DataBits = impl.DataBits;
pub const Parity = impl.Parity;
pub const StopBits = impl.StopBits;
pub const Config = impl.Config;
pub const Iface = impl.Iface;
pub const Uart = impl.Uart;

pub export fn fw_uart_bind(uart: ?*Uart, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(uart, iface, ctx);
}

pub export fn fw_uart_configure(uart: ?*const Uart, uart_index: u8, cfg: Config) callconv(.c) Err {
    return impl.configure(uart, uart_index, cfg);
}

pub export fn fw_uart_write(uart: ?*const Uart, uart_index: u8, bytes: ?[*]const u8, len: usize) callconv(.c) Err {
    return impl.write(uart, uart_index, bytes, len);
}

pub export fn fw_uart_read(uart: ?*const Uart, uart_index: u8, out: ?[*]u8, len: usize, out_count: ?*usize) callconv(.c) Err {
    return impl.read(uart, uart_index, out, len, out_count);
}
