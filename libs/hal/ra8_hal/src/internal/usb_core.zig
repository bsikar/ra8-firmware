//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared USB controller primitives: register selection,
//! CFIFO window switching and 8/16/32-bit byte movers, PIPEBUF/PIPECFG
//! packing, PID control, and bounded FRDY polling.

pub const speed_fs: u8 = 0;
pub const speed_hs: u8 = 1;

const mstp_usbfs: u16 = (1 << 8) | 11;
pub const mstp_usbhs: u16 = (1 << 8) | 12;

pub const ok: u16 = 0;
pub const err_hw_timeout: u16 = 0x203;

pub const usb_fs_base: usize = 0x4025_0000;
pub const usb_hs_base: usize = 0x4035_1000;

pub const off_syscfg: usize = 0x000;
pub const off_buswait: usize = 0x002;
pub const off_syssts0: usize = 0x004;
pub const off_pllsta: usize = 0x006;
pub const off_dvstctr0: usize = 0x008;
const off_cfifo: usize = 0x014;
const off_cfifoh: usize = 0x016;
const off_cfifohh: usize = 0x017;
pub const off_d0fifo: usize = 0x018;
pub const off_d1fifo: usize = 0x01C;
pub const off_cfifosel: usize = 0x020;
pub const off_cfifoctr: usize = 0x022;
pub const off_d0fifosel: usize = 0x028;
pub const off_d0fifoctr: usize = 0x02A;
pub const off_d1fifosel: usize = 0x02C;
pub const off_d1fifoctr: usize = 0x02E;
pub const off_intenb0: usize = 0x030;
pub const off_intenb1: usize = 0x032;
pub const off_brdyenb: usize = 0x036;
pub const off_nrdyenb: usize = 0x038;
pub const off_bempenb: usize = 0x03A;
pub const off_physet: usize = 0x03E;
pub const off_intsts0: usize = 0x040;
pub const off_intsts1: usize = 0x042;
pub const off_brdysts: usize = 0x046;
pub const off_nrdysts: usize = 0x048;
pub const off_bempsts: usize = 0x04A;
pub const off_usbaddr: usize = 0x050;
pub const off_usbreq: usize = 0x054;
pub const off_usbval: usize = 0x056;
pub const off_usbindx: usize = 0x058;
pub const off_usbleng: usize = 0x05A;
pub const off_dcpcfg: usize = 0x05C;
pub const off_dcpmaxp: usize = 0x05E;
pub const off_dcpctr: usize = 0x060;
pub const off_pipesel: usize = 0x064;
pub const off_pipecfg: usize = 0x068;
pub const off_pipebuf: usize = 0x06A;
pub const off_pipemaxp: usize = 0x06C;
pub const off_pipeperi: usize = 0x06E;
pub const off_pipectr: usize = 0x070;
pub const off_lpsts: usize = 0x102;

pub const pipectr_count: usize = 9;
pub const max_pipe_num: u8 = 9;
pub const max_ep_addr: u8 = 15;
pub const max_address: u8 = 127;
pub const dcp_max_packet: u16 = 64;
pub const pipe_max_packet: u16 = 1024;

pub const ep_dir_out: u8 = 0;
pub const ep_dir_in: u8 = 1;
pub const ep_type_bulk: u8 = 0;
pub const ep_type_intr: u8 = 1;
pub const ep_type_iso: u8 = 2;

pub const pid_nak: u16 = 0;
pub const pid_buf: u16 = 1;
pub const pid_stall: u16 = 2;
pub const pid_mask: u16 = 3;

pub const fifosel_curpipe: u16 = 0x000F;
const fifosel_isel: u16 = 0x0020;
pub const fifosel_mbw_8: u16 = 0x0000;
pub const fifosel_mbw_16: u16 = 0x0400;
const fifosel_mbw_32: u16 = 0x0800;
pub const fifosel_mbw_msk: u16 = 0x0C00;
pub const fifosel_dreqe: u16 = 1 << 12;
pub const fifosel_dclrm: u16 = 1 << 13;
pub const fifosel_rew: u16 = 1 << 14;
pub const fifosel_rcnt: u16 = 1 << 15;

