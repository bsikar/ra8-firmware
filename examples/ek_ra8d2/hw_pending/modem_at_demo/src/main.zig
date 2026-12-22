// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Cellular AT-modem bring-up + query demo over the MikroBUS UART (SCI7).

const k_modem_baud: u32 = 115200;
const k_modem_console_baud: u32 = 115200;
const k_modem_heartbeat_ms: u32 = 500;
const k_modem_dec_base: u32 = 10;
const k_modem_uart_channel: u8 = 7;
const k_modem_cmd_timeout_ms: u16 = 2000;
const k_modem_dec_cap: usize = 10;
const k_modem_capture_cap: usize = 64;
const k_modem_scan_max: usize = 64;

const k_modem_csq_min_bars: u32 = 5;
const k_modem_csq_unknown: u32 = 99;
const k_modem_creg_home: u32 = 1;
const k_modem_creg_roaming: u32 = 5;
const k_modem_cgatt_detached: u32 = 0;
const k_modem_cgatt_attached: u32 = 1;

const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_mikrobus: u8 = 2;
const k_ra8_board_mikrobus_rx: u16 = 2056;
const k_ra8_board_mikrobus_tx: u16 = 2057;
const k_ra8_psel_sci_async: u8 = 4;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const FwClockModule = extern struct {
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

const ModemAtIo = extern struct {
    tx_byte: ?*const fn (?*anyopaque, u8) callconv(.c) u16 = null,
    rx_byte: ?*const fn (?*anyopaque, *u8) callconv(.c) u16 = null,
    now_ms: ?*const fn (?*anyopaque) callconv(.c) u32 = null,
    ctx: ?*anyopaque = null,
};

const ModemAtCfg = extern struct {
    io: ModemAtIo = .{},
    line_buf: ?[*]u8 = null,
    line_buf_len: u16 = 0,
    default_timeout_ms: u16 = 0,
};

const ModemAtUrcFn = ?*const fn (?[*:0]const u8, ?*anyopaque) callconv(.c) void;

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
extern fn fw_clock_rate_for(tree: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) callconv(.c) u16;
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
extern fn ra8_sci_init(channel: u8, cfg: *const SciCfg) callconv(.c) u16;
extern fn ra8_sci_putc_polling(channel: u8, byte: u8) callconv(.c) u16;
extern fn ra8_sci_getc_polling(channel: u8, out_byte: *u8) callconv(.c) u16;
extern fn fw_modem_at_init(cfg: *const ModemAtCfg) callconv(.c) u16;
extern fn fw_modem_at_send_cmd(cmd: [*:0]const u8, expected: ?[*:0]const u8, timeout_ms: u16) callconv(.c) u16;
extern fn fw_modem_at_send_cmd_capture(cmd: [*:0]const u8, out_buf: [*]u8, buf_len: usize, timeout_ms: u16) callconv(.c) u16;
extern fn fw_modem_at_register_unsolicited_handler(prefix: [*:0]const u8, cb: ModemAtUrcFn, ctx: ?*anyopaque) callconv(.c) u16;
extern fn fw_modem_at_poll() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_now_ms() callconv(.c) u32;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

var s_creg_stat: u8 = 0;
var s_creg_seen: bool = false;
var s_line: [k_modem_capture_cap * 2]u8 = @splat(0);

fn modemCregRegistered(stat: u32) bool {
    return (stat == k_modem_creg_home) or (stat == k_modem_creg_roaming);
}

fn modemSignalValid(rssi: u32) bool {
    return (rssi != k_modem_csq_unknown) and (rssi >= k_modem_csq_min_bars);
}

fn modemStepPassed(is_cme_probe: bool, err: u16) bool {
    return (is_cme_probe and (err == k_ra8_err_hw_error)) or ((!is_cme_probe) and (err == k_ra8_ok));
}

fn modemRunOk(sim_ready: bool, signal_ok: bool, registered: bool, attached: bool, cme_ok: bool) bool {
    return sim_ready and signal_ok and registered and attached and cme_ok;
}

fn modemParseFirstUint(line: [*]const u8, out: *u32) bool {
    var i: usize = 0;
    while (i < k_modem_scan_max and line[i] != 0 and line[i] != ':') : (i += 1) {}
    if (i >= k_modem_scan_max or line[i] != ':') return false;
    i += 1;
    while (i < k_modem_scan_max and line[i] == ' ') : (i += 1) {}
    if (i >= k_modem_scan_max or line[i] < '0' or line[i] > '9') return false;
    var v: u32 = 0;
    while (i < k_modem_scan_max and line[i] >= '0' and line[i] <= '9') : (i += 1) {
        v = (v *% k_modem_dec_base) +% (line[i] - '0');
    }
    out.* = v;
    return true;
}

fn modemParseLastUint(line: [*]const u8, out: *u32) bool {
    var found = false;
    var v: u32 = 0;
    var i: usize = 0;
    while (i < k_modem_scan_max and line[i] != 0) {
        if (line[i] >= '0' and line[i] <= '9') {
            v = 0;
            while (i < k_modem_scan_max and line[i] >= '0' and line[i] <= '9') : (i += 1) {
                v = (v *% k_modem_dec_base) +% (line[i] - '0');
            }
            found = true;
        } else {
            i += 1;
        }
    }
    if (found) out.* = v;
    return found;
}

fn modemLineContains(line: [*]const u8, needle: [*:0]const u8) bool {
    var i: usize = 0;
    while (i < k_modem_scan_max and line[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (j < k_modem_scan_max and needle[j] != 0 and line[i + j] == needle[j]) : (j += 1) {}
        if (needle[j] == 0) return true;
    }
    return false;
}

fn modemU32ToDec(value: u32, out: *[k_modem_dec_cap]u8) usize {
    var tmp: [k_modem_dec_cap]u8 = @splat(0);
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        tmp[n] = '0';
        n += 1;
    } else {
        while (v > 0 and n < k_modem_dec_cap) {
            tmp[n] = '0' + @as(u8, @intCast(v % k_modem_dec_base));
            n += 1;
            v /= k_modem_dec_base;
        }
    }
    for (0..n) |i| {
        out[i] = tmp[n - 1 - i];
    }
    return n;
}

fn modemTx(bytes: []const u8) void {
    if (bytes.len == 0) return;
    _ = ra8_board_uart_console_write(bytes.ptr, bytes.len);
}

fn modemEmitKv(label: []const u8, value: u32) void {
    var buf: [k_modem_dec_cap]u8 = @splat(0);
    modemTx(label);
    const n = modemU32ToDec(value, &buf);
    modemTx(buf[0..n]);
}

fn modemTxByte(_: ?*anyopaque, byte: u8) callconv(.c) u16 {
    return ra8_sci_putc_polling(k_modem_uart_channel, byte);
}

fn modemRxByte(_: ?*anyopaque, out_byte: *u8) callconv(.c) u16 {
    return ra8_sci_getc_polling(k_modem_uart_channel, out_byte);
}

fn modemNowMs(_: ?*anyopaque) callconv(.c) u32 {
    return ra8_now_ms();
}

fn modemOnCregUrc(line_opt: ?[*:0]const u8, _: ?*anyopaque) callconv(.c) void {
    const line = line_opt orelse return;
    var stat: u32 = 0;
    if (modemParseLastUint(line, &stat)) {
        s_creg_stat = @truncate(stat);
        s_creg_seen = true;
    }
}

fn modemPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn modemClocksOrHalt(out_pclka_hz: *u32) void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    const clk_sci = FwClockModule{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_mikrobus,
    };
    if ((ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) or
        (fw_clock_rate_for(ra8_board_clock(), clk_sci, out_pclka_hz) != k_ra8_ok))
    {
        modemPanicHalt();
    }
}

