//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85 primary core) launcher for the M33 blink template.
//! [Ring 1 / app] {World: S}

const k_ra8_ok: u16 = 0;
const k_blink_m33_hil_baud: u32 = 115200;
const s_blink_m33_pass_banner = "blink_m33: m33 released PASS\r\n";

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: ?[*:0]const u8, msg: ?[*:0]const u8) callconv(.c) void;
extern fn ra8_log_emit_info_val(tag: ?[*:0]const u8, label: ?[*:0]const u8, val: u32) callconv(.c) void;
inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_cpu1_release(vtor_addr: ?*const u32, sp_addr: ?*const u32) callconv(.c) u16;

fn consoleInit() bool {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_blink_m33_hil_baud };
    var out = Ra8BoardBringupOut{};
    return ra8_board_bringup(&cfg, &out) == k_ra8_ok;
}

fn emitPass() void {
    _ = ra8_board_uart_console_write(s_blink_m33_pass_banner.ptr, s_blink_m33_pass_banner.len);
    _ = ra8_board_uart_console_flush();
}

fn parkForever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

fn idleForever() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    ra8_log_init();
    ra8_log_emit_info("M85", "==== RA8D2 dual-core blink template ====");
    ra8_log_emit_info("M85", "Cortex-M85 primary core online");

    if (!consoleInit()) {
        ra8_log_emit_info("M85", "VCOM console init failed -- HIL banner unavailable");
    }

    ra8_log_emit_info("M85", "releasing Cortex-M33 secondary core ...");

    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        parkForever();
    }

    ra8_log_emit_info("M85", "M33 released -- it now blinks LED1 (BLUE, P600)");
    emitPass();
    ra8_log_emit_info("M85", "M85 entering WFI idle -- low-power co-processor model");
    idleForever();
}