pub const fifoctr_dtln: u16 = 0x0FFF;
pub const fifoctr_frdy: u16 = 0x2000;
pub const fifoctr_bclr: u16 = 0x4000;
pub const fifoctr_bval: u16 = 0x8000;

pub const pipecfg_epnum_mask: u16 = 0x000F;
pub const pipecfg_dir_in: u16 = 0x0010;
pub const pipecfg_shtnak: u16 = 0x0080;
pub const pipecfg_dblb: u16 = 0x0200;
pub const pipecfg_type_bulk: u16 = 0x4000;
pub const pipecfg_type_intr: u16 = 0x8000;
pub const pipecfg_type_iso: u16 = 0xC000;

pub const pipebuf_bufnmb_mask: u16 = 0x00FF;
pub const pipebuf_bufsize_shift: u4 = 10;
pub const pipebuf_block_bytes: u32 = 64;
/// USBHS total FIFO RAM is 8 KB = 128 x 64-byte blocks (blocks 0..7 reserved for DCP).
pub const usbhs_fifo_total_blocks: u16 = 128;
pub const usbhs_fifo_first_pipe_block: u16 = 8;

pub const frdy_poll_limit: u32 = 10_000_000;
pub const fifosel_settle_limit: u32 = 1000;

pub fn mstpId(speed: u8) u16 {
    return if (speed == speed_hs) mstp_usbhs else mstp_usbfs;
}

pub fn selectCfifo(io: anytype, is_hs: bool, pipe_num: u16, is_in_dir: bool) void {
    var sel: u16 = pipe_num & fifosel_curpipe;
    sel |= if (is_hs) fifosel_mbw_32 else fifosel_mbw_16;
    if (is_in_dir) sel |= fifosel_isel;
    io.write16(off_cfifosel, sel);

    const key = sel & (fifosel_curpipe | fifosel_isel);
    var i: u32 = 0;
    while (i < fifosel_settle_limit) : (i += 1) {
        const now = io.read16(off_cfifosel) & (fifosel_curpipe | fifosel_isel);
        if (now == key) return;
    }
}

pub fn waitFrdy(io: anytype) u16 {
    var i: u32 = 0;
    while (i < frdy_poll_limit) : (i += 1) {
        const frdy = (io.read16(off_cfifoctr) & fifoctr_frdy) != 0;
        if (io.evalFrdy(i, frdy)) return ok;
    }
    return err_hw_timeout;
}

/// Dynamic USBHS 8 KB (128-block) FIFO allocator (`RA8FW-2472`).
/// Guarantees total allocated blocks across active pipes never exceed 128 (blocks 8..127).
pub const FifoAllocator = struct {
    used_mask: u128 = (@as(u128, 1) << usbhs_fifo_first_pipe_block) - 1, // blocks 0..7 reserved

    pub fn alloc(self: *FifoAllocator, block_count: u16) error{ InvalidArg, FifoOverflow }!u16 {
        if (block_count == 0 or block_count > (usbhs_fifo_total_blocks - usbhs_fifo_first_pipe_block)) {
            return error.InvalidArg;
        }
        var start: u16 = usbhs_fifo_first_pipe_block;
        while (start + block_count <= usbhs_fifo_total_blocks) : (start += 1) {
            var free_run = true;
            var k: u16 = 0;
            while (k < block_count) : (k += 1) {
                const bit: u7 = @intCast(start + k);
                if (((self.used_mask >> bit) & 1) != 0) {
                    free_run = false;
                    start += k;
                    break;
                }
            }
            if (free_run) {
                var j: u16 = 0;
                while (j < block_count) : (j += 1) {
                    const bit: u7 = @intCast(start + j);
                    self.used_mask |= (@as(u128, 1) << bit);
                }
                return start;
            }
        }
        return error.FifoOverflow;
    }

    pub fn free(self: *FifoAllocator, start_block: u16, block_count: u16) void {
        if (start_block < usbhs_fifo_first_pipe_block) return;
        var j: u16 = 0;
        while (j < block_count and (start_block + j) < usbhs_fifo_total_blocks) : (j += 1) {
            const bit: u7 = @intCast(start_block + j);
            self.used_mask &= ~(@as(u128, 1) << bit);
        }
    }

    pub fn allocatedBlocks(self: *const FifoAllocator) u16 {
        return @intCast(@popCount(self.used_mask));
    }

    pub fn pipebufWordAlloc(self: *FifoAllocator, max_packet: u16, double_buffer: bool) error{ InvalidArg, FifoOverflow }!u16 {
        const mps_blocks: u16 = @intCast(@max(@as(u32, 1), (@as(u32, max_packet) + (pipebuf_block_bytes - 1)) / pipebuf_block_bytes));
        const desired: u16 = if (double_buffer) mps_blocks * 2 else mps_blocks;
        const start = try self.alloc(desired);
        const bufsize_field: u16 = desired - 1;
        return (bufsize_field << pipebuf_bufsize_shift) | (start & pipebuf_bufnmb_mask);
    }
};