fn modemPfsOrHalt() void {
    if (ra8_pfs_route_peripheral(k_ra8_board_mikrobus_tx, k_ra8_psel_sci_async, "modem_at_demo.txd7") != k_ra8_ok) {
        modemPanicHalt();
    }
    if (ra8_pfs_route_peripheral(k_ra8_board_mikrobus_rx, k_ra8_psel_sci_async, "modem_at_demo.rxd7") != k_ra8_ok) {
        modemPanicHalt();
    }
}

fn modemSetupOrHalt() void {
    var pclka_hz: u32 = 0;
    modemClocksOrHalt(&pclka_hz);
    modemPfsOrHalt();
    if (ra8_board_uart_console_init(k_modem_console_baud) != k_ra8_ok) modemPanicHalt();
    const cfg = SciCfg{
        .baud = k_modem_baud,
        .data_bits = k_ra8_sci_data_8,
        .parity = k_ra8_sci_parity_none,
        .stop_bits = k_ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (ra8_sci_init(k_modem_uart_channel, &cfg) != k_ra8_ok) modemPanicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) modemPanicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) modemPanicHalt();
}

fn modemBind(line_buf: [*]u8, line_buf_len: u16) u16 {
    const cfg = ModemAtCfg{
        .io = .{
            .tx_byte = modemTxByte,
            .rx_byte = modemRxByte,
            .now_ms = modemNowMs,
            .ctx = null,
        },
        .line_buf = line_buf,
        .line_buf_len = line_buf_len,
        .default_timeout_ms = k_modem_cmd_timeout_ms,
    };
    const ierr = fw_modem_at_init(&cfg);
    if (ierr != k_ra8_ok) return ierr;
    return fw_modem_at_register_unsolicited_handler("+CREG:", modemOnCregUrc, null);
}

