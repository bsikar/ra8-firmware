// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! TSN scheduled-traffic demo: 802.1Qbv time-aware + 802.1Qav credit shaper.

const k_tsn_baud: u32 = 115200;
const k_tsn_period_ms: u32 = 1000;
const k_tsn_win_units: u32 = 125000;
const k_tsn_cycle_units: u32 = 250000;
const k_tsn_cbs_increment: u32 = 1500;
const k_tsn_cbs_upper_lim: u32 = 65536;
const k_tsn_mode_poll_max: u32 = 100000;

const k_tsn_radix: u8 = 10;
const k_tsn_dec_u32_max: usize = 10;
const k_tsn_dec_u64_max: usize = 20;
const k_tsn_gate_entries: usize = 2;

const k_tsn_hex_u32_digits: usize = 8;
const k_tsn_hex_nibble_bits: u5 = 4;
const k_tsn_hex_nibble_mask: u32 = 0x0F;

const k_tsn_gptp_window_ms: u32 = 200;
const k_tsn_ns_per_ms: u64 = 1000000;
const k_tsn_ns_per_sec: u64 = 1000000000;
const k_tsn_sec_flatten_max: u64 = 18446744073;
const k_tsn_tolerance_pct: u64 = 10;
const k_tsn_pct_full: u64 = 100;
const k_tsn_gate_ptp_only: u8 = 0x80;

const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_timeout: u16 = 515;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_mstp_eswm: u16 = 542;
const k_ra8_gptp_timer_0: u8 = 0;
const k_ra8_etha_port_0: u8 = 0;
const k_ra8_etha_tc_2: u8 = 2;
const k_ra8_etha_tc_7: usize = 7;
const k_ra8_etha_tc_count: usize = 8;
const k_ra8_etha_opc_reset: u8 = 0;
const k_ra8_etha_opc_disable: u8 = 1;
const k_ra8_etha_opc_config: u8 = 2;
const k_ra8_etha_opc_operation: u8 = 3;
const k_ra8_etha_ops_reset: u8 = 0;
const k_ra8_etha_ops_operation: u8 = 3;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const EthGptpCfg = extern struct {
    clk_hz: u32 = 0,
};

const EthaConfig = extern struct {
    initial_mode: u8 = 0,
    eaeie0_mask: u32 = 0,
    eaeie1_mask: u32 = 0,
    eaeie2_mask: u32 = 0,
};

const EthaStatus = extern struct {
    ops: u8 = 0,
    eaeis0: u32 = 0,
    eaeis1: u32 = 0,
    eaeis2: u32 = 0,
    tas_cycle: u32 = 0,
};

const EthaCbsParam = extern struct {
    increment: u32 = 0,
    upper_lim: u32 = 0,
};

const EthaTasEntry = extern struct {
    gate_time_ns: u32 = 0,
    gate_open: bool = false,
};