/// Bounded static PIPEBUF calculation (`RA8FW-2472`). Keeps existing pipe 1..7
/// encodings identical, and prevents 8 KB (128-block) FIFO overflow on high pipe
/// numbers (>= 8) by downgrading to single-buffered or clamping `BUFNMB + BUFSIZE <= 128`.
pub fn pipebufWord(pipe_num: u8, max_packet: u16) u16 {
    const mps_blocks: u16 = @intCast(@max(@as(u32, 1), (@as(u32, max_packet) + (pipebuf_block_bytes - 1)) / pipebuf_block_bytes));
    const idx: u16 = if (pipe_num > 0) pipe_num - 1 else 0;
    var blocks_per_pipe: u16 = mps_blocks *% 2;
    var bufnmb_field: u16 = usbhs_fifo_first_pipe_block +% (idx *% blocks_per_pipe);
    if (@as(u32, bufnmb_field) + @as(u32, blocks_per_pipe) > usbhs_fifo_total_blocks) {
        // Downgrade to single-buffered and place within the 128-block USBHS FIFO window.
        blocks_per_pipe = @min(mps_blocks, usbhs_fifo_total_blocks - usbhs_fifo_first_pipe_block);
        const max_start = usbhs_fifo_total_blocks - blocks_per_pipe;
        const raw_start = usbhs_fifo_first_pipe_block + (idx * blocks_per_pipe);
        bufnmb_field = @min(raw_start, max_start);
    }
    const bufsize_field: u16 = blocks_per_pipe -% 1;
    return (bufsize_field << pipebuf_bufsize_shift) | (bufnmb_field & pipebuf_bufnmb_mask);
}

/// USBHS / USBFS DMA FIFO channel selector (`D0FIFO` / `D1FIFO`, `RA8FW-2472`).
pub const DmaFifoPort = enum(u8) {
    d0 = 0,
    d1 = 1,

    pub fn selOff(self: DmaFifoPort) usize {
        return if (self == .d0) off_d0fifosel else off_d1fifosel;
    }
    pub fn ctrOff(self: DmaFifoPort) usize {
        return if (self == .d0) off_d0fifoctr else off_d1fifoctr;
    }
    pub fn dataOff(self: DmaFifoPort) usize {
        return if (self == .d0) off_d0fifo else off_d1fifo;
    }
};

