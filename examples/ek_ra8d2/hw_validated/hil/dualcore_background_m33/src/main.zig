const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;

const k_dualcore_bg_hil_baud: u32 = 115200;
const k_bg_sram_base: usize = 0x22100000;
const k_bg_m33_signature: u32 = 0x33330033;
const k_bg_target_count: u32 = 1000;
const k_m85_sig_poll_budget: u32 = 10000000;
const k_m85_done_poll_budget: u32 = 50000000;

const dualcore_bg_t = extern struct {
    counter: u32,
    done: u32,
    m33_sig: u32,
};

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

const k_dualcore_bg_pass_banner = "dualcore_background_m33: count PASS\r\n";

fn dualcore_bg() *volatile dualcore_bg_t {
    return @ptrFromInt(k_bg_sram_base);
}

fn dualcore_bg_hil_console_init() bool {
    const cfg = board.bringup.Cfg{ .console_baud = k_dualcore_bg_hil_baud };
    var out = board.bringup.Rates{};
    return board.bringup.run(&cfg, &out) == k_ra8_ok;
}

fn dualcore_bg_hil_emit_pass() void {
    _ = board.console.write(k_dualcore_bg_pass_banner);
    _ = board.console.flush();
}

fn zero_bg(bg: *volatile dualcore_bg_t) void {
    bg.counter = 0;
    bg.done = 0;
    bg.m33_sig = 0;
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn wait_for_m33_sig(bg: *const volatile dualcore_bg_t) bool {
    var i: u32 = 0;
    while (i < k_m85_sig_poll_budget) : (i += 1) {
        if (bg.m33_sig == k_bg_m33_signature) return true;
    }
    return false;
}

fn wait_for_done(bg: *const volatile dualcore_bg_t) bool {
    var i: u32 = 0;
    while (i < k_m85_done_poll_budget) : (i += 1) {
        if (bg.done == 1) return true;
    }
    return false;
}

fn park_forever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

pub fn main() noreturn {
    core.log.init();
    core.log.emitInfo("M85", "==== RA8D2 dualcore_background_m33 demo ====");
    core.log.emitInfo("M85", "Cortex-M85 primary core online");
    core.log.emitInfo("M85", "shared block in SRAM at 0x22100000");

    if (!dualcore_bg_hil_console_init()) {
        core.log.emitInfo("M85", "VCOM console init failed -- HIL banner unavailable");
    }

    const bg = dualcore_bg();
    zero_bg(bg);

    core.log.emitInfo("M85", "releasing Cortex-M33 secondary core ...");
    const err = hal.abi.ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    core.log.emitInfoVal("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        core.log.emitInfo("M85", "release FAILED -- halting");
        park_forever();
    }

    if (wait_for_m33_sig(bg)) {
        core.log.emitInfo("M85", "M33 is alive");
    } else {
        core.log.emitInfo("M85", "M33 signature not seen -- did it boot?");
    }

    core.log.emitInfo("M85", "M85 yielding -- waiting for M33 to finish counting ...");
    if (!wait_for_done(bg)) {
        core.log.emitInfo("M85", "M33 done flag not seen -- timed out");
        park_forever();
    }

    asm volatile ("dmb" ::: .{ .memory = true });
    const final_count = bg.counter;
    core.log.emitInfoVal("M85", "M33 counted to", final_count);

    if (final_count == k_bg_target_count) {
        core.log.emitInfo("M85", "dualcore_background_m33 PASS");
        dualcore_bg_hil_emit_pass();
    } else {
        core.log.emitInfo("M85", "dualcore_background_m33 FAIL -- wrong count");
    }

    park_forever();
}
