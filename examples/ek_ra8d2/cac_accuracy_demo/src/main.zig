const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const cac_demo_baud: u32 = 115200;
const cac_demo_period_ms: u32 = 1000;
const cac_demo_main_hz: u32 = 24_000_000;
const cac_demo_loco_hz: u32 = 32768;
const cac_demo_ref_div: u32 = 32;
const cac_demo_tol_shift: u5 = 4;
const cac_demo_cacr1_main: u8 = 0x00;
const cac_demo_cacr2_loco: u8 = 0x09;

const k_ra8_cac_base_addr: usize = 0x40202400;

const RCacRegs = extern struct {
    CACR0: u8,
    CACR1: u8,
    CACR2: u8,
    CAICR: u8,
    CASTR: u8,
    _r0: u8,
    CAULVR: u16,
    CALLVR: u16,
    CACNTBR: u16,
};

const ok_msg = "cac: meas=ok ferr=0 ovf=0 ok=Y\r\n";
const bad_msg = "cac: meas=TIMEOUT-or-err ok=N\r\n";

pub export var g_cac_count: u32 = 0;
pub export var g_cac_ok: u32 = 0;
pub export var g_cac_status: u32 = 0;
pub export var g_cac_heartbeat: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = cac_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
}

fn configure() u16 {
    const expected: u32 = cac_demo_main_hz / (cac_demo_loco_hz / cac_demo_ref_div);
    const tol: u32 = expected >> cac_demo_tol_shift;
    const upper: u16 = @intCast(expected + tol);
    const lower: u16 = @intCast(expected - tol);

    const err = hal.cac.ra8_cac_init(upper, lower);
    if (err != core.err.ok) return err;

    const cac: *volatile RCacRegs = @ptrFromInt(k_ra8_cac_base_addr);
    cac.CACR1 = cac_demo_cacr1_main;
    cac.CACR2 = cac_demo_cacr2_loco;
    return core.err.ok;
}

fn sample(out_ok: *bool) u16 {
    var count: u16 = 0;
    const meas = hal.cac.ra8_cac_measure(&count);
    const meas_ok = meas == core.err.ok;

    var status: u8 = 0;
    const serr = hal.cac.ra8_cac_get_status(&status);
    if (serr != core.err.ok) return serr;

    const st_p: *volatile u32 = &g_cac_status;
    const cnt_p: *volatile u32 = &g_cac_count;
    st_p.* = status;
    if (meas_ok) cnt_p.* = count;

    const ferrf = (status & hal.cac.status_ferrf) != 0;
    const ovff = (status & hal.cac.status_ovff) != 0;
    out_ok.* = meas_ok and !ferrf and !ovff;
    return core.err.ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (configure() != core.err.ok) panicHalt();

    const ok_p: *volatile u32 = &g_cac_ok;
    const hb_p: *volatile u32 = &g_cac_heartbeat;
    while (true) {
        var ok = false;
        const err = sample(&ok);
        const good = err == core.err.ok and ok;
        ok_p.* = if (good) 1 else 0;
        if (good) {
            _ = board.console.write(ok_msg);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(bad_msg);
            _ = board.leds.toggle(board.leds.led2);
        }
        hb_p.* += 1;
        core.time.delayMs(cac_demo_period_ms);
    }
}