fn modemCmdOk(cmd: [*:0]const u8) u16 {
    return fw_modem_at_send_cmd(cmd, null, k_modem_cmd_timeout_ms);
}

fn modemQuery(cmd: [*:0]const u8, buf: [*]u8, cap: usize) u16 {
    return fw_modem_at_send_cmd_capture(cmd, buf, cap, k_modem_cmd_timeout_ms);
}

fn modemFail(step: []const u8) noreturn {
    modemTx("modem: ");
    modemTx(step);
    modemTx(" FAIL\r\n");
    _ = ra8_board_led_on(k_ra8_board_led2);
    modemPanicHalt();
}

fn modemPhaseSync() void {
    if (modemCmdOk("AT") != k_ra8_ok) modemFail("sync");
    if (modemCmdOk("ATE0") != k_ra8_ok) modemFail("sync");
    if (modemCmdOk("AT+CMEE=1") != k_ra8_ok) modemFail("sync");
}

fn modemPhaseSim() bool {
    var buf: [k_modem_capture_cap]u8 = @splat(0);
    if (modemQuery("AT+CPIN?", &buf, buf.len) != k_ra8_ok) modemFail("cpin");
    return modemLineContains(&buf, "READY");
}

fn modemPhaseSignal(out_rssi: *u32) bool {
    var buf: [k_modem_capture_cap]u8 = @splat(0);
    if (modemQuery("AT+CSQ", &buf, buf.len) != k_ra8_ok) modemFail("csq");
    var rssi: u32 = k_modem_csq_unknown;
    _ = modemParseFirstUint(&buf, &rssi);
    out_rssi.* = rssi;
    modemEmitKv("modem: rssi=", rssi);
    return modemSignalValid(rssi);
}

fn modemPhaseRegistration() bool {
    if (modemCmdOk("AT+CREG=1") != k_ra8_ok) modemFail("creg");
    _ = fw_modem_at_poll();
    if (modemCmdOk("AT+CREG?") != k_ra8_ok) modemFail("creg");
    modemEmitKv(" reg=", s_creg_stat);
    return s_creg_seen and modemCregRegistered(s_creg_stat);
}

fn modemPhaseAttach() bool {
    var buf: [k_modem_capture_cap]u8 = @splat(0);
    if (modemQuery("AT+CGATT?", &buf, buf.len) != k_ra8_ok) modemFail("cgatt");
    var flag: u32 = k_modem_cgatt_detached;
    _ = modemParseFirstUint(&buf, &flag);
    modemEmitKv(" attach=", flag);
    return flag == k_modem_cgatt_attached;
}

fn modemPhaseError() bool {
    const err = modemCmdOk("AT+NOSUCHCMD");
    return modemStepPassed(true, err);
}

pub fn main() void {
    modemSetupOrHalt();
    ra8_isr_globals_enable();

    if (modemBind(&s_line, @intCast(s_line.len)) != k_ra8_ok) modemFail("init");

    modemPhaseSync();
    const sim_ready = modemPhaseSim();
    var rssi: u32 = k_modem_csq_unknown;
    const signal_ok = modemPhaseSignal(&rssi);
    const registered = modemPhaseRegistration();
    const attached = modemPhaseAttach();
    const cme_ok = modemPhaseError();

    const ok = modemRunOk(sim_ready, signal_ok, registered, attached, cme_ok);
    modemTx(" cme=");
    modemTx(if (cme_ok) "ok" else "no");
    modemTx(if (ok) " PASS\r\n" else " FAIL\r\n");

    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_modem_heartbeat_ms);
    }
}
