const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_agt_periodic_baud: u32 = 115200;
const k_agt_periodic_poll_ms: u32 = 10;
const k_agt_periodic_channel: u8 = 0;
const k_agt_periodic_reload: u16 = 0x7FFF;
const k_agt_periodic_undf_bit: u8 = 0x20;

const s_log_msg = "agt: tick OK\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = k_agt_periodic_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) panicHalt();
}

fn arm() u16 {
    return hal.sys.agt.ra8_agt_start_free_run(k_agt_periodic_channel, k_agt_periodic_reload);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (arm() != core.err.ok) panicHalt();

    while (true) {
        var status: u8 = 0;
        if (hal.sys.agt.ra8_agt_get_status(k_agt_periodic_channel, &status) != core.err.ok) break;
        if ((status & k_agt_periodic_undf_bit) != 0) {
            if (board.leds.toggle(board.leds.led1) != core.err.ok) break;
            if (board.console.write(s_log_msg) != core.err.ok) break;
            if (hal.sys.agt.ra8_agt_stop(k_agt_periodic_channel) != core.err.ok) break;
            if (arm() != core.err.ok) break;
        }
        core.time.delayMs(k_agt_periodic_poll_ms);
    }
    panicHalt();
}
