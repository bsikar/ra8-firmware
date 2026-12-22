const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;

const k_dualcore_bg_hil_baud: u32 = 115200;
const k_bg_sram_base: usize = 0x22100000;
const k_bg_m33_signature: u32 = 0x33330033;
const k_bg_target_count: u32 = 1000;
const k_m85_sig_poll_budget: u32 = 10000000;
const k_m85_done_poll_budget: u32 = 50000000;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_irq_globals: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    leds_initialized: u32 = 0,
    console_ready: bool = false,
};

const dualcore_bg_t = extern struct {
    counter: u32,
    done: u32,
    m33_sig: u32,
};

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

extern fn ra8_log_init() void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(buf, len));
}
inline fn ra8_board_uart_console_flush() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_cpu1_release(vtor: *const u32, stack_top: *const u32) ra8_err_t;

const k_dualcore_bg_pass_banner = "dualcore_background_m33: count PASS\r\n";

fn dualcore_bg() *volatile dualcore_bg_t {
    return @ptrFromInt(k_bg_sram_base);
}

fn dualcore_bg_hil_console_init() bool {
    const cfg = ra8_board_bringup_cfg_t{ .console_baud = k_dualcore_bg_hil_baud };
    var out = ra8_board_bringup_out_t{};
    return ra8_board_bringup(&cfg, &out) == k_ra8_ok;
}

fn dualcore_bg_hil_emit_pass() void {
    _ = ra8_board_uart_console_write(k_dualcore_bg_pass_banner.ptr, k_dualcore_bg_pass_banner.len);
    _ = ra8_board_uart_console_flush();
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
    ra8_log_init();
    ra8_log_emit_info("M85", "==== RA8D2 dualcore_background_m33 demo ====");
    ra8_log_emit_info("M85", "Cortex-M85 primary core online");
    ra8_log_emit_info("M85", "shared block in SRAM at 0x22100000");

    if (!dualcore_bg_hil_console_init()) {
        ra8_log_emit_info("M85", "VCOM console init failed -- HIL banner unavailable");
    }

    const bg = dualcore_bg();
    zero_bg(bg);

    ra8_log_emit_info("M85", "releasing Cortex-M33 secondary core ...");
    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        park_forever();
    }

    if (wait_for_m33_sig(bg)) {
        ra8_log_emit_info("M85", "M33 is alive");
    } else {
        ra8_log_emit_info("M85", "M33 signature not seen -- did it boot?");
    }

    ra8_log_emit_info("M85", "M85 yielding -- waiting for M33 to finish counting ...");
    if (!wait_for_done(bg)) {
        ra8_log_emit_info("M85", "M33 done flag not seen -- timed out");
        park_forever();
    }

    asm volatile ("dmb" ::: .{ .memory = true });
    const final_count = bg.counter;
    ra8_log_emit_info_val("M85", "M33 counted to", final_count);

    if (final_count == k_bg_target_count) {
        ra8_log_emit_info("M85", "dualcore_background_m33 PASS");
        dualcore_bg_hil_emit_pass();
    } else {
        ra8_log_emit_info("M85", "dualcore_background_m33 FAIL -- wrong count");
    }

    park_forever();
}