/// Select and arm `D0FIFO` or `D1FIFO` for DMAC/DTC hardware transfers (`RA8FW-2472`).
pub fn configureDmaFifo(io: anytype, port: DmaFifoPort, is_hs: bool, pipe_num: u8, auto_clear: bool) u16 {
    if (pipe_num == 0 or pipe_num > max_pipe_num) return err_hw_timeout;
    const sel_off = port.selOff();
    var sel: u16 = (@as(u16, pipe_num) & fifosel_curpipe) | fifosel_dreqe;
    sel |= if (is_hs) fifosel_mbw_32 else fifosel_mbw_16;
    if (auto_clear) sel |= fifosel_dclrm;
    io.write16(sel_off, sel);

    var i: u32 = 0;
    while (i < fifosel_settle_limit) : (i += 1) {
        if ((io.read16(sel_off) & fifosel_curpipe) == (@as(u16, pipe_num) & fifosel_curpipe)) return ok;
    }
    return err_hw_timeout;
}

/// Disable DREQE and detach `D0FIFO` or `D1FIFO` after DMA transfer completion.
pub fn disableDmaFifo(io: anytype, port: DmaFifoPort) void {
    io.write16(port.selOff(), 0);
}

pub fn pipecfgWord(ep_addr: u8, dir: u8, ep_type: u8, dblb_in: bool) u16 {
    var cfg: u16 = @as(u16, ep_addr) & pipecfg_epnum_mask;
    if (dir == ep_dir_in) {
        cfg |= pipecfg_dir_in;
    }
    if (ep_type == ep_type_bulk) {
        cfg |= pipecfg_type_bulk | pipecfg_shtnak;
        if (dir == ep_dir_out) {
            cfg |= pipecfg_dblb;
        }
        if (dblb_in and dir == ep_dir_in) {
            cfg |= pipecfg_dblb;
        }
    } else if (ep_type == ep_type_intr) {
        cfg |= pipecfg_type_intr;
    } else {
        cfg |= pipecfg_type_iso;
    }
    return cfg;
}

pub fn pipeQuiesce(io: anytype, pipe_num: u8) void {
    const pipe_bit: u16 = @as(u16, 1) << @intCast(pipe_num & 0xF);
    io.write16(off_brdyenb, io.read16(off_brdyenb) & ~pipe_bit);
    io.write16(off_nrdyenb, io.read16(off_nrdyenb) & ~pipe_bit);
    io.write16(off_bempenb, io.read16(off_bempenb) & ~pipe_bit);
    const idx = @as(usize, pipe_num - 1) * 2;
    io.rmw16(off_pipectr + idx, pid_nak, pid_mask);
}

fn fifoWriteHsHead(io: anytype, data: []const u8) void {
    const quads = data.len >> 2;
    var i: usize = 0;
    while (i < quads) : (i += 1) {
        const word: u32 =
            @as(u32, data[4 * i + 0]) |
            (@as(u32, data[4 * i + 1]) << 8) |
            (@as(u32, data[4 * i + 2]) << 16) |
            (@as(u32, data[4 * i + 3]) << 24);
        io.write32(off_cfifo, word);
    }
}

fn fifoWriteHsTail(io: anytype, data: []const u8) void {
    const tail = data.len & 0x3;
    if (tail == 0) return;

    const sel_save = io.read16(off_cfifosel);
    const sel_base = sel_save & ~fifosel_mbw_msk;
    var offset: usize = data.len & ~@as(usize, 0x3);

    if ((tail & 0x2) != 0) {
        io.write16(off_cfifosel, sel_base | fifosel_mbw_16);
        const lo: u16 = data[offset + 0];
        const hi: u16 = data[offset + 1];
        io.write16(off_cfifoh, lo | (hi << 8));
        offset += 2;
    }
    if ((tail & 0x1) != 0) {
        io.write16(off_cfifosel, sel_base | fifosel_mbw_8);
        io.write8(off_cfifohh, data[offset]);
    }
    io.write16(off_cfifosel, sel_save);
}

