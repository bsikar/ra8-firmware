//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) launcher + verifier for compile_on_m33.

const std = @import("std");
const parity = @import("parity_fixture.zig");

pub const panic = std.debug.no_panic;

const k_ra8_board_shared_ram_base: usize = 0x2210_0000;
const k_com33_epub_addr: usize = k_ra8_board_shared_ram_base + 0x100;
const k_com33_blob_addr: usize = k_ra8_board_shared_ram_base + 0x8100;
const k_com33_blob_cap: u32 = 8192;

const k_com33_magic: u32 = 0x434F_4D33;
const k_com33_req_magic: u32 = 0x5245_5130;
const k_com33_m33_sig: u32 = 0x4D33_C0DE;
const k_com33_status_running: u32 = 0;
const k_com33_status_ok: u32 = 1;

const k_m85_sig_poll_budget: u32 = 10_000_000;
const k_m85_done_poll_budget: u32 = 50_000_000;
const k_ipc_wake_channel: u8 = 0;
const k_ra8_ipc_event_irq0: u32 = 1;
const k_ra8_ipc_irq_event_0: u8 = 0;
const k_ra8_ipc_elc_event_irq0: u16 = 91;
const k_ra8_isr_prio_default: u8 = 8;
const k_ra8_ok: c_int = 0;

const Com33Mailbox = extern struct {
    magic: u32,
    req_magic: u32,
    epub_base: u32,
    epub_len: u32,
    out_base: u32,
    out_cap: u32,
    m33_sig: u32,
    status: u32,
    blob_base: u32,
    blob_len: u32,
    blob_crc: u32,
    chapter_count: u32,
    done: u32,
};

const BookHeader = extern struct {
    magic: [8]u8,
    format_version: u32,
    total_size: u32,
    flags: u32,
    title_off: u32,
    author_off: u32,
    language_off: u32,
    identifier_off: u32,
    cover_image_index: u32,
    chapter_count: u32,
    chapter_off: u32,
    node_count: u32,
    node_off: u32,
    attr_count: u32,
    attr_off: u32,
    stylesheet_count: u32,
    stylesheet_off: u32,
    image_count: u32,
    image_off: u32,
    string_off: u32,
    string_size: u32,
    image_pool_off: u32,
    image_pool_size: u32,
    crc32_val: u32,
};

const Ra8IpcConfig = extern struct {
    channel: u8,
    reset_fifo: bool,
    clear_status: bool,
    event_mask: u32,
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
inline fn book_validate(base: *const anyopaque, size: usize) c_int {
    const Abi = struct {
        extern fn book_validate(base: *const anyopaque, size: usize) callconv(.c) u16;
    };
    return @intCast(Abi.book_validate(base, size));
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

fn prepMailbox(mb: *volatile Com33Mailbox) void {
    mb.magic = 0;
    mb.req_magic = 0;
    mb.m33_sig = 0;
    mb.status = k_com33_status_running;
    mb.blob_base = 0;
    mb.blob_len = 0;
    mb.blob_crc = 0;
    mb.chapter_count = 0;
    mb.done = 0;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.magic = k_com33_magic;
    const dst: [*]u8 = @ptrFromInt(k_com33_epub_addr);
    @memcpy(dst[0..parity.s_m33_parity_epub.len], &parity.s_m33_parity_epub);
    mb.epub_base = @intCast(k_com33_epub_addr);
    mb.epub_len = parity.s_m33_parity_epub.len;
    mb.out_base = @intCast(k_com33_blob_addr);
    mb.out_cap = k_com33_blob_cap;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.req_magic = k_com33_req_magic;
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn waitForM33Sig(mb: *const volatile Com33Mailbox) bool {
    var i: u32 = 0;
    while (i < k_m85_sig_poll_budget) : (i += 1) {
        if (mb.m33_sig == k_com33_m33_sig) return true;
    }
    return false;
}

fn waitForDone(mb: *const volatile Com33Mailbox) bool {
    var i: u32 = 0;
    while (i < k_m85_done_poll_budget) : (i += 1) {
        if (mb.done == 1) return true;
        asm volatile ("wfi" ::: .{ .memory = true });
    }
    return false;
}

fn verifyBlob(mb: *const volatile Com33Mailbox) bool {
    if (mb.status != k_com33_status_ok) return false;
    if (mb.blob_base != k_com33_blob_addr) return false;
    const len = mb.blob_len;
    if (len == 0 or len > k_com33_blob_cap) return false;
    const base_ptr: [*]const u8 = @ptrFromInt(mb.blob_base);
    if (book_validate(base_ptr, len) != k_ra8_ok) return false;
    const hdr: *const BookHeader = @ptrCast(@alignCast(base_ptr));
    if (hdr.crc32_val != mb.blob_crc or hdr.chapter_count != mb.chapter_count) return false;
    if (len != parity.s_m33_parity_golden.len) return false;
    return std.mem.eql(u8, base_ptr[0..len], &parity.s_m33_parity_golden);
}

fn parkForever() noreturn {
    while (true) asm volatile ("nop");
}

pub fn main() void {
    ra8_log_init();
    vcomInit();
    ra8_log_emit_info("M85", "==== RA8D2 compile_on_m33 demo (#149b emitter offload) ====");
    ra8_log_emit_info("M85", "Cortex-M85 primary core online");
    ra8_log_emit_info("M85", "shared mailbox + output blob in SRAM at 0x22100000");

    const mb: *volatile Com33Mailbox = @ptrFromInt(k_ra8_board_shared_ram_base);
    prepMailbox(mb);
    if (!armIpcWake()) {
        ra8_log_emit_info("M85", "IPC wake arm failed -- falling back to bounded poll");
    } else {
        ra8_log_emit_info("M85", "IPC0 receive IRQ armed -- M85 will WFI-idle for the M33");
    }
    if (ra8_sdramc_init() != k_ra8_ok) {
        ra8_log_emit_info("M85", "sdramc_init FAILED -- halting");
        asm volatile ("bkpt #0");
        parkForever();
    }
    ra8_log_emit_info("M85", "releasing Cortex-M33 to run the RABOOK1 emitter ...");
    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", @bitCast(err));
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        parkForever();
    }
    if (waitForM33Sig(mb)) {
        ra8_log_emit_info("M85", "M33 emitter is alive");
    } else {
        ra8_log_emit_info("M85", "M33 signature not seen -- did it boot?");
    }
    ra8_log_emit_info("M85", "M85 yielding -- M33 is compiling the book ...");
    if (!waitForDone(mb)) {
        ra8_log_emit_info("M85", "M33 done flag not seen -- timed out");
        vcomEmit("compile_on_m33: FAIL timeout\r\n");
        parkForever();
    }
    asm volatile ("dmb" ::: .{ .memory = true });
    ra8_log_emit_info_val("M85", "M33 reported blob length (bytes)", mb.blob_len);
    if (verifyBlob(mb)) {
        ra8_log_emit_info_val("M85", "book_validate OK; chapters in blob", mb.chapter_count);
        ra8_log_emit_info("M85", "compile_on_m33 PASS");
        vcomEmit("compile_on_m33: PASS\r\n");
        parkForever();
    }
    ra8_log_emit_info_val("M85", "compile_on_m33 FAIL -- status", mb.status);
    vcomEmit("compile_on_m33: FAIL\r\n");
    asm volatile ("bkpt #0");
    parkForever();
}
