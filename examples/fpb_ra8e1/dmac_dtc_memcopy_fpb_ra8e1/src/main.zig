//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 DMAC0 + DTC memory-to-memory transfer verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const word_count: usize = 64;
const elc_swevt0: u16 = 0x0CC;
const dtc_isr_prio: u8 = 3;

const dmac0_mmio = hal.mmio.FixedMmio(hal.regs.dmac.ra8_dmac0_base_addr){};
const dma_mmio = hal.mmio.FixedMmio(hal.regs.dmac.ra8_dma_base_addr){};

// RDmacChannelRegs offsets (RA8E1 HUM Ch. 16 / hal.regs.dmac.RDmacChannelRegs).
const off_dmsar: usize = 0x00;
const off_dmdar: usize = 0x04;
const off_dmcra: usize = 0x08;
const off_dmcrb: usize = 0x0C;
const off_dmtmd: usize = 0x10;
const off_dmint: usize = 0x13;
const off_dmamd: usize = 0x14;
const off_dmcnt: usize = 0x1C;
const off_dmast: usize = 0x00;

// Normal mode (MD=0), 32-bit word (SZ=2), software request (DCTG=0).
const dmtmd_normal_word_sw: u16 = 2 << 8;
// Source increment (SM=2 -> bits[15:14]), destination increment (DM=2 -> bits[7:6]).
const dmamd_src_inc_dst_inc: u16 = (2 << 14) | (2 << 6);

var dma_src: [word_count]u32 align(16) = @splat(0);
var dma_dst: [word_count]u32 align(16) = @splat(0);

var dtc_src: [word_count]u32 align(16) = @splat(0);
var dtc_dst: [word_count]u32 align(16) = @splat(0);
var dtc_vt: [hal.dtc.vector_entries]u32 align(1024) = @splat(0);
var dtc_ti: hal.dtc.TiSlot = .{ .ti = .{} };
var dtc_slot: u16 = 0;
var dtc_done: u8 = 0;

export var g_dmac_dtc_pass: u32 = 0;
export var g_dmac_dtc_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_dmac_dtc_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

fn dtcDoneCb(_: ?*anyopaque, _: u16) void {
    const p: *volatile u8 = &dtc_done;
    p.* = 1;
}

fn swevtIsr(_: ?*anyopaque) void {
    hal.dtc.ra8_dtc_dispatch();
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL bringup\r\n");

    for (0..word_count) |i| {
        const w: u32 = @intCast(i);
        dma_src[i] = 0xA500_0000 | (w *% 0x0101_0101);
        dma_dst[i] = 0;
        dtc_src[i] = 0x5A00_0000 | ((w ^ 0x3F) *% 0x0001_0001);
        dtc_dst[i] = 0;
    }

    // 1. DMAC0 software-triggered word copy
    if (hal.abi.ra8_dma_init() != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dma_init\r\n");
    dmac0_mmio.write8(off_dmcnt, 0);
    dmac0_mmio.write32(off_dmsar, @intCast(@intFromPtr(&dma_src)));
    dmac0_mmio.write32(off_dmdar, @intCast(@intFromPtr(&dma_dst)));
    dmac0_mmio.write32(off_dmcra, word_count);
    dmac0_mmio.write32(off_dmcrb, 0);
    dmac0_mmio.write16(off_dmtmd, dmtmd_normal_word_sw);
    dmac0_mmio.write8(off_dmint, 0);
    dmac0_mmio.write16(off_dmamd, dmamd_src_inc_dst_inc);
    dma_mmio.write8(off_dmast, 1);
    dmac0_mmio.write8(off_dmcnt, 1);

    var step: usize = 0;
    while (step < word_count) : (step += 1) {
        if (hal.abi.ra8_dmac_software_trigger(0) != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dmac_trig\r\n");
        if (hal.abi.ra8_dmac_wait_idle(0, 100_000) != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dmac_wait\r\n");
    }
    dmac0_mmio.write8(off_dmcnt, 0);

    for (0..word_count) |i| {
        if (dma_dst[i] != dma_src[i]) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dmac_verify\r\n");
    }

    // 2. DTC descriptor + ELC software-event activation copy
    if (hal.isr.init() != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL isr_init\r\n");
    if (hal.sys.elc.ra8_elc_init() != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL elc_init\r\n");
    if (hal.dtc.ra8_dtc_init(&dtc_vt) != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dtc_init\r\n");
    if (hal.dtc.ra8_dtc_attach_handler(&dtcDoneCb, null) != ok) {
        failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dtc_attach\r\n");
    }
    if (hal.isr.register(elc_swevt0, &swevtIsr, null, dtc_isr_prio, &dtc_slot) != ok) {
        failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dtc_isr\r\n");
    }
    if (dtc_slot >= hal.dtc.vector_entries) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dtc_slot\r\n");

    const xfer: hal.dtc.Cfg = .{
        .src = &dtc_src,
        .dst = &dtc_dst,
        .src_mode = hal.dtc.addr_inc,
        .dst_mode = hal.dtc.addr_inc,
        .unit = hal.dtc.unit_word,
        .mode = hal.dtc.mode_block,
        .unit_count = word_count,
        .block_count = 1,
    };
    if (hal.dtc.ra8_dtc_bind_activation(dtc_slot, &xfer, &dtc_ti) != ok) {
        failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dtc_bind\r\n");
    }
    dtc_vt[dtc_slot] = @intCast(@intFromPtr(&dtc_ti.ti));
    if (hal.dtc.ra8_dtc_enable() != ok) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dtc_en\r\n");

    hal.isr.enableGlobals();
    if (hal.sys.elc.ra8_elc_software_trigger(0) != ok) {
        failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL elc_trig\r\n");
    }

    var wait: u32 = 0;
    while (wait < 100) : (wait += 1) {
        if (@as(*const volatile u8, &dtc_done).* != 0) break;
        core.time.delayMs(1);
    }
    for (0..word_count) |i| {
        if (dtc_dst[i] != dtc_src[i]) failHalt("dmac_dtc_memcopy_fpb_ra8e1: FAIL dtc_verify\r\n");
    }

    const pp: *volatile u32 = &g_dmac_dtc_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("dmac_dtc_memcopy_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