pub fn fifoWrite(io: anytype, is_hs: bool, data: ?[*]const u8, len: u16) void {
    if (len == 0) return;
    const ptr = data orelse return;
    if (is_hs) {
        fifoWriteHsHead(io, ptr[0..len]);
        fifoWriteHsTail(io, ptr[0..len]);
        return;
    }
    const even = len >> 1;
    var i: usize = 0;
    while (i < even) : (i += 1) {
        const lo: u16 = ptr[2 * i + 0];
        const hi: u16 = ptr[2 * i + 1];
        io.write16(off_cfifo, lo | (hi << 8));
    }
    if ((len & 1) != 0) {
        const sel_save = io.read16(off_cfifosel);
        const sel_8 = (sel_save & ~fifosel_mbw_msk) | fifosel_mbw_8;
        io.write16(off_cfifosel, sel_8);
        io.write8(off_cfifo, ptr[len - 1]);
        io.write16(off_cfifosel, sel_save);
    }
}

fn fifoReadHsHead(io: anytype, data: []u8) void {
    const quads = data.len >> 2;
    var i: usize = 0;
    while (i < quads) : (i += 1) {
        const word = io.read32(off_cfifo);
        data[4 * i + 0] = @truncate(word);
        data[4 * i + 1] = @truncate(word >> 8);
        data[4 * i + 2] = @truncate(word >> 16);
        data[4 * i + 3] = @truncate(word >> 24);
    }
}

fn fifoReadHsTail(io: anytype, data: []u8) void {
    const tail = data.len & 0x3;
    if (tail == 0) return;
    const word = io.read32(off_cfifo);
    const off_base: usize = data.len & ~@as(usize, 0x3);
    const bytes = [4]u8{
        @truncate(word),
        @truncate(word >> 8),
        @truncate(word >> 16),
        @truncate(word >> 24),
    };
    var i: usize = 0;
    while (i < tail) : (i += 1) {
        data[off_base + i] = bytes[i];
    }
}

pub fn fifoRead(io: anytype, is_hs: bool, data: [*]u8, len: u16) void {
    if (len == 0) return;
    if (is_hs) {
        fifoReadHsHead(io, data[0..len]);
        fifoReadHsTail(io, data[0..len]);
        return;
    }
    const even = len >> 1;
    var i: usize = 0;
    while (i < even) : (i += 1) {
        const word = io.read16(off_cfifo);
        data[2 * i + 0] = @truncate(word);
        data[2 * i + 1] = @truncate(word >> 8);
    }
    if ((len & 1) != 0) {
        const sel_save = io.read16(off_cfifosel);
        const sel_8 = (sel_save & ~fifosel_mbw_msk) | fifosel_mbw_8;
        io.write16(off_cfifosel, sel_8);
        data[len - 1] = io.read8(off_cfifo);
        io.write16(off_cfifosel, sel_save);
    }
}

pub fn dcpPushChunk(io: anytype, ops: anytype, is_hs: bool, p: ?[*]const u8, n: u16) u16 {
    const ready = waitFrdy(io);
    if (ready != ok) {
        ops.errVal("dcp_in_data: FRDY timeout (chunk)", ready);
        return ready;
    }
    fifoWrite(io, is_hs, p, n);
    io.write16(off_cfifoctr, fifoctr_bval);
    return ok;
}

pub const SetupPacket = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

const std = @import("std");
const core = @This();

