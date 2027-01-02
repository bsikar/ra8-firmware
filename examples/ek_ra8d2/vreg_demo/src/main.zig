//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 internal voltage regulator (SYSC.LVOCR) HAL demo (HUM Ch 12).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const err_ok: u16 = core.err.ok;
const err_invalid_arg: u16 = 0x103;
const err_not_supported: u16 = 0x107;
const err_null_ptr: u16 = 0x504;

const demo_baud: u32 = 115200;
const demo_period_ms: u32 = 1000;

const VregCfg = extern struct {
    mode: u8 = 0,
    vccsel: u8 = 0,
    ocp: u8 = 0,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    lv_profile: u8 = 0,
};

const VregStatus = extern struct {
    dcdcctl: u8 = 0,
    vccsel: u8 = 0,
    lvocr: u8 = 0,
    mode: u8 = 0,
    vccsel_dec: u8 = 0,
    lv_profile: u8 = 0,
    ocp: u8 = 0,
    dcdc_ready: bool = false,
    fast_startup: bool = false,
    ldo_boost: bool = false,
    io_buf_on: bool = false,
};

comptime {
    if (@sizeOf(VregCfg) != 6) @compileError("VregCfg size mismatch");
    if (@sizeOf(VregStatus) != 11) @compileError("VregStatus size mismatch");
}

const HandlerCtx = struct {
    calls: u32 = 0,
    last_flags: u8 = 0xFF,
};

fn onVregEvent(ctx: ?*anyopaque, flags: u8) void {
    const st: *HandlerCtx = @ptrCast(@alignCast(ctx orelse return));
    st.calls += 1;
    st.last_flags = flags;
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
    if (hal.abi.ra8_vreg_init(null) != err_null_ptr) return false;
    if (hal.abi.ra8_vreg_get_status(null) != err_null_ptr) return false;

    const bad_mode = VregCfg{ .mode = 2 };
    if (hal.abi.ra8_vreg_init(&bad_mode) != err_invalid_arg) return false;

    const bad_lv = VregCfg{ .lv_profile = 3 };
    if (hal.abi.ra8_vreg_init(&bad_lv) != err_invalid_arg) return false;

    if (hal.abi.ra8_vreg_set_lv_profile(3) != err_invalid_arg) return false;
    if (hal.abi.ra8_vreg_enter_standby(5) != err_invalid_arg) return false;

    const cfg = VregCfg{
        .mode = 0,
        .vccsel = 0,
        .ocp = 0,
        .fast_startup = false,
        .ldo_boost = false,
        .lv_profile = 0,
    };
    if (hal.abi.ra8_vreg_init(&cfg) != err_ok) return false;
    if (hal.abi.ra8_vreg_set_lv_profile(0) != err_ok) return false;

    var st = VregStatus{};
    if (hal.abi.ra8_vreg_get_status(&st) != err_ok) return false;
    if (st.lv_profile != 0 or st.dcdc_ready) return false;

    if (hal.abi.ra8_vreg_set_mode(0) != err_not_supported) return false;
    if (hal.abi.ra8_vreg_set_vccsel(0) != err_not_supported) return false;
    if (hal.abi.ra8_vreg_set_ocp(0) != err_not_supported) return false;
    if (hal.abi.ra8_vreg_set_fast_startup(false) != err_not_supported) return false;
    if (hal.abi.ra8_vreg_set_ldo_boost(false) != err_not_supported) return false;
    if (hal.abi.ra8_vreg_clear_status(0) != err_not_supported) return false;

    var ctx: HandlerCtx = .{};
    if (hal.abi.ra8_vreg_attach_handler(@ptrCast(&onVregEvent), &ctx) != err_ok) return false;
    hal.abi.ra8_vreg_dispatch();
    if (ctx.calls != 1) return false;
    if (hal.abi.ra8_vreg_attach_handler(null, null) != err_ok) return false;

    if (hal.abi.ra8_vreg_enter_standby(0) != err_ok) return false;
    if (hal.abi.ra8_vreg_exit_stop() != err_ok) return false;
    if (hal.abi.ra8_vreg_reset() != err_ok) return false;
    if (hal.abi.ra8_vreg_deinit() != err_ok) return false;
    return true;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const ok = runSelfTest();
    while (true) {
        if (ok) {
            _ = board.console.write("vreg: init=ok status=ok contract=ok PASS\r\n");
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write("vreg: selftest FAIL\r\n");
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(demo_period_ms);
    }
}
