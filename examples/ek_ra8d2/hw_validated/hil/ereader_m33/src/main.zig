//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) launcher + page-turn handoff orchestrator for ereader_m33.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_erm33_mailbox_addr: usize = 0x2210_0000;
const k_erm33_sdram_base: u32 = 0x6800_0000;
const k_erm33_sdram_end: u32 = 0x6C00_0000;
const k_erm33_fb_width: u32 = 256;
const k_erm33_fb_height: u32 = 64;
const k_erm33_fb_stride: u32 = 512;
const k_erm33_fb_format_rgb565: u32 = 2;

const k_erm33_magic: u32 = 0x4552_4D33;
const k_erm33_m33_sig: u32 = 0x3352_4452;
const k_erm33_status_running: u32 = 0;
const k_erm33_status_ok: u32 = 1;
const k_erm33_max_turns: u32 = 3;

const k_m85_sig_poll_budget: u32 = 10_000_000;
const k_m85_done_poll_budget: u32 = 200_000_000;
const k_heavy_work_iters: u32 = 256;
const k_banner_cap: usize = 96;
const k_ipc_wake_channel: u8 = 0;
const k_ra8_ipc_event_irq0: u32 = 1;
const k_ra8_ipc_irq_event_0: u8 = 0;
const k_ra8_ipc_elc_event_irq0: u16 = 91;
const k_ra8_isr_prio_default: u8 = 8;
const k_ra8_lpm_clock_hoco: u8 = 1;
const k_ra8_ok: c_int = 0;

const Erm33Mailbox = extern struct {
    magic: u32,
    m33_sig: u32,
    status: u32,
    fb_base: u32,
    fb_width: u32,
    fb_height: u32,
    fb_stride: u32,
    fb_format: u32,
    fb_crc: u32,
    glyph_count: u32,
    done: u32,
    turn_req: u32,
    turn_ack: u32,
    turn_done: u32,
};

const Ra8IpcConfig = extern struct {
    channel: u8,
    reset_fifo: bool,
    clear_status: bool,
    event_mask: u32,
};

const Ra8LpmConfig = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: u8 = 0,
    sscr_low_power: u8 = 0,
};

extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

extern fn ra8_log_init() void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;
inline fn ra8_sdramc_init() c_int {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
inline fn ra8_cpu1_release(entry: *const anyopaque, sp: *const anyopaque) c_int {
    const Abi = struct {
        extern fn ra8_cpu1_release(entry: *const anyopaque, sp: *const anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cpu1_release(entry, sp));
}
inline fn ra8_isr_init() c_int {
    const Abi = struct {
        extern fn ra8_isr_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_isr_init());
}
inline fn ra8_ipc_init(cfg: *const Ra8IpcConfig) c_int {
    const Abi = struct {
        extern fn ra8_ipc_init(cfg: *const Ra8IpcConfig) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_ipc_init(cfg));
}
extern fn ra8_ipc_attach_event_handler(channel: u8, event_id: u8, cb: *const fn (?*anyopaque, u8, u8) callconv(.c) void, ctx: ?*anyopaque) c_int;
extern fn ra8_isr_register(event: u16, handler: *const fn (?*anyopaque) callconv(.c) void, ctx: ?*anyopaque, prio: u8, out_slot: ?*u16) c_int;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_ipc_dispatch(channel: u8) void;
inline fn ra8_lpm_prcr_unlock() c_int {
    const Abi = struct {
        extern fn ra8_lpm_prcr_unlock() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_lpm_prcr_unlock());
}
inline fn ra8_lpm_init(cfg: *const Ra8LpmConfig) c_int {
    const Abi = struct {
        extern fn ra8_lpm_init(cfg: *const Ra8LpmConfig) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_lpm_init(cfg));
}
inline fn ra8_lpm_prcr_relock() c_int {
    const Abi = struct {
        extern fn ra8_lpm_prcr_relock() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_lpm_prcr_relock());
}
inline fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) c_int {
    const Abi = struct {
        extern fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_lpm_set_clock_stop(clock, stop));
}
const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_irq_globals: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    leds_initialized: u32 = 0,
    console_ready: bool = false,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(buf, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}

fn vcomInit() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = 115200 };
    var out = Ra8BoardBringupOut{};
    _ = ra8_board_bringup(&cfg, &out);
}

fn vcomEmit(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
    _ = ra8_board_uart_console_flush();
}

var s_m33_woke: bool = false;

fn bannerAppend(dst: []u8, off: *usize, src: []const u8) void {
    for (src) |c| {
        if (off.* >= dst.len - 1) break;
        dst[off.*] = c;
        off.* += 1;
    }
    dst[off.*] = 0;
}

