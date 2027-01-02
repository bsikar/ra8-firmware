//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 CANFD MRAM ECC (CNECC) HAL demo (HUM Ch 42.2).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const err_ok: u16 = core.err.ok;
const err_invalid_arg: u16 = 0x103;
const err_crc_mismatch: u16 = 0x405;
const err_null_ptr: u16 = 0x504;

const demo_baud: u32 = 115200;
const demo_period_ms: u32 = 1000;

const HandlerCtx = struct {
    calls: u32 = 0,
    last_instance: u8 = 0xFF,
    last_2bit: bool = false,
    last_addr: u16 = 0,
};

var g_sample_words: [8]u32 align(4) = .{
    0x11223344,
    0x55667788,
    0x99AABBCC,
    0xDDEEFF00,
    0xA5A55A5A,
    0x0F1E2D3C,
    0x4B5A6978,
    0xCAFEBABE,
};

fn onCneccError(ctx: ?*anyopaque, instance: u8, is_2bit: bool, err_addr: u16) void {
    const state: *HandlerCtx = @ptrCast(@alignCast(ctx orelse return));
    state.calls += 1;
    state.last_instance = instance;
    state.last_2bit = is_2bit;
    state.last_addr = err_addr;
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &rates) != err_ok) panicHalt();
}

fn runSelfTest() bool {
    if (hal.cnecc.ra8_cnecc_init(null) != err_null_ptr) return false;
    if (hal.cnecc.ra8_cnecc_enable_instance(2) != err_invalid_arg) return false;
    if (hal.cnecc.ra8_cnecc_disable_instance(2) != err_invalid_arg) return false;

    const inst_cfg = hal.cnecc.InstanceCfg{
        .correct_1bit = true,
        .irq_1bit = true,
        .irq_2bit = true,
        .enable = true,
    };
    const cfg = hal.cnecc.Config{
        .instances = .{ inst_cfg, inst_cfg },
    };
    if (hal.cnecc.ra8_cnecc_init(&cfg) != err_ok) return false;

    var st0: hal.cnecc.Status = undefined;
    var st1: hal.cnecc.Status = undefined;
    if (hal.cnecc.ra8_cnecc_get_status(0, &st0) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_get_status(1, &st1) != err_ok) return false;
    if (st0.err_present or st0.err_1bit or st0.err_2bit or st0.overflow) return false;
    if (st1.err_present or st1.err_1bit or st1.err_2bit or st1.overflow) return false;

    if (hal.cnecc.ra8_cnecc_set_correction_permission(0, false) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_set_correction_permission(0, true) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_set_irq_enables(0, false, true) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_set_irq_enables(0, true, true) != err_ok) return false;

    var test_active: bool = true;
    if (hal.cnecc.ra8_cnecc_test_mode_disable(0) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_test_mode_active(0, &test_active) != err_ok) return false;
    if (test_active) return false;

    const buf_addr: u32 = @truncate(@intFromPtr(&g_sample_words));
    const buf_len: u32 = @sizeOf(@TypeOf(g_sample_words));
    var ecc: u32 = 0;
    if (hal.cnecc.ra8_cnecc_compute(buf_addr, buf_len, &ecc) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_verify(buf_addr, buf_len, ecc) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_verify(buf_addr, buf_len, ecc ^ 1) != err_crc_mismatch) return false;

    var ctx: HandlerCtx = .{};
    var mirror: hal.cnecc.Counters = .{};
    if (hal.cnecc.ra8_cnecc_attach_handler(&onCneccError, &ctx) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_set_counter_mirror(0, &mirror) != err_ok) return false;
    hal.cnecc.ra8_cnecc_dispatch(0, false, 0x0010);
    if (ctx.calls != 1 or ctx.last_instance != 0 or ctx.last_2bit or ctx.last_addr != 0x0010) return false;
    var cnt: hal.cnecc.Counters = .{};
    if (hal.cnecc.ra8_cnecc_get_counters(0, &cnt) != err_ok) return false;
    if (cnt.one_bit_count != 1 or mirror.one_bit_count != 1) return false;
    if (hal.cnecc.ra8_cnecc_reset_counters(0) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_set_counter_mirror(0, null) != err_ok) return false;

    if (hal.cnecc.ra8_cnecc_enter_standby() != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_exit_standby() != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_clear_status(0) != err_ok) return false;
    if (hal.cnecc.ra8_cnecc_deinit() != err_ok) return false;
    return true;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const ok = runSelfTest();
    while (true) {
        if (ok) {
            _ = board.console.write("cnecc: init=ok verify=ok standby=ok PASS\r\n");
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write("cnecc: selftest FAIL\r\n");
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(demo_period_ms);
    }
}
