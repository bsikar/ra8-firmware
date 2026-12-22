const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;

const k_dualcore_mailbox_hil_baud: u32 = 115200;
const k_dualcore_mailbox_addr: usize = 0x22100000;
const k_dualcore_m33_signature: u32 = 33;
const k_dualcore_m33_mul: u32 = 3;
const k_dualcore_m33_add: u32 = 1;
const k_dualcore_poll_budget: u32 = 20000000;
const k_m85_demo_rounds: u32 = 6;
const k_m85_heartbeat_nop: u32 = 4000000;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_irq_globals: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    leds_initialized: u32 = 0,
    console_ready: bool = false,
};

const dualcore_mailbox_t = extern struct {
    request_seq: u32,
    reply_seq: u32,
    request: u32,
    reply: u32,
    m33_signature: u32,
    m33_replies: u32,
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

const k_dualcore_mailbox_pass_banner = "dualcore_mailbox: 6 rounds PASS\r\n";

fn dualcore_mailbox() *volatile dualcore_mailbox_t {
    return @ptrFromInt(k_dualcore_mailbox_addr);
}

fn dualcore_mailbox_hil_console_init() bool {
    const cfg = ra8_board_bringup_cfg_t{ .console_baud = k_dualcore_mailbox_hil_baud };
    var out = ra8_board_bringup_out_t{};
    return ra8_board_bringup(&cfg, &out) == k_ra8_ok;
}

fn dualcore_mailbox_hil_emit_pass() void {
    _ = ra8_board_uart_console_write(k_dualcore_mailbox_pass_banner.ptr, k_dualcore_mailbox_pass_banner.len);
    _ = ra8_board_uart_console_flush();
}

fn wait_for_reply(mb: *const volatile dualcore_mailbox_t, target: u32) bool {
    var i: u32 = 0;
    while (i < k_dualcore_poll_budget) : (i += 1) {
        if (mb.reply_seq == target) return true;
    }
    return false;
}

fn wait_for_m33_boot(mb: *const volatile dualcore_mailbox_t) bool {
    var i: u32 = 0;
    while (i < k_dualcore_poll_budget) : (i += 1) {
        if (mb.m33_signature == k_dualcore_m33_signature) return true;
    }
    return false;
}

fn ping_once(mb: *volatile dualcore_mailbox_t, seq: u32) bool {
    mb.request = seq;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.request_seq = seq;
    if (!wait_for_reply(mb, seq)) return false;
    const expected = seq *% k_dualcore_m33_mul +% k_dualcore_m33_add;
    return mb.reply == expected;
}

fn do_round(mb: *volatile dualcore_mailbox_t, seq: u32) bool {
    ra8_log_emit_info_val("M85", "  -> sent operand to M33", seq);
    if (!ping_once(mb, seq)) {
        ra8_log_emit_info("M85", "  !! M33 reply missing or wrong");
        return false;
    }
    ra8_log_emit_info_val("M85", "  <- M33 replied (3n+1)", mb.reply);
    return true;
}

fn zero_mailbox(mb: *volatile dualcore_mailbox_t) void {
    mb.request_seq = 0;
    mb.reply_seq = 0;
    mb.request = 0;
    mb.reply = 0;
    mb.m33_signature = 0;
    mb.m33_replies = 0;
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn heartbeat_loop(mb: *volatile dualcore_mailbox_t, seq0: u32) noreturn {
    var seq = seq0;
    while (true) {
        var d: u32 = 0;
        while (d < k_m85_heartbeat_nop) : (d += 1) {
            asm volatile ("nop");
        }
        seq +%= 1;
        if (ping_once(mb, seq)) {
            ra8_log_emit_info_val("M85", "heartbeat: both cores alive, M33 replies", mb.m33_replies);
        } else {
            ra8_log_emit_info("M85", "heartbeat: M33 stopped responding");
        }
    }
}

fn park_forever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

pub fn main() noreturn {
    ra8_log_init();
    ra8_log_emit_info("M85", "==== RA8D2 dual-core mailbox demo ====");
    ra8_log_emit_info("M85", "Cortex-M85 primary core online");
    ra8_log_emit_info("M85", "mailbox in shared SRAM at 0x22100000");

    if (!dualcore_mailbox_hil_console_init()) {
        ra8_log_emit_info("M85", "VCOM console init failed -- HIL banner unavailable");
    }

    const mb = dualcore_mailbox();
    zero_mailbox(mb);

    ra8_log_emit_info("M85", "releasing Cortex-M33 secondary core ...");
    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        park_forever();
    }

    if (wait_for_m33_boot(mb)) {
        ra8_log_emit_info_val("M85", "M33 is up; boot signature", mb.m33_signature);
    } else {
        ra8_log_emit_info("M85", "M33 signature not seen -- did it boot?");
    }

    ra8_log_emit_info("M85", "-- exchanging messages with the M33 --");
    var seq: u32 = 0;
    var ok_rounds: u32 = 0;
    var r: u32 = 0;
    while (r < k_m85_demo_rounds) : (r += 1) {
        seq +%= 1;
        if (do_round(mb, seq)) {
            ok_rounds += 1;
        }
    }

    ra8_log_emit_info_val("M85", "demo done; total M33 replies", mb.m33_replies);
    ra8_log_emit_info("M85", "both cores confirmed alive -- idle heartbeat follows");
    if (ok_rounds == k_m85_demo_rounds) {
        dualcore_mailbox_hil_emit_pass();
    }
    heartbeat_loop(mb, seq);
}
