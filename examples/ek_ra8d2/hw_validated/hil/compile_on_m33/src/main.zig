//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) launcher + verifier for compile_on_m33.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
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
const k_ra8_ok: u16 = core.err.ok;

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

extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

extern fn ra8_ipc_dispatch(channel: u8) callconv(.c) void;
extern fn book_validate(base: *const anyopaque, size: usize) callconv(.c) u16;

fn vcomInit() void {
    const cfg: board.bringup.Cfg = .{ .console_baud = 115200 };
    var out: board.bringup.Rates = .{};
    _ = board.bringup.run(&cfg, &out);
}

fn vcomEmit(msg: []const u8) void {
    _ = board.console.write(msg);
    _ = board.console.flush();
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
    if (hal.isr.init() != k_ra8_ok) return false;
    const cfg: hal.ipc.Config = .{
        .channel = k_ipc_wake_channel,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = k_ra8_ipc_event_irq0,
    };
    if (hal.abi.ra8_ipc_init(&cfg) != k_ra8_ok) return false;
    if (hal.abi.ra8_ipc_attach_event_handler(k_ipc_wake_channel, k_ra8_ipc_irq_event_0, &ipcWakeHandler, null) != k_ra8_ok) return false;
    if (hal.isr.register(k_ra8_ipc_elc_event_irq0, &ipc0ReceiveIsr, null, k_ra8_isr_prio_default, null) != k_ra8_ok) return false;
    hal.isr.enableGlobals();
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
    core.log.init();
    vcomInit();
    core.log.emitInfo("M85", "==== RA8D2 compile_on_m33 demo (#149b emitter offload) ====");
    core.log.emitInfo("M85", "Cortex-M85 primary core online");
    core.log.emitInfo("M85", "shared mailbox + output blob in SRAM at 0x22100000");

    const mb: *volatile Com33Mailbox = @ptrFromInt(k_ra8_board_shared_ram_base);
    prepMailbox(mb);
    if (!armIpcWake()) {
        core.log.emitInfo("M85", "IPC wake arm failed -- falling back to bounded poll");
    } else {
        core.log.emitInfo("M85", "IPC0 receive IRQ armed -- M85 will WFI-idle for the M33");
    }
    if (hal.abi.ra8_sdramc_init() != k_ra8_ok) {
        core.log.emitInfo("M85", "sdramc_init FAILED -- halting");
        asm volatile ("bkpt #0");
        parkForever();
    }
    core.log.emitInfo("M85", "releasing Cortex-M33 to run the RABOOK1 emitter ...");
    const err = hal.abi.ra8_cpu1_release(@constCast(&g_ra8_ls_cpu1_mram_start), @constCast(&g_ra8_ls_cpu1_stack_top));
    core.log.emitInfoVal("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        core.log.emitInfo("M85", "release FAILED -- halting");
        parkForever();
    }
    if (waitForM33Sig(mb)) {
        core.log.emitInfo("M85", "M33 emitter is alive");
    } else {
        core.log.emitInfo("M85", "M33 signature not seen -- did it boot?");
    }
    core.log.emitInfo("M85", "M85 yielding -- M33 is compiling the book ...");
    if (!waitForDone(mb)) {
        core.log.emitInfo("M85", "M33 done flag not seen -- timed out");
        vcomEmit("compile_on_m33: FAIL timeout\r\n");
        parkForever();
    }
    asm volatile ("dmb" ::: .{ .memory = true });
    core.log.emitInfoVal("M85", "M33 reported blob length (bytes)", mb.blob_len);
    if (verifyBlob(mb)) {
        core.log.emitInfoVal("M85", "book_validate OK; chapters in blob", mb.chapter_count);
        core.log.emitInfo("M85", "compile_on_m33 PASS");
        vcomEmit("compile_on_m33: PASS\r\n");
        parkForever();
    }
    core.log.emitInfoVal("M85", "compile_on_m33 FAIL -- status", mb.status);
    vcomEmit("compile_on_m33: FAIL\r\n");
    asm volatile ("bkpt #0");
    parkForever();
}