fn bannerAppendHex(dst: []u8, off: *usize, value: u32) void {
    const digits = "0123456789ABCDEF";
    for (0..8) |i| {
        if (off.* >= dst.len - 1) break;
        const shift: u5 = @intCast((7 - i) * 4);
        dst[off.*] = digits[(value >> shift) & 0xF];
        off.* += 1;
    }
    dst[off.*] = 0;
}

fn bannerAppendU32(dst: []u8, off: *usize, value_in: u32) void {
    var tmp: [10]u8 = undefined;
    var count: usize = 0;
    var v = value_in;
    while (count < tmp.len) {
        tmp[count] = @intCast('0' + (v % 10));
        count += 1;
        v /= 10;
        if (v == 0) break;
    }
    for (0..count) |i| {
        if (off.* >= dst.len - 1) break;
        dst[off.*] = tmp[count - 1 - i];
        off.* += 1;
    }
    dst[off.*] = 0;
}

fn prepMailbox(mb: *volatile Erm33Mailbox) void {
    mb.magic = 0;
    mb.m33_sig = 0;
    mb.status = k_erm33_status_running;
    mb.fb_base = 0;
    mb.fb_width = 0;
    mb.fb_height = 0;
    mb.fb_stride = 0;
    mb.fb_format = 0;
    mb.fb_crc = 0;
    mb.glyph_count = 0;
    mb.done = 0;
    mb.turn_req = 0;
    mb.turn_ack = 0;
    mb.turn_done = 0;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.magic = k_erm33_magic;
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn waitForM33Sig(mb: *const volatile Erm33Mailbox) bool {
    var i: u32 = 0;
    while (i < k_m85_sig_poll_budget) : (i += 1) {
        if (mb.m33_sig == k_erm33_m33_sig) return true;
    }
    return false;
}

fn waitForDone(mb: *const volatile Erm33Mailbox) bool {
    var i: u32 = 0;
    while (i < k_m85_done_poll_budget) : (i += 1) {
        if (mb.done == 1) return true;
    }
    return false;
}

fn verifyPage(mb: *const volatile Erm33Mailbox) bool {
    if (mb.status != k_erm33_status_ok) return false;
    if (mb.fb_base < k_erm33_sdram_base or mb.fb_base >= k_erm33_sdram_end) return false;
    if (mb.fb_width != k_erm33_fb_width or mb.fb_height != k_erm33_fb_height) return false;
    if (mb.fb_stride != k_erm33_fb_stride or mb.fb_format != k_erm33_fb_format_rgb565) return false;
    return mb.glyph_count != 0 and mb.fb_crc != 0;
}

fn emitVerdict(crc: u32, pass: bool) void {
    var buf: [k_banner_cap]u8 = @splat(0);
    var off: usize = 0;
    bannerAppend(&buf, &off, "ereader_m33: rgb565 256x64 sdram crc=");
    bannerAppendHex(&buf, &off, crc);
    bannerAppend(&buf, &off, if (pass) " PASS" else " FAIL");
    ra8_log_emit_info("M85", @ptrCast(&buf));
    vcomEmit(buf[0..off]);
    vcomEmit("\r\n");
}

fn ipcWakeHandler(ctx: ?*anyopaque, channel: u8, event_id: u8) callconv(.c) void {
    _ = .{ ctx, channel, event_id };
    @as(*volatile bool, @ptrCast(&s_m33_woke)).* = true;
}

fn ipc0ReceiveIsr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    ra8_ipc_dispatch(k_ipc_wake_channel);
}

fn armIpcWake() bool {
    if (ra8_isr_init() != k_ra8_ok) return false;
    const cfg = Ra8IpcConfig{
        .channel = k_ipc_wake_channel,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = k_ra8_ipc_event_irq0,
    };
    if (ra8_ipc_init(&cfg) != k_ra8_ok) return false;
    if (ra8_ipc_attach_event_handler(k_ipc_wake_channel, k_ra8_ipc_irq_event_0, ipcWakeHandler, null) != k_ra8_ok) return false;
    if (ra8_isr_register(k_ra8_ipc_elc_event_irq0, ipc0ReceiveIsr, null, k_ra8_isr_prio_default, null) != k_ra8_ok) return false;
    ra8_isr_globals_enable();
    return true;
}

fn m85LpmConfigure() void {
    if (ra8_lpm_prcr_unlock() != k_ra8_ok) return;
    const cfg = Ra8LpmConfig{ .opa_bus_keep = true };
    _ = ra8_lpm_init(&cfg);
    _ = ra8_lpm_prcr_relock();
}

fn m85GateHoco(stop: bool) void {
    if (ra8_lpm_prcr_unlock() != k_ra8_ok) return;
    _ = ra8_lpm_set_clock_stop(k_ra8_lpm_clock_hoco, stop);
    _ = ra8_lpm_prcr_relock();
}