const EthaTasQueue = extern struct {
    entries: ?[*]const EthaTasEntry = null,
    count: u16 = 0,
};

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
extern fn ra8_cgc_eswclk_init() callconv(.c) u16;
extern fn ra8_cgc_eswclk_hz(out_hz: *u32) callconv(.c) u16;
extern fn ra8_mstp_enable(periph: u16) callconv(.c) u16;
extern fn ra8_eth_coma_bringup() callconv(.c) u16;
extern fn ra8_eth_gptp_init(cfg: *const EthGptpCfg) callconv(.c) u16;
extern fn ra8_eth_gptp_timer_enable(timer: u8) callconv(.c) u16;
extern fn ra8_eth_gptp_get_time(timer: u8, out_sec: *u64, out_nsec: *u32) callconv(.c) u16;
extern fn ra8_etha_init(port: u8, cfg: *const EthaConfig) callconv(.c) u16;
extern fn ra8_etha_set_mode(port: u8, mode: u8) callconv(.c) u16;
extern fn ra8_etha_get_status(port: u8, out: *EthaStatus) callconv(.c) u16;
extern fn ra8_etha_configure_cbs(port: u8, tc: u8, enable: u8, param: *const EthaCbsParam) callconv(.c) u16;
extern fn ra8_etha_get_cbs_state(port: u8, tc: u8, enabled: *u8, gate_open: *u8, oper: *EthaCbsParam) callconv(.c) u16;
extern fn ra8_etha_set_tas_schedule(port: u8, queues: [*]const EthaTasQueue, init_gate_states: u8, cycle_time_ns: u32, start_time: u64) callconv(.c) u16;
extern fn ra8_etha_tas_ram_reset(port: u8) callconv(.c) u16;
extern fn ra8_etha_read_tas_entry(port: u8, address: u8, out: *EthaTasEntry) callconv(.c) u16;
extern fn ra8_etha_enable_tas(port: u8, enable: u8) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_time_ms() callconv(.c) u32;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const k_tsn_tas_prefix = "tsn: tas_entries=";
const k_tsn_cbs_prefix = "tsn: cbs_en=";
const k_tsn_cbs_gate_sep = " gate=";
const k_tsn_cyc_prefix = "tsn: tas_cycle=";
const k_tsn_base_prefix = "tsn: gptp_adv_ns=";
const k_tsn_base_sep = " sys_ms=";
const k_tsn_crlf = "\r\n";
const k_tsn_verdict_pass = "tsn: schedule PASS\r\n";
const k_tsn_verdict_fail = "tsn: schedule FAIL\r\n";

const k_tsn_fail_prefix = "tsn: fail step=";
const k_tsn_fail_err = " err=0x";
const k_tsn_fail_idx = " idx=";
const k_tsn_fail_got = " got=";
const k_tsn_fail_want = " want=";
const k_tsn_fail_band = " band=";
const k_tsn_fail_open = "/open=";

fn tsnPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn tsnWrite(bytes: []const u8) void {
    if (bytes.len == 0) return;
    _ = ra8_board_uart_console_write(bytes.ptr, bytes.len);
}

