//! IIC_B (I3C block in I2C-compat mode) facade controller + peripheral demo.

const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_err_nack: u16 = 1031;

const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;

const k_ra8_i3c_mode_i2c: u8 = 1;
const k_ra8_i3c_peripheral_status_rx_full: u8 = 2;
const k_ra8_i3c_peripheral_status_tx_empty: u8 = 4;

const k_iic_baud: u32 = 115200;
const k_iic_bus_hz: u32 = 100000;
const k_iic_period_ms: u32 = 1000;
const k_iic_channel: u8 = 0;
const k_iic_ctrl_addr_7b: u8 = 0x5D;
const k_iic_periph_addr_7b: u8 = 0x42;
const k_iic_prod_ptr_hi: u8 = 0x81;
const k_iic_prod_ptr_lo: u8 = 0x40;
const k_iic_ptr_len: usize = 2;
const k_iic_prod_len: usize = 4;
const k_iic_periph_rounds: u32 = 4;
const k_iic_periph_poll_max: u32 = 4000;
const k_iic_nib_shift: u3 = 4;
const k_iic_nib_mask: u8 = 0x0F;
const k_iic_dec_ten: u32 = 10;
const k_iic_dec_digits: usize = 5;

const CtrlResult = enum(u8) { ok = 0, nak = 1, idle = 2 };
const SvcResult = enum(u8) { none = 0, rx = 1, tx = 2 };

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const I2cBus = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const I3cCfg = extern struct { mode: u8 = 0, bus_hz: u32 = 0, pclka_hz: u32 = 0 };
const I3cPeripheralCfg = extern struct { peripheral_addr_7b: u8 = 0, general_call: u8 = 0 };