fn m85WaitTurn(mb: *const volatile Erm33Mailbox, turn: u32) bool {
    var i: u32 = 0;
    while (i < k_m85_done_poll_budget) : (i += 1) {
        if (mb.turn_req >= turn) return true;
        asm volatile ("wfi" ::: .{ .memory = true });
    }
    return false;
}

fn m85WaitTurnDone(mb: *const volatile Erm33Mailbox, turn: u32) bool {
    var i: u32 = 0;
    while (i < k_m85_done_poll_budget) : (i += 1) {
        if (mb.turn_done >= turn) return true;
    }
    return false;
}

fn runHandoffCycle(mb: *volatile Erm33Mailbox) bool {
    var turn: u32 = 1;
    while (turn <= k_erm33_max_turns) : (turn += 1) {
        m85GateHoco(true);
        const woke = m85WaitTurn(mb, turn);
        m85GateHoco(false);
        if (!woke) {
            ra8_log_emit_info_val("M85", "page-turn wake timed out at turn", turn);
            return false;
        }
        var acc: u32 = turn;
        var i: u32 = 0;
        while (i < k_heavy_work_iters) : (i += 1) acc +%= i;
        mb.turn_ack = turn;
        asm volatile ("dsb" ::: .{ .memory = true });
        ra8_log_emit_info_val("M85", "woke from low-power for page turn", turn);
        ra8_log_emit_info_val("M85", "M85 heavy next-page work result", acc);
    }
    return true;
}

fn runModeSwitch(mb: *volatile Erm33Mailbox) void {
    ra8_log_emit_info("M85", "entering RA8FW-250 mode-switch cycle; M33 holds the page + polls touch");
    const cycled = runHandoffCycle(mb);
    const done_ok = if (cycled) m85WaitTurnDone(mb, k_erm33_max_turns) else false;
    const verdict = done_ok and mb.fb_crc != 0;
    var buf: [k_banner_cap]u8 = @splat(0);
    var off: usize = 0;
    bannerAppend(&buf, &off, "ereader_m33: handoff turns=");
    bannerAppendU32(&buf, &off, mb.turn_done);
    bannerAppend(&buf, &off, " crc=");
    bannerAppendHex(&buf, &off, mb.fb_crc);
    bannerAppend(&buf, &off, if (verdict) " PARKED" else " FAIL");
    ra8_log_emit_info("M85", @ptrCast(&buf));
    vcomEmit(buf[0..off]);
    vcomEmit("\r\n");
}

fn parkLowPower() noreturn {
    ra8_log_emit_info("M85", "M85 parked in low-power WFI; M33 holds the page");
    m85GateHoco(true);
    while (true) asm volatile ("wfi");
}

fn parkForever() noreturn {
    while (true) asm volatile ("nop");
}

pub fn main() void {
    ra8_log_init();
    vcomInit();
    ra8_log_emit_info("M85", "==== RA8D2 ereader_m33 demo (RA8FW-250 M85-park / M33-hold) ====");
    ra8_log_emit_info("M85", "Cortex-M85 primary core online");
    ra8_log_emit_info("M85", "M33 renders a held page into external SDRAM (0x68000000)");
    const mb: *volatile Erm33Mailbox = @ptrFromInt(k_erm33_mailbox_addr);
    prepMailbox(mb);
    if (armIpcWake()) {
        ra8_log_emit_info("M85", "IPC0 receive IRQ armed -- M85 can WFI-wake on a page turn");
    } else {
        ra8_log_emit_info("M85", "IPC wake arm failed -- page-turn WFI falls back to bounded poll");
    }
    m85LpmConfigure();
    if (ra8_sdramc_init() != k_ra8_ok) {
        ra8_log_emit_info("M85", "sdramc_init FAILED -- halting");
        parkForever();
    }
    ra8_log_emit_info("M85", "releasing Cortex-M33 secondary core ...");
    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", @bitCast(err));
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        parkForever();
    }
    if (waitForM33Sig(mb)) {
        ra8_log_emit_info("M85", "M33 reader is alive");
    } else {
        ra8_log_emit_info("M85", "M33 signature not seen -- did it boot?");
    }
    ra8_log_emit_info("M85", "M85 idle; waiting for the M33 to render the held page ...");
    if (!waitForDone(mb)) {
        ra8_log_emit_info("M85", "M33 done flag not seen -- timed out");
        vcomEmit("ereader_m33: FAIL timeout\r\n");
        parkForever();
    }
    asm volatile ("dmb" ::: .{ .memory = true });
    ra8_log_emit_info_val("M85", "M33 published fb_base", mb.fb_base);
    ra8_log_emit_info_val("M85", "M33 held-page glyphs", mb.glyph_count);
    ra8_log_emit_info_val("M85", "M33 held-page pixels CRC32 (decimal)", mb.fb_crc);
    emitVerdict(mb.fb_crc, verifyPage(mb));
    runModeSwitch(mb);
    parkLowPower();
}