fn tsnWriteU32(val: u32) void {
    var buf: [k_tsn_dec_u32_max]u8 = @splat(0);
    if (val == 0) {
        buf[0] = '0';
        tsnWrite(buf[0..1]);
        return;
    }
    var tmp: [k_tsn_dec_u32_max]u8 = @splat(0);
    var n: usize = 0;
    var v = val;
    while (v != 0) : (n += 1) {
        tmp[n] = '0' + @as(u8, @intCast(v % k_tsn_radix));
        v /= k_tsn_radix;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    tsnWrite(buf[0..n]);
}

fn tsnWriteU64(val: u64) void {
    var buf: [k_tsn_dec_u64_max]u8 = @splat(0);
    if (val == 0) {
        buf[0] = '0';
        tsnWrite(buf[0..1]);
        return;
    }
    var tmp: [k_tsn_dec_u64_max]u8 = @splat(0);
    var n: usize = 0;
    var v = val;
    while (v != 0) : (n += 1) {
        tmp[n] = '0' + @as(u8, @intCast(v % k_tsn_radix));
        v /= k_tsn_radix;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    tsnWrite(buf[0..n]);
}

fn tsnFlattenNs(sec: u64, nsec: u32) u64 {
    if (sec > k_tsn_sec_flatten_max) {
        return 0xFFFF_FFFF_FFFF_FFFF;
    }
    return (sec * k_tsn_ns_per_sec) + @as(u64, nsec);
}

fn tsnWriteHex32(val: u32) void {
    var buf: [k_tsn_hex_u32_digits]u8 = @splat(0);
    for (0..k_tsn_hex_u32_digits) |i| {
        const shift: u5 = @intCast((k_tsn_hex_u32_digits - 1 - i) * k_tsn_hex_nibble_bits);
        const nib: u8 = @intCast((val >> shift) & k_tsn_hex_nibble_mask);
        buf[i] = if (nib < k_tsn_radix) ('0' + nib) else ('a' + (nib - k_tsn_radix));
    }
    tsnWrite(&buf);
}

fn tsnFailBegin(step: []const u8) void {
    tsnWrite(k_tsn_fail_prefix);
    tsnWrite(step);
}

fn tsnFailMismatch(step: []const u8, got: u32, want: u32) void {
    tsnFailBegin(step);
    tsnWrite(k_tsn_fail_got);
    tsnWriteU32(got);
    tsnWrite(k_tsn_fail_want);
    tsnWriteU32(want);
    tsnWrite(k_tsn_crlf);
}

fn tsnFailErr(step: []const u8, err: u16) void {
    tsnFailBegin(step);
    tsnWrite(k_tsn_fail_err);
    tsnWriteHex32(err);
    tsnWrite(k_tsn_crlf);
}

fn tsnWriteEntry(entry: *const EthaTasEntry) void {
    tsnWriteU32(entry.gate_time_ns);
    tsnWrite(k_tsn_fail_open);
    tsnWriteU32(if (entry.gate_open) 1 else 0);
}

fn tsnFailEntry(index: u8, err: u16, got: *const EthaTasEntry, want: *const EthaTasEntry) void {
    tsnFailBegin("read_tas_entry");
    tsnWrite(k_tsn_fail_idx);
    tsnWriteU32(index);
    if (err != k_ra8_ok) {
        tsnWrite(k_tsn_fail_err);
        tsnWriteHex32(err);
    } else {
        tsnWrite(k_tsn_fail_got);
        tsnWriteEntry(got);
        tsnWrite(k_tsn_fail_want);
        tsnWriteEntry(want);
    }
    tsnWrite(k_tsn_crlf);
}

fn tsnCheckTimeBase() bool {
    var sec0: u64 = 0;
    var nsec0: u32 = 0;
    var sec1: u64 = 0;
    var nsec1: u32 = 0;
    var ok = true;

    const ms0 = ra8_time_ms();
    const t0_err = ra8_eth_gptp_get_time(k_ra8_gptp_timer_0, &sec0, &nsec0);
    if (t0_err != k_ra8_ok) {
        tsnFailErr("gptp_get_time", t0_err);
        ok = false;
    }
    ra8_delay_ms(k_tsn_gptp_window_ms);
    const t1_err = ra8_eth_gptp_get_time(k_ra8_gptp_timer_0, &sec1, &nsec1);
    if (t1_err != k_ra8_ok) {
        tsnFailErr("gptp_get_time", t1_err);
        ok = false;
    }
    const elapsed_ms = ra8_time_ms() -% ms0;
    const ns0 = tsnFlattenNs(sec0, nsec0);
    const ns1 = tsnFlattenNs(sec1, nsec1);
    const advance_ns: u64 = if (ns1 > ns0) (ns1 - ns0) else 0;
    const expected_ns: u64 = @as(u64, elapsed_ms) * k_tsn_ns_per_ms;
    const band_ns: u64 = (expected_ns * k_tsn_tolerance_pct) / k_tsn_pct_full;

    tsnWrite(k_tsn_base_prefix);
    tsnWriteU64(advance_ns);
    tsnWrite(k_tsn_base_sep);
    tsnWriteU32(elapsed_ms);
    tsnWrite(k_tsn_crlf);

    if (elapsed_ms == 0) {
        tsnFailBegin("gptp_window");
        tsnWrite(k_tsn_crlf);
        return false;
    }
    if ((advance_ns > (expected_ns + band_ns)) or (advance_ns < (expected_ns - band_ns))) {
        tsnFailBegin("gptp_band");
        tsnWrite(k_tsn_fail_want);
        tsnWriteU64(expected_ns);
        tsnWrite(k_tsn_fail_band);
        tsnWriteU64(band_ns);
        tsnWrite(k_tsn_crlf);
        ok = false;
    }
    return ok;
}

fn tsnTasEntryMatches(index: u8, want: *const EthaTasEntry) bool {
    var got = EthaTasEntry{};
    const err = ra8_etha_read_tas_entry(k_ra8_etha_port_0, index, &got);
    const same = (err == k_ra8_ok) and (got.gate_time_ns == want.gate_time_ns) and (got.gate_open == want.gate_open);
    if (!same) {
        tsnFailEntry(index, err, &got, want);
    }
    return same;
}

fn tsnProgramTas() bool {
    var ok = true;
    const entries: [k_tsn_gate_entries]EthaTasEntry = .{
        .{ .gate_time_ns = k_tsn_win_units, .gate_open = true },
        .{ .gate_time_ns = k_tsn_win_units, .gate_open = false },
    };
    var queues: [k_ra8_etha_tc_count]EthaTasQueue = @splat(.{});
    queues[k_ra8_etha_tc_7].entries = &entries;
    queues[k_ra8_etha_tc_7].count = @intCast(k_tsn_gate_entries);

    const reset_err = ra8_etha_tas_ram_reset(k_ra8_etha_port_0);
    if (reset_err != k_ra8_ok) {
        tsnFailErr("tas_ram_reset", reset_err);
        ok = false;
    }
    const sched_err = ra8_etha_set_tas_schedule(
        k_ra8_etha_port_0,
        &queues,
        k_tsn_gate_ptp_only,
        k_tsn_cycle_units,
        0,
    );
    if (sched_err != k_ra8_ok) {
        tsnFailErr("set_tas_schedule", sched_err);
        ok = false;
    }
    for (0..k_tsn_gate_entries) |idx| {
        if (!tsnTasEntryMatches(@intCast(idx), &entries[idx])) {
            ok = false;
        }
    }
    const enable_err = ra8_etha_enable_tas(k_ra8_etha_port_0, 1);
    if (enable_err != k_ra8_ok) {
        tsnFailErr("enable_tas", enable_err);
        ok = false;
    }
    tsnWrite(k_tsn_tas_prefix);
    tsnWriteU32(@intCast(k_tsn_gate_entries));
    tsnWrite(k_tsn_crlf);
    return ok;
}

fn tsnWaitOps(target: u8) u16 {
    for (0..k_tsn_mode_poll_max) |_| {
        var sts = EthaStatus{};
        const err = ra8_etha_get_status(k_ra8_etha_port_0, &sts);
        if (err != k_ra8_ok) return err;
        if (sts.ops == target) return k_ra8_ok;
    }
    return k_ra8_err_hw_timeout;
}

fn tsnEnterConfig() bool {
    var err = ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_disable);
    if (err == k_ra8_ok) err = ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_reset);
    if (err == k_ra8_ok) err = tsnWaitOps(k_ra8_etha_ops_reset);
    if (err == k_ra8_ok) err = ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_disable);
    if (err == k_ra8_ok) err = ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_config);
    if (err != k_ra8_ok) {
        tsnFailErr("enter_config", err);
        return false;
    }
    return true;
}