const FakeIo = struct {
    mem: [0x120]u8 = @splat(0),
    frdy_ok: bool = true,
    w32_log: [16]u32 = @splat(0),
    w32_n: usize = 0,
    w16_log: [16]u16 = @splat(0),
    w16_n: usize = 0,
    w8_log: [16]u8 = @splat(0),
    w8_n: usize = 0,
    r32_vals: [16]u32 = @splat(0),
    r32_i: usize = 0,

    pub fn read8(self: *FakeIo, off: usize) u8 {
        return self.mem[off];
    }
    pub fn write8(self: *FakeIo, off: usize, val: u8) void {
        self.mem[off] = val;
        if (off == core.off_cfifo or off == core.off_cfifohh) {
            self.w8_log[self.w8_n] = val;
            self.w8_n += 1;
        }
    }
    pub fn read16(self: *FakeIo, off: usize) u16 {
        return std.mem.readInt(u16, self.mem[off..][0..2], .little);
    }
    pub fn write16(self: *FakeIo, off: usize, val: u16) void {
        std.mem.writeInt(u16, self.mem[off..][0..2], val, .little);
        if (off == core.off_cfifo or off == core.off_cfifoh) {
            self.w16_log[self.w16_n] = val;
            self.w16_n += 1;
        }
    }
    pub fn read32(self: *FakeIo, off: usize) u32 {
        if (off == core.off_cfifo and self.r32_i < self.r32_vals.len) {
            const v = self.r32_vals[self.r32_i];
            self.r32_i += 1;
            return v;
        }
        return std.mem.readInt(u32, self.mem[off..][0..4], .little);
    }
    pub fn write32(self: *FakeIo, off: usize, val: u32) void {
        std.mem.writeInt(u32, self.mem[off..][0..4], val, .little);
        if (off == core.off_cfifo) {
            self.w32_log[self.w32_n] = val;
            self.w32_n += 1;
        }
    }
    pub fn rmw16(self: *FakeIo, off: usize, set_mask: u16, clr_mask: u16) void {
        self.write16(off, (self.read16(off) & ~clr_mask) | set_mask);
    }
    pub fn evalFrdy(self: *FakeIo, iter: u32, _: bool) bool {
        _ = iter;
        return self.frdy_ok;
    }
};

const FakeOps = struct {
    errs: u32 = 0,
    pub fn errVal(self: *FakeOps, _: [:0]const u8, _: u32) void {
        self.errs += 1;
    }
};

test "mstpId, pipebufWord, pipecfgWord match FSP encodings" {
    try std.testing.expectEqual(core.mstp_usbfs, core.mstpId(core.speed_fs));
    try std.testing.expectEqual(core.mstp_usbhs, core.mstpId(core.speed_hs));

    // Pipe 1, MPS 64 -> 1*2 = 2 blocks, BUFSIZE=1 (0x0400), BUFNMB=8 -> 0x0408
    try std.testing.expectEqual(@as(u16, 0x0408), core.pipebufWord(1, 64));
    // Bulk OUT gets SHTNAK + DBLB; Bulk IN gets DBLB only when dblb_in=true
    try std.testing.expectEqual(@as(u16, 0x4282), core.pipecfgWord(2, core.ep_dir_out, core.ep_type_bulk, false));
    try std.testing.expectEqual(@as(u16, 0x4091), core.pipecfgWord(1, core.ep_dir_in, core.ep_type_bulk, false));
    try std.testing.expectEqual(@as(u16, 0x4291), core.pipecfgWord(1, core.ep_dir_in, core.ep_type_bulk, true));
    try std.testing.expectEqual(@as(u16, 0x8013), core.pipecfgWord(3, core.ep_dir_in, core.ep_type_intr, false));
    try std.testing.expectEqual(@as(u16, 0xC004), core.pipecfgWord(4, core.ep_dir_out, core.ep_type_iso, false));
}

test "selectCfifo, waitFrdy, pipeQuiesce, dcpPushChunk" {
    var io = FakeIo{};
    var ops = FakeOps{};
    core.selectCfifo(&io, true, 2, true);
    try std.testing.expectEqual(@as(u16, core.fifosel_mbw_32 | core.fifosel_isel | 2), io.read16(core.off_cfifosel));

    io.frdy_ok = false;
    try std.testing.expectEqual(core.err_hw_timeout, core.dcpPushChunk(&io, &ops, false, "ab", 2));
    try std.testing.expectEqual(@as(u32, 1), ops.errs);

    io.frdy_ok = true;
    try std.testing.expectEqual(core.ok, core.dcpPushChunk(&io, &ops, false, "abc", 3));
    try std.testing.expectEqual(core.fifoctr_bval, io.read16(core.off_cfifoctr));
    try std.testing.expectEqual(@as(u16, 0x6261), io.w16_log[0]);
    try std.testing.expectEqual(@as(u8, 'c'), io.w8_log[0]);

    io.write16(core.off_brdyenb, 0x000F);
    io.write16(core.off_pipectr + 2, core.pid_buf);
    core.pipeQuiesce(&io, 2);
    try std.testing.expectEqual(@as(u16, 0x000B), io.read16(core.off_brdyenb));
    try std.testing.expectEqual(@as(u16, core.pid_nak), io.read16(core.off_pipectr + 2));
}

