//! Interrupt-driven SCI8 UART echo for EK-RA8D2 (RXI / TXI / TEI).

const k_ra8_ok: u32 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_clock_uart_console: u8 = 3;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_psel_sci_async: u8 = 4;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;

const k_uart_irq_baud: u32 = 115200;
const k_uart_irq_loop_ms: u32 = 100;
const k_uart_irq_sci_chan: u8 = 8;
const k_uart_irq_isr_prio: u8 = 4;
const k_uart_irq_event_rxi: u16 = 0x122;
const k_uart_irq_event_txi: u16 = 0x123;
const k_uart_irq_event_tei: u16 = 0x124;
const k_uart_irq_pin_txd: u16 = 3330;
const k_uart_irq_pin_rxd: u16 = 3331;
const k_uart_irq_banner = "uart_irq_echo ready\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const ClockMod = extern struct {
    kind: u8 = 0,
    index: u8 = 0,
};
const SciCfg = extern struct {
    baud: u32 = 0,
    data_bits: u8 = 0,
    parity: u8 = 0,
    stop_bits: u8 = 0,
    pclk_hz: u32 = 0,
};

const IsrHandler = ?*const fn (?*anyopaque) callconv(.c) void;
const SciRxFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
extern fn ra8_board_clock() ?*const anyopaque;
inline fn fw_clock_rate_for(clk: ?*const anyopaque, mod: ClockMod, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn fw_clock_rate_for(clk: ?*const anyopaque, mod: ClockMod, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_clock_rate_for(clk, mod, out_hz));
}
inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) u32 {
    const Abi = struct {
        extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_pfs_route_peripheral(pin, psel, owner));
}
inline fn ra8_sci_init(channel: u8, cfg: *const SciCfg) u32 {
    const Abi = struct {
        extern fn ra8_sci_init(channel: u8, cfg: *const SciCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_init(channel, cfg));
}
inline fn ra8_sci_write_polling(channel: u8, data: [*]const u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_sci_write_polling(channel: u8, data: [*]const u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_write_polling(channel, data, len));
}
inline fn ra8_sci_attach_rx_handler(channel: u8, f: SciRxFn, ctx: ?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_sci_attach_rx_handler(channel: u8, f: SciRxFn, ctx: ?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_attach_rx_handler(channel, f, ctx));
}
inline fn ra8_sci_write(channel: u8, data: [*]const u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_sci_write(channel: u8, data: [*]const u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_write(channel, data, len));
}
inline fn ra8_sci_read(channel: u8, buf: [*]u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_sci_read(channel: u8, buf: [*]u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_read(channel, buf, len));
}
extern fn ra8_sci_dispatch_txi(channel: u8) callconv(.c) void;
extern fn ra8_sci_dispatch_rxi(channel: u8) callconv(.c) void;
extern fn ra8_sci_dispatch_eri(channel: u8) callconv(.c) void;
extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
inline fn ra8_isr_init() u32 {
    const Abi = struct {
        extern fn ra8_isr_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_isr_init());
}
inline fn ra8_isr_register(event: u16, handler: IsrHandler, ctx: ?*anyopaque, prio: u8, out_slot: ?*u16) u32 {
    const Abi = struct {
        extern fn ra8_isr_register(event: u16, handler: IsrHandler, ctx: ?*anyopaque, prio: u8, out_slot: ?*u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_isr_register(event, handler, ctx, prio, out_slot));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_uart_irq_echoes: u32 = 0;
var s_uart_irq_rx_byte: u8 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn rxiIsr(_: ?*anyopaque) callconv(.c) void {
    ra8_sci_dispatch_rxi(k_uart_irq_sci_chan);
}

fn txiIsr(_: ?*anyopaque) callconv(.c) void {
    ra8_sci_dispatch_txi(k_uart_irq_sci_chan);
}

fn teiIsr(_: ?*anyopaque) callconv(.c) void {
    ra8_sci_dispatch_eri(k_uart_irq_sci_chan);
}

fn rxCb(_: ?*anyopaque, byte: u8) callconv(.c) void {
    const p: *volatile u32 = &g_uart_irq_echoes;
    p.* += 1;
    _ = ra8_board_led_toggle(k_ra8_board_led1);
    s_uart_irq_rx_byte = byte;
    _ = ra8_sci_write(k_uart_irq_sci_chan, (&s_uart_irq_rx_byte)[0..1], 1);
    _ = ra8_sci_read(k_uart_irq_sci_chan, (&s_uart_irq_rx_byte)[0..1], 1);
}

pub fn main() void {
    const bcfg: BringupCfg = .{};
    var bout: BringupOut = .{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    var pclka_hz: u32 = 0;
    const clk_sci: ClockMod = .{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_console,
    };
    if (fw_clock_rate_for(ra8_board_clock(), clk_sci, &pclka_hz) != k_ra8_ok) panicHalt();
    if (ra8_pfs_route_peripheral(k_uart_irq_pin_txd, k_ra8_psel_sci_async, "uart_irq.txd8") != k_ra8_ok) panicHalt();
    if (ra8_pfs_route_peripheral(k_uart_irq_pin_rxd, k_ra8_psel_sci_async, "uart_irq.rxd8") != k_ra8_ok) panicHalt();

    const sci_cfg: SciCfg = .{
        .baud = k_uart_irq_baud,
        .data_bits = k_ra8_sci_data_8,
        .parity = k_ra8_sci_parity_none,
        .stop_bits = k_ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (ra8_sci_init(k_uart_irq_sci_chan, &sci_cfg) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_isr_init() != k_ra8_ok) panicHalt();
    if (ra8_isr_register(k_uart_irq_event_rxi, rxiIsr, null, k_uart_irq_isr_prio, null) != k_ra8_ok) panicHalt();
    if (ra8_isr_register(k_uart_irq_event_txi, txiIsr, null, k_uart_irq_isr_prio, null) != k_ra8_ok) panicHalt();
    if (ra8_isr_register(k_uart_irq_event_tei, teiIsr, null, k_uart_irq_isr_prio, null) != k_ra8_ok) panicHalt();

    _ = ra8_sci_write_polling(k_uart_irq_sci_chan, k_uart_irq_banner.ptr, k_uart_irq_banner.len);
    if (ra8_sci_attach_rx_handler(k_uart_irq_sci_chan, rxCb, null) != k_ra8_ok) panicHalt();
    if (ra8_sci_read(k_uart_irq_sci_chan, (&s_uart_irq_rx_byte)[0..1], 1) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    while (true) {
        ra8_delay_ms(k_uart_irq_loop_ms);
    }
}
