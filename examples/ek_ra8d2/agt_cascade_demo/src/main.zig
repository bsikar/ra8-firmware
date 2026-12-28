const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_agt_agtcr_tundf_msk: u8 = 0x20;

const agt_cas_baud: u32 = 115200;
const agt_cas_poll_ms: u32 = 10;
const agt_cas_reload32: u32 = 0x00017FFF;
const agt_cas_hi_channel: u8 = 1;

const hex = "0123456789ABCDEF";
const head = "agt_cas: tick=";
const tail = "\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = agt_cas_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
}

fn arm() u16 {
    const cfg: hal.sys.agt.CascadeCfg = .{
        .reload32 = agt_cas_reload32,
        .clock = hal.sys.agt.cascade_clk_pclkb,
        .on_underflow = null,
        .ctx = null,
    };
    return hal.sys.agt.ra8_agt_start_cascade(&cfg);
}

fn emitTick(tick: u32) u16 {
    var digits: [8]u8 = undefined;
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        digits[i] = hex[(tick >> shift) & 0xF];
    }
    var err = board.console.write(head);
    if (err != core.err.ok) return err;
    err = board.console.write(&digits);
    if (err != core.err.ok) return err;
    return board.console.write(tail);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (arm() != core.err.ok) panicHalt();

    var tick: u32 = 0;
    while (true) {
        var status: u8 = 0;
        if (hal.sys.agt.ra8_agt_get_status(agt_cas_hi_channel, &status) != core.err.ok) break;
        if ((status & k_ra8_agt_agtcr_tundf_msk) != 0) {
            if (board.leds.toggle(board.leds.led1) != core.err.ok) break;
            tick +%= 1;
            if (emitTick(tick) != core.err.ok) break;
            if (hal.sys.agt.ra8_agt_stop(0) != core.err.ok) break;
            if (hal.sys.agt.ra8_agt_stop(agt_cas_hi_channel) != core.err.ok) break;
            if (arm() != core.err.ok) break;
        }
        core.time.delayMs(agt_cas_poll_ms);
    }
    panicHalt();
}
