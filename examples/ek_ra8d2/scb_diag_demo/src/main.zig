//! SCB diagnostic register probe + heartbeat demo.

const board = @import("ra8_board");
const arch = @import("fw_arch_armv8m");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const baud: u32 = 115200;
const period_ms: u32 = 1000;
const hex_digits: u32 = 8;
const ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_bringup_led1: u32 = 1;

const Ra8Err = u16;
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8ScbFaultStatus = extern struct { cfsr: u32 = 0, hfsr: u32 = 0, dfsr: u32 = 0, mmfar: u32 = 0, bfar: u32 = 0, afsr: u32 = 0, sfsr: u32 = 0, sfar: u32 = 0 };

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) Ra8Err {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_board_led_toggle = board.leds.toggle;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;
const ra8_scb_trace_enable = arch.scb.traceEnable;
const ra8_scb_trace_enabled = arch.scb.traceEnabled;
const ra8_scb_get_vtor = arch.scb.getVtor;
fn ra8_scb_read_fault_status(out: *Ra8ScbFaultStatus) i32 {
    return arch.scb.readFaultStatusCode(@ptrCast(out));
}

fn writeStr(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn writeHex32(val: u32) void {
    const hex = "0123456789ABCDEF";
    var buf: [2 + hex_digits]u8 = undefined;
    buf[0] = '0';
    buf[1] = 'x';
    var i: u32 = 0;
    while (i < hex_digits) : (i += 1) {
        const shift: u5 = @intCast((hex_digits - 1 - i) * 4);
        buf[2 + i] = hex[(val >> shift) & 0xF];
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
    var fs = Ra8ScbFaultStatus{};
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
    return err == ok and fs.cfsr == 0 and fs.hfsr == 0;
}

pub fn main() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = baud, .leds_mask = ra8_board_bringup_led1 };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != ok) while (true) asm volatile ("wfi");
    ra8_isr_globals_enable();
    while (true) {
        writeStr(if (probeAndReport()) "scb: probe PASS\r\n" else "scb: probe FAIL\r\n");
        if (ra8_board_led_toggle(ra8_board_led1) != ok) break;
        ra8_delay_ms(period_ms);
    }
    while (true) asm volatile ("wfi");
}