test "fifoWrite and fifoRead handle HS 32-bit + tail and FS odd byte" {
    var io = FakeIo{};
    const src = [_]u8{ 1, 2, 3, 4, 5, 6, 7 };
    core.fifoWrite(&io, true, &src, 7);
    try std.testing.expectEqual(@as(u32, 0x04030201), io.w32_log[0]);
    try std.testing.expectEqual(@as(u16, 0x0605), io.w16_log[0]);
    try std.testing.expectEqual(@as(u8, 7), io.w8_log[0]);

    var io_r = FakeIo{};
    io_r.r32_vals[0] = 0x04030201;
    io_r.r32_vals[1] = 0xFF070605;
    var dst: [7]u8 = @splat(0);
    core.fifoRead(&io_r, true, &dst, 7);
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "RA8FW-2472: USBHS FIFO bounds on pipe >= 8, dynamic FifoAllocator, and D0/D1FIFO DMA" {
    // High pipe number with 512B MPS must never exceed block 128 (8 KB USBHS FIFO).
    for ([_]u8{ 1, 4, 7, 8, 9 }) |pipe| {
        const w = core.pipebufWord(pipe, 512);
        const bufnmb = w & core.pipebuf_bufnmb_mask;
        const blocks = (w >> core.pipebuf_bufsize_shift) + 1;
        try std.testing.expect(@as(u32, bufnmb) + @as(u32, blocks) <= core.usbhs_fifo_total_blocks);
    }

    // Dynamic allocator tracks blocks 8..127 and refuses overflow cleanly.
    var alloc = core.FifoAllocator{};
    try std.testing.expectEqual(@as(u16, 8), alloc.allocatedBlocks());
    var words: [7]u16 = undefined;
    for (0..7) |i| {
        words[i] = try alloc.pipebufWordAlloc(512, true); // 16 blocks each -> 7*16 = 112 blocks (total 120)
    }
    try std.testing.expectEqual(@as(u16, 120), alloc.allocatedBlocks());
    try std.testing.expectError(error.FifoOverflow, alloc.pipebufWordAlloc(512, true));
    // Single-buffered 512B (8 blocks) fits in remaining 8 blocks -> total 128!
    const w8 = try alloc.pipebufWordAlloc(512, false);
    try std.testing.expectEqual(@as(u16, 128), alloc.allocatedBlocks());
    // Free first pipe and reallocate.
    alloc.free(words[0] & core.pipebuf_bufnmb_mask, (words[0] >> core.pipebuf_bufsize_shift) + 1);
    try std.testing.expectEqual(@as(u16, 112), alloc.allocatedBlocks());
    _ = try alloc.pipebufWordAlloc(512, true);
    _ = w8;

    // D0FIFO / D1FIFO DMA channel selection.
    var io = FakeIo{};
    try std.testing.expectEqual(core.ok, core.configureDmaFifo(&io, .d0, true, 2, true));
    try std.testing.expectEqual(@as(u16, 2 | core.fifosel_mbw_32 | core.fifosel_dreqe | core.fifosel_dclrm), io.read16(core.off_d0fifosel));
    try std.testing.expectEqual(core.ok, core.configureDmaFifo(&io, .d1, false, 3, false));
    try std.testing.expectEqual(@as(u16, 3 | core.fifosel_mbw_16 | core.fifosel_dreqe), io.read16(core.off_d1fifosel));
    core.disableDmaFifo(&io, .d0);
    try std.testing.expectEqual(@as(u16, 0), io.read16(core.off_d0fifosel));
}