comptime {
    if (@sizeOf(I2cBus) != 8) @compileError("I2cBus size mismatch");
    if (@sizeOf(I3cCfg) != 12) @compileError("I3cCfg size mismatch");
    if (@sizeOf(I3cPeripheralCfg) != 2) @compileError("I3cPeripheralCfg size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_i3c_init(channel: u8, cfg: *const I3cCfg) callconv(.c) u16;
extern fn ra8_i3c_peripheral_open(channel: u8, cfg: *const I3cPeripheralCfg) callconv(.c) u16;
extern fn ra8_i3c_peripheral_status(channel: u8, out_mask: *u8) callconv(.c) u16;
extern fn ra8_i3c_peripheral_receive(channel: u8, buf: [*]u8, len: u32) callconv(.c) u16;
extern fn ra8_i3c_peripheral_send(channel: u8, data: [*]const u8, len: u32) callconv(.c) u16;
extern fn ra8_io_i2c_bus_bind_i3c(bus: *I2cBus, channel: u8) callconv(.c) u16;
extern fn ra8_io_i2c_bus_transfer(bus: *const I2cBus, addr: u8, wr: [*]const u8, wr_len: u32, rd: [*]u8, rd_len: u32) callconv(.c) u16;

var s_iic_bus: I2cBus = .{};

const k_msg_boot = "iic_b facade: boot\r\n";
const k_msg_fail = "iic_b facade: FAIL init\r\n";
const k_msg_open = "iic_b facade: FAIL open\r\n";
const k_msg_up = "iic_b facade: up ctrl=";
const k_msg_id0 = " id0=0x";
const k_msg_peri = " periph=";
const k_msg_eol = "\r\n";
const k_tok_ok = "OK";
const k_tok_nak = "NAK";
const k_tok_idle = "IDLE";

fn iicPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn iicPanicHalt(msg: []const u8) noreturn {
    iicPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn iicPrintHexByte(value: u8) void {
    const k_hex = "0123456789ABCDEF";
    const pair = [2]u8{ k_hex[(value >> k_iic_nib_shift) & k_iic_nib_mask], k_hex[value & k_iic_nib_mask] };
    iicPrint(&pair);
}

fn iicPrintDec(value_in: u32) void {
    var value = value_in;
    var buf: [k_iic_dec_digits]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < k_iic_dec_digits) {
        buf[n] = @as(u8, @intCast('0' + (value % k_iic_dec_ten)));
        n += 1;
        value /= k_iic_dec_ten;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) iicPrint(buf[n - 1 - i .. n - i]);
}

fn classifyCtrl(err: u16) CtrlResult {
    if (err == k_ra8_ok) return .ok;
    if (err == k_ra8_err_nack) return .nak;
    return .idle;
}

fn periphActed(mask: u8) bool {
    return ((mask & k_ra8_i3c_peripheral_status_rx_full) != 0) or ((mask & k_ra8_i3c_peripheral_status_tx_empty) != 0);
}

fn servicePeriph(last_byte: *u8, out_svc: *SvcResult) u16 {
    var mask: u8 = 0;
    if (ra8_i3c_peripheral_status(k_iic_channel, &mask) != k_ra8_ok) return k_ra8_err_hw_error;
    out_svc.* = .none;
    if (!periphActed(mask)) return k_ra8_ok;
    if ((mask & k_ra8_i3c_peripheral_status_rx_full) != 0) {
        var b: u8 = 0;
        if (ra8_i3c_peripheral_receive(k_iic_channel, @ptrCast(&b), 1) != k_ra8_ok) return k_ra8_err_hw_error;
        last_byte.* = b;
        out_svc.* = .rx;
    }
    if ((mask & k_ra8_i3c_peripheral_status_tx_empty) != 0) {
        if (ra8_i3c_peripheral_send(k_iic_channel, @ptrCast(last_byte), 1) != k_ra8_ok) return k_ra8_err_hw_error;
        out_svc.* = .tx;
    }
    return k_ra8_ok;
}

fn controllerPhase(out_id0: *u8) CtrlResult {
    const ptr = [k_iic_ptr_len]u8{ k_iic_prod_ptr_hi, k_iic_prod_ptr_lo };
    var id: [k_iic_prod_len]u8 = @splat(0);
    const err = ra8_io_i2c_bus_transfer(&s_iic_bus, k_iic_ctrl_addr_7b, &ptr, k_iic_ptr_len, &id, k_iic_prod_len);
    const result = classifyCtrl(err);
    out_id0.* = if (result == .ok) id[0] else 0;
    return result;
}

fn peripheralPhase() u32 {
    const cfg = I3cPeripheralCfg{ .peripheral_addr_7b = k_iic_periph_addr_7b, .general_call = 0 };
    if (ra8_i3c_peripheral_open(k_iic_channel, &cfg) != k_ra8_ok) return 0;
    var last: u8 = 0;
    var have_rx = false;
    var rounds: u32 = 0;
    var i: u32 = 0;
    while (i < k_iic_periph_poll_max and rounds < k_iic_periph_rounds) : (i += 1) {
        var svc: SvcResult = .none;
        if (servicePeriph(&last, &svc) != k_ra8_ok) break;
        if (svc == .rx) {
            have_rx = true;
        } else if (svc == .tx and have_rx) {
            rounds += 1;
            have_rx = false;
        }
    }
    return rounds;
}

fn printBanner(result: CtrlResult, id0: u8, rounds: u32) void {
    iicPrint(k_msg_up);
    switch (result) {
        .ok => iicPrint(k_tok_ok),
        .nak => iicPrint(k_tok_nak),
        .idle => iicPrint(k_tok_idle),
    }
    iicPrint(k_msg_id0);
    iicPrintHexByte(id0);
    iicPrint(k_msg_peri);
    iicPrintDec(rounds);
    iicPrint(k_msg_eol);
}

fn setupOrHalt() u32 {
    const cfg = BringupCfg{ .console_baud = k_iic_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) iicPanicHalt(k_msg_fail);
    return out.pclka_hz;
}

pub fn main() void {
    const pclka_hz = setupOrHalt();
    ra8_isr_globals_enable();
    iicPrint(k_msg_boot);
    const iic_cfg = I3cCfg{ .mode = k_ra8_i3c_mode_i2c, .bus_hz = k_iic_bus_hz, .pclka_hz = pclka_hz };
    if (ra8_i3c_init(k_iic_channel, &iic_cfg) != k_ra8_ok) iicPanicHalt(k_msg_open);
    if (ra8_io_i2c_bus_bind_i3c(&s_iic_bus, k_iic_channel) != k_ra8_ok) iicPanicHalt(k_msg_open);
    var id0: u8 = 0;
    const ctrl = controllerPhase(&id0);
    const periph = peripheralPhase();
    while (true) {
        printBanner(ctrl, id0, periph);
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_iic_period_ms);
    }
}