fn tsnEnterOperation() bool {
    var err = ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_operation);
    if (err == k_ra8_ok) err = tsnWaitOps(k_ra8_etha_ops_operation);
    if (err != k_ra8_ok) {
        tsnFailErr("enter_operation", err);
        return false;
    }
    return true;
}

fn tsnProgramCbs() bool {
    var ok = true;
    const param = EthaCbsParam{
        .increment = k_tsn_cbs_increment,
        .upper_lim = k_tsn_cbs_upper_lim,
    };
    const cfg_err = ra8_etha_configure_cbs(k_ra8_etha_port_0, k_ra8_etha_tc_2, 1, &param);
    if (cfg_err != k_ra8_ok) {
        tsnFailErr("configure_cbs", cfg_err);
        ok = false;
    }
    var enabled: u8 = 0;
    var gate_open: u8 = 0;
    var oper = EthaCbsParam{};
    const st_err = ra8_etha_get_cbs_state(k_ra8_etha_port_0, k_ra8_etha_tc_2, &enabled, &gate_open, &oper);
    if (st_err != k_ra8_ok) {
        tsnFailErr("get_cbs_state", st_err);
        ok = false;
    }
    const oper_match = (enabled == 1) and (oper.increment == k_tsn_cbs_increment) and (oper.upper_lim == k_tsn_cbs_upper_lim);
    if ((st_err == k_ra8_ok) and !oper_match) {
        tsnFailMismatch("cbs_oper", enabled, 1);
        ok = false;
    }
    tsnWrite(k_tsn_cbs_prefix);
    tsnWriteU32(enabled);
    tsnWrite(k_tsn_cbs_gate_sep);
    tsnWriteU32(gate_open);
    tsnWrite(k_tsn_crlf);
    return ok;
}

