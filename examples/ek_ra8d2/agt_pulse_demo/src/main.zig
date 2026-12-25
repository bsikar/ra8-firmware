const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_agt_agtcr_tundf_msk: u8 = 0x20;

const k_agt_pulse_baud: u32 = 115200;
const k_agt_pulse_poll_ms: u32 = 10;
const k_agt_pulse_channel: u8 = 0;
const k_agt_pulse_period: u16 = 0x7FFF;
const k_agt_pulse_duty: u16 = 0x3FFF;

const s_hex = "0123456789ABCDEF";
const s_head = "agt_pulse: tick=";
const s_tail = "\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = k_agt_pulse_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
}

fn arm() u16 {
    const cfg: hal.sys.agt.PulseCfg = .{
        .period = k_agt_pulse_period,
        .duty = k_agt_pulse_duty,
        .mode = hal.sys.agt.pulse_mode_continuous,
        .polarity = hal.sys.agt.polarity_active_high,
        .compare = hal.sys.agt.pulse_compare_a,
    };
    return hal.sys.agt.ra8_agt_start_pulse_output(k_agt_pulse_channel, &cfg);
}

fn emitTick(tick: u32) u16 {
    var digits: [8]u8 = undefined;
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        digits[i] = s_hex[(tick >> shift) & 0xF];
    }
    var err = board.console.write(s_head);
    if (err != core.err.ok) return err;
    err = board.console.write(&digits);
    if (err != core.err.ok) return err;
    return board.console.write(s_tail);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (arm() != core.err.ok) panicHalt();

    var tick: u32 = 0;
    while (true) {
        var status: u8 = 0;
        if (hal.sys.agt.ra8_agt_get_status(k_agt_pulse_channel, &status) != core.err.ok) break;
        if ((status & k_ra8_agt_agtcr_tundf_msk) != 0) {
            if (board.leds.toggle(board.leds.led1) != core.err.ok) break;
            tick +%= 1;
            if (emitTick(tick) != core.err.ok) break;
            if (hal.sys.agt.ra8_agt_stop(k_agt_pulse_channel) != core.err.ok) break;
            if (arm() != core.err.ok) break;
        }
        core.time.delayMs(k_agt_pulse_poll_ms);
    }
    panicHalt();
}
