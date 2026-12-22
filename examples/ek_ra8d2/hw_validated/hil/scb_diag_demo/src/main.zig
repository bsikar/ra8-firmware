//! SCB diagnostic register probe + heartbeat demo.

const k_baud: u32 = 115200;
const k_period_ms: u32 = 1000;
const k_hex_digits: u32 = 8;
const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;

const ra8_err_t = u16;
const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_scb_fault_status_t = extern struct { cfsr: u32 = 0, hfsr: u32 = 0, dfsr: u32 = 0, mmfar: u32 = 0, bfar: u32 = 0, afsr: u32 = 0, sfsr: u32 = 0, sfar: u32 = 0 };

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_scb_trace_enable() callconv(.c) void;
extern fn ra8_scb_trace_enabled() callconv(.c) bool;
extern fn ra8_scb_get_vtor() callconv(.c) usize;
extern fn ra8_scb_read_fault_status(out: *ra8_scb_fault_status_t) callconv(.c) ra8_err_t;

fn writeStr(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn writeHex32(val: u32) void {
    const k_hex = "0123456789ABCDEF";
    var buf: [2 + k_hex_digits]u8 = undefined;
    buf[0] = '0';
    buf[1] = 'x';
    var i: u32 = 0;
    while (i < k_hex_digits) : (i += 1) {
        const shift: u5 = @intCast((k_hex_digits - 1 - i) * 4);
        buf[2 + i] = k_hex[(val >> shift) & 0xF];
    }
    writeStr(&buf);
}

fn probeAndReport() bool {
    ra8_scb_trace_enable();
    writeStr("scb: vtor=");
    writeHex32(@intCast(ra8_scb_get_vtor()));
    writeStr("\r\n");
    writeStr("scb: trace=");
    writeHex32(if (ra8_scb_trace_enabled()) 1 else 0);
    writeStr("\r\n");
    var fs = ra8_scb_fault_status_t{};
    const err = ra8_scb_read_fault_status(&fs);
    writeStr("scb: cfsr=");
    writeHex32(fs.cfsr);
    writeStr(" hfsr=");
    writeHex32(fs.hfsr);
    writeStr("\r\n");
    writeStr("scb: dfsr=");
    writeHex32(fs.dfsr);
    writeStr(" afsr=");
    writeHex32(fs.afsr);
    writeStr("\r\n");
    writeStr("scb: mmfar=");
    writeHex32(fs.mmfar);
    writeStr(" bfar=");
    writeHex32(fs.bfar);
    writeStr("\r\n");
    writeStr("scb: sfsr=");
    writeHex32(fs.sfsr);
    writeStr(" sfar=");
    writeHex32(fs.sfar);
    writeStr("\r\n");
    return err == k_ra8_ok and fs.cfsr == 0 and fs.hfsr == 0;
}

pub fn main() void {
    const cfg = ra8_board_bringup_cfg_t{ .console_baud = k_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) while (true) asm volatile ("wfi");
    ra8_isr_globals_enable();
    while (true) {
        writeStr(if (probeAndReport()) "scb: probe PASS\r\n" else "scb: probe FAIL\r\n");
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_period_ms);
    }
    while (true) asm volatile ("wfi");
}