fn tsnLogStatus() bool {
    var ok = true;
    var sts = EthaStatus{};
    for (0..k_tsn_mode_poll_max) |_| {
        const err = ra8_etha_get_status(k_ra8_etha_port_0, &sts);
        if (err != k_ra8_ok) {
            tsnFailErr("get_status", err);
            ok = false;
            break;
        }
        if (sts.tas_cycle == k_tsn_cycle_units) break;
    }
    tsnWrite(k_tsn_cyc_prefix);
    tsnWriteU32(sts.tas_cycle);
    tsnWrite(k_tsn_crlf);
    if (ok and (sts.tas_cycle != k_tsn_cycle_units)) {
        tsnFailMismatch("tas_cycle", sts.tas_cycle, k_tsn_cycle_units);
        ok = false;
    }
    return ok;
}

fn tsnRunCycle() bool {
    var ok = true;
    if (!tsnCheckTimeBase()) ok = false;
    if (!tsnEnterConfig()) ok = false;
    if (!tsnProgramTas()) ok = false;
    if (!tsnProgramCbs()) ok = false;
    if (!tsnEnterOperation()) ok = false;
    if (!tsnLogStatus()) ok = false;
    return ok;
}

fn tsnSetupOrHalt() void {
    const bringup_cfg = BringupCfg{
        .console_baud = k_tsn_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) tsnPanicHalt();
    if (ra8_cgc_eswclk_init() != k_ra8_ok) tsnPanicHalt();
}

fn tsnArmTimeBase() u16 {
    var eswclk_hz: u32 = 0;
    const hz_err = ra8_cgc_eswclk_hz(&eswclk_hz);
    if (hz_err != k_ra8_ok) return hz_err;
    const cfg = EthGptpCfg{ .clk_hz = eswclk_hz };
    const init_err = ra8_eth_gptp_init(&cfg);
    if (init_err != k_ra8_ok) return init_err;
    return ra8_eth_gptp_timer_enable(k_ra8_gptp_timer_0);
}

fn tsnArm() u16 {
    const mstp_err = ra8_mstp_enable(k_ra8_mstp_eswm);
    if (mstp_err != k_ra8_ok) return mstp_err;
    const coma_err = ra8_eth_coma_bringup();
    if (coma_err != k_ra8_ok) return coma_err;
    const gptp_err = tsnArmTimeBase();
    if (gptp_err != k_ra8_ok) return gptp_err;
    const cfg = EthaConfig{
        .initial_mode = k_ra8_etha_opc_disable,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    const etha_err = ra8_etha_init(k_ra8_etha_port_0, &cfg);
    if (etha_err != k_ra8_ok) return etha_err;
    return ra8_etha_set_mode(k_ra8_etha_port_0, k_ra8_etha_opc_disable);
}

pub fn main() void {
    tsnSetupOrHalt();
    ra8_isr_globals_enable();

    if (tsnArm() != k_ra8_ok) tsnPanicHalt();

    while (true) {
        const healthy = tsnRunCycle();
        tsnWrite(if (healthy) k_tsn_verdict_pass else k_tsn_verdict_fail);
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_tsn_period_ms);
    }
    tsnPanicHalt();
}
