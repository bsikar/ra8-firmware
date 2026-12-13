//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const core = @import("usb_core");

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
    pub fn errVal(self: *FakeOps, _: [*:0]const u8, _: u32) void {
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
