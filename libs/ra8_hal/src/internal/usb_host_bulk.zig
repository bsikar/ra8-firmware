//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host bulk pipe helpers (RA8FW-753), ported from ra8_usb_host_bulk.c.
//! Registers are reached by r_usb_regs_t offset from the base `ops.pick`
//! returns; the shared FIFO/PID/pipe helpers stay in ra8_usb.c and
//! ra8_usb_host_ctrl.c and come in through `ops`. HUM chapter 31.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const hw_timeout: u16 = 0x203;
pub const hw_error: u16 = 0x204;
pub const null_ptr: u16 = 0x504;

/// r_usb_regs_t field offsets (ra8_usb_regs.h); every field is u16.
pub const off = struct {
    pub const syssts0: usize = 0x04;
    pub const cfifoctr: usize = 0x22;
    pub const brdyenb: usize = 0x36;
    pub const bempenb: usize = 0x3A;
    pub const brdysts: usize = 0x46;
    pub const nrdysts: usize = 0x48;
    pub const bempsts: usize = 0x4A;
    pub const dcpmaxp: usize = 0x5E;
    pub const pipesel: usize = 0x64;
    pub const pipecfg: usize = 0x68;
    pub const pipebuf: usize = 0x6A;
    pub const pipemaxp: usize = 0x6C;
    pub const pipeperi: usize = 0x6E;
    pub const pipectr: usize = 0x70;
};

pub const max_pipe_num: u8 = 9;
pub const dev_addr_max: u8 = 10;
pub const devsel_shift: u4 = 12;
pub const dcpmaxp_mxps: u16 = 0x007F;
pub const pipemaxp_mxps: u16 = 0x07FF;
pub const pipecfg_epnum_mask: u8 = 0x0F;
pub const pid_stall_bit: u16 = 0x0002;
pub const lnst_mask: u16 = 0x0003;
pub const fifoctr_dtln: u16 = 0x0FFF;
pub const fifoctr_bclr: u16 = 0x4000;
const dcpctr_sqclr: u16 = 1 << 8;
pub const pid_nak: u16 = 0;
pub const pid_buf: u16 = 1;
pub const ep_dir_out: u8 = 0;
pub const ep_dir_in: u8 = 1;
pub const ep_type_bulk: u8 = 0;
pub const poll_limit: u32 = 10_000_000;

pub fn r16(base: usize, offset: usize) *volatile u16 {
    return @ptrFromInt(base + offset);
}

fn pipectr(base: usize, pipe: u8) *volatile u16 {
    return r16(base, off.pipectr + @as(usize, pipe - 1) * 2);
}

fn pipeBit(pipe: u8) u16 {
    return @as(u16, 1) << @as(u4, @truncate(pipe));
}

fn waitPipe(base: usize, sts_off: usize, pipe: u8) u16 {
    const bit = pipeBit(pipe);
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        if (r16(base, sts_off).* & bit != 0) return ok;
        if (pipectr(base, pipe).* & pid_stall_bit != 0) return hw_error;
    }
    return hw_timeout;
}

fn pipeInRange(pipe: u8) bool {
    return pipe != 0 and pipe <= max_pipe_num;
}

pub fn setTarget(ops: anytype, speed: u8, dev_addr: u8) u16 {
    const base = ops.pick(speed) orelse return invalid_arg;
    if (dev_addr > dev_addr_max) return invalid_arg;
    ops.programDevadd(base, dev_addr);
    const dcpmaxp = r16(base, off.dcpmaxp);
    const mxps = dcpmaxp.* & dcpmaxp_mxps;
    dcpmaxp.* = (@as(u16, dev_addr) << devsel_shift) | mxps;
    return ok;
}

fn pipeArgsOk(pipe: u8, dev_addr: u8, ep: u8, max_packet: u16) u16 {
    if (!pipeInRange(pipe)) return invalid_arg;
    if (dev_addr > dev_addr_max) return invalid_arg;
    if (ep == 0 or ep > pipecfg_epnum_mask) return invalid_arg;
    if (max_packet == 0 or max_packet > pipemaxp_mxps) return invalid_arg;
    return ok;
}

pub fn pipeSetup(ops: anytype, speed: u8, pipe: u8, dev_addr: u8, ep: u8, device_to_host: bool, max_packet: u16) u16 {
    const base = ops.pick(speed) orelse return invalid_arg;
    const arg_err = pipeArgsOk(pipe, dev_addr, ep, max_packet);
    if (arg_err != ok) return arg_err;
    ops.pipeQuiesce(base, pipe);
    const dir = if (device_to_host) ep_dir_out else ep_dir_in;
    r16(base, off.pipesel).* = pipe;
    // Keep host bulk transmit pipes single-buffered (DBLB = 0): queueIn writes
    // CFIFOCTR.BVAL unconditionally, which on a DBLB = 1 pipe commits a spurious
    // Bank-B ZLP immediately after an MPS-exact packet.
    r16(base, off.pipecfg).* = ops.pipecfgWord(ep, dir, ep_type_bulk, false);
    r16(base, off.pipebuf).* = ops.pipebufWord(pipe, max_packet);
    r16(base, off.pipemaxp).* = (@as(u16, dev_addr) << devsel_shift) | (max_packet & pipemaxp_mxps);
    r16(base, off.pipeperi).* = 0;
    r16(base, off.pipesel).* = 0;
    ops.rmw16(pipectr(base, pipe), dcpctr_sqclr, 0);
    const bit = pipeBit(pipe);
    r16(base, off.brdysts).* = ~bit;
    r16(base, off.nrdysts).* = ~bit;
    r16(base, off.bempsts).* = ~bit;
    return ok;
}

pub fn bulkOut(ops: anytype, speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16 {
    const d = data orelse return ops.nullPtr("host_bulk_out: data");
    const base = ops.pick(speed) orelse return invalid_arg;
    if (!pipeInRange(pipe)) return invalid_arg;
    const bit = pipeBit(pipe);
    r16(base, off.bempsts).* = ~bit;
    const bempenb = r16(base, off.bempenb);
    bempenb.* = bempenb.* | bit;
    const qerr = ops.queueIn(speed, pipe, d, len);
    if (qerr != ok) return qerr;
    const werr = waitPipe(base, off.bempsts, pipe);
    ops.pipePid(base, pipe, pid_nak);
    r16(base, off.bempsts).* = ~bit;
    return werr;
}

const Packet = struct { err: u16, dtln: u16 = 0, copied: u16 = 0 };

fn rxPacket(ops: anytype, base: usize, pipe: u8, dst: [*]u8, room: u16) Packet {
    const werr = waitPipe(base, off.brdysts, pipe);
    if (werr != ok) return .{ .err = werr };
    r16(base, off.brdysts).* = ~pipeBit(pipe);
    ops.selectCfifo(base, pipe, false);
    const ferr = ops.waitFrdy(base);
    if (ferr != ok) return .{ .err = ferr };
    const cfifoctr = r16(base, off.cfifoctr);
    const dtln = cfifoctr.* & fifoctr_dtln;
    const copy = @min(dtln, room);
    if (copy > 0) ops.fifoRead(base, dst, copy);
    if (copy < dtln) cfifoctr.* = fifoctr_bclr;
    if (dtln == 0) cfifoctr.* = fifoctr_bclr;
    return .{ .err = ok, .dtln = dtln, .copied = copy };
}

fn rxLoop(ops: anytype, base: usize, pipe: u8, buf: [*]u8, max_len: u16, mps: u16, out_rx: *u16) u16 {
    var rx: u16 = 0;
    while (true) {
        const p = rxPacket(ops, base, pipe, buf + rx, max_len -% rx);
        if (p.err != ok) {
            out_rx.* = rx;
            return p.err;
        }
        rx +%= p.copied;
        if (p.dtln < mps or rx >= max_len) break;
    }
    out_rx.* = rx;
    return ok;
}

pub fn bulkIn(ops: anytype, speed: u8, pipe: u8, buf: ?[*]u8, max_len: u16, out_received: ?*u16) u16 {
    const b = buf orelse return ops.nullPtr("host_bulk_in: buf");
    const out = out_received orelse return ops.nullPtr("host_bulk_in: out_received");
    const base = ops.pick(speed) orelse return invalid_arg;
    if (!pipeInRange(pipe)) return invalid_arg;
    r16(base, off.pipesel).* = pipe;
    const mps = r16(base, off.pipemaxp).* & pipemaxp_mxps;
    r16(base, off.pipesel).* = 0;
    if (mps == 0) return invalid_state;
    const brdyenb = r16(base, off.brdyenb);
    brdyenb.* = brdyenb.* | pipeBit(pipe);
    ops.pipePid(base, pipe, pid_buf);
    var rx: u16 = 0;
    const err = rxLoop(ops, base, pipe, b, max_len, mps, &rx);
    ops.pipePid(base, pipe, pid_nak);
    out.* = rx;
    return err;
}

pub fn lineState(ops: anytype, speed: u8) u16 {
    const base = ops.pick(speed) orelse return 0;
    return r16(base, off.syssts0).* & lnst_mask;
}

// --- tests ---

const std = @import("std");
const hb = @This();

const Fake = struct {
    regs: [0x82 / 2]u16 align(4) = @splat(0),
    present: bool = true,
    devadd: ?u8 = null,
    quiesced: u8 = 0,
    rmw_set: u16 = 0,
    pids: [4]u16 = .{ 0xFF, 0xFF, 0xFF, 0xFF },
    npid: u8 = 0,
    frdy_err: u16 = hb.ok,
    queue_err: u16 = hb.ok,
    queued: u16 = 0,
    packets: []const u16 = &.{},
    next: usize = 0,
    nulls: u8 = 0,

    fn base(f: *Fake) usize {
        return @intFromPtr(&f.regs);
    }
    fn reg(f: *Fake, reg_off: usize) u16 {
        return f.regs[reg_off / 2];
    }
    fn set(f: *Fake, reg_off: usize, v: u16) void {
        f.regs[reg_off / 2] = v;
    }
    pub fn pick(f: *Fake, speed: u8) ?usize {
        if (!f.present or speed > 1) return null;
        return f.base();
    }
    pub fn programDevadd(f: *Fake, _: usize, dev_addr: u8) void {
        f.devadd = dev_addr;
    }
    pub fn pipeQuiesce(f: *Fake, _: usize, _: u8) void {
        f.quiesced += 1;
    }
    pub fn pipecfgWord(_: *Fake, ep: u8, dir: u8, ep_type: u8, dblb: bool) u16 {
        return @as(u16, ep) | (@as(u16, dir) << 4) | (@as(u16, ep_type) << 8) | (@as(u16, @intFromBool(dblb)) << 12);
    }
    pub fn pipebufWord(_: *Fake, pipe: u8, max_packet: u16) u16 {
        return @as(u16, pipe) << 10 | (max_packet / 64);
    }
    pub fn rmw16(f: *Fake, r: *volatile u16, s: u16, c: u16) void {
        f.rmw_set = s;
        r.* = (r.* & ~c) | s;
    }
    pub fn pipePid(f: *Fake, _: usize, _: u8, pid: u16) void {
        f.pids[f.npid] = pid;
        f.npid += 1;
    }
    pub fn selectCfifo(_: *Fake, _: usize, _: u8, _: bool) void {}
    pub fn waitFrdy(f: *Fake, _: usize) u16 {
        if (f.frdy_err != hb.ok) return f.frdy_err;
        f.set(hb.off.cfifoctr, f.packets[f.next]);
        f.next += 1;
        return hb.ok;
    }
    pub fn fifoRead(f: *Fake, _: usize, dst: [*]u8, len: u16) void {
        for (dst[0..len], 0..) |*b, i| b.* = @truncate(i + 0x10 * f.next);
        // The next packet is ready as soon as this one drains.
        f.set(hb.off.brdysts, f.reg(hb.off.brdysts) | 0x0004);
    }
    pub fn queueIn(f: *Fake, _: u8, pipe: u8, _: [*]const u8, len: u16) u16 {
        f.queued = len;
        if (f.queue_err == hb.ok) f.set(hb.off.bempsts, f.reg(hb.off.bempsts) | (@as(u16, 1) << @as(u4, @truncate(pipe))));
        return f.queue_err;
    }
    pub fn nullPtr(f: *Fake, _: [*:0]const u8) u16 {
        f.nulls += 1;
        return hb.null_ptr;
    }
};

test "setTarget programs DEVADD and DCPMAXP.DEVSEL keeping MXPS" {
    var f = Fake{};
    f.set(hb.off.dcpmaxp, 0xF040);
    try std.testing.expectEqual(hb.ok, hb.setTarget(&f, 0, 3));
    try std.testing.expectEqual(@as(?u8, 3), f.devadd);
    try std.testing.expectEqual(@as(u16, 0x3040), f.reg(hb.off.dcpmaxp));
    try std.testing.expectEqual(hb.invalid_arg, hb.setTarget(&f, 0, 11));
    try std.testing.expectEqual(hb.invalid_arg, hb.setTarget(&f, 2, 1));
}

test "pipeArgsOk bounds every field" {
    try std.testing.expectEqual(hb.ok, hb.pipeArgsOk(1, 10, 15, 0x7FF));
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeArgsOk(0, 1, 1, 64));
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeArgsOk(10, 1, 1, 64));
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeArgsOk(1, 11, 1, 64));
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeArgsOk(1, 1, 0, 64));
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeArgsOk(1, 1, 16, 64));
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeArgsOk(1, 1, 1, 0));
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeArgsOk(1, 1, 1, 0x800));
}

test "pipeSetup programs the pipe and clears its status bits" {
    var f = Fake{};
    f.set(hb.off.pipectr + 2, 0);
    try std.testing.expectEqual(hb.ok, hb.pipeSetup(&f, 1, 2, 5, 1, true, 512));
    try std.testing.expectEqual(@as(u8, 1), f.quiesced);
    try std.testing.expectEqual(@as(u16, 0x0001), f.reg(hb.off.pipecfg));
    try std.testing.expectEqual(@as(u16, (2 << 10) | 8), f.reg(hb.off.pipebuf));
    try std.testing.expectEqual(@as(u16, 0x5200), f.reg(hb.off.pipemaxp));
    try std.testing.expectEqual(@as(u16, 0), f.reg(hb.off.pipesel));
    try std.testing.expectEqual(hb.dcpctr_sqclr, f.reg(hb.off.pipectr + 2));
    try std.testing.expectEqual(@as(u16, 0xFFFB), f.reg(hb.off.brdysts));
    try std.testing.expectEqual(@as(u16, 0xFFFB), f.reg(hb.off.nrdysts));
    try std.testing.expectEqual(@as(u16, 0xFFFB), f.reg(hb.off.bempsts));
    try std.testing.expectEqual(hb.ok, hb.pipeSetup(&f, 1, 2, 5, 1, false, 512));
    try std.testing.expectEqual(@as(u16, 0x0011), f.reg(hb.off.pipecfg));
}

test "pipeSetup rejects a missing controller and bad args before touching it" {
    var f = Fake{ .present = false };
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeSetup(&f, 0, 1, 1, 1, true, 64));
    f.present = true;
    try std.testing.expectEqual(hb.invalid_arg, hb.pipeSetup(&f, 0, 1, 1, 1, true, 0));
    try std.testing.expectEqual(@as(u8, 0), f.quiesced);
}

test "bulkOut queues the data, waits for BEMP and parks the pipe at NAK" {
    var f = Fake{};
    const data = [_]u8{ 1, 2, 3 };
    try std.testing.expectEqual(hb.ok, hb.bulkOut(&f, 0, 1, &data, 3));
    try std.testing.expectEqual(@as(u16, 3), f.queued);
    try std.testing.expectEqual(@as(u16, 0x0002), f.reg(hb.off.bempenb));
    try std.testing.expectEqual(@as(u16, 0xFFFD), f.reg(hb.off.bempsts));
    try std.testing.expectEqual(hb.pid_nak, f.pids[0]);
}

test "bulkOut reports nulls, range and queue errors" {
    var f = Fake{};
    const data = [_]u8{1};
    try std.testing.expectEqual(hb.null_ptr, hb.bulkOut(&f, 0, 1, null, 1));
    try std.testing.expectEqual(hb.invalid_arg, hb.bulkOut(&f, 2, 1, &data, 1));
    try std.testing.expectEqual(hb.invalid_arg, hb.bulkOut(&f, 0, 0, &data, 1));
    try std.testing.expectEqual(hb.invalid_arg, hb.bulkOut(&f, 0, 10, &data, 1));
    f.queue_err = hb.invalid_state;
    try std.testing.expectEqual(hb.invalid_state, hb.bulkOut(&f, 0, 1, &data, 1));
    try std.testing.expectEqual(@as(u8, 0), f.npid);
}

test "bulkOut returns hw_error when the pipe STALLs" {
    var f = Fake{ .queue_err = hb.ok };
    f.set(hb.off.pipectr + 2, hb.pid_stall_bit);
    const data = [_]u8{1};
    // queueIn raises BEMP for pipe 2, so stall a pipe whose BEMP stays low.
    f.set(hb.off.pipectr + 4, hb.pid_stall_bit);
    f.queue_err = hb.ok;
    var g = Fake{};
    g.set(hb.off.pipectr, hb.pid_stall_bit);
    g.queue_err = hb.ok;
    g.regs[hb.off.bempsts / 2] = 0;
    const Silent = struct {
        inner: *Fake,
        pub fn pick(s: @This(), sp: u8) ?usize {
            return s.inner.pick(sp);
        }
        pub fn queueIn(_: @This(), _: u8, _: u8, _: [*]const u8, _: u16) u16 {
            return hb.ok;
        }
        pub fn pipePid(s: @This(), b: usize, p: u8, pid: u16) void {
            s.inner.pipePid(b, p, pid);
        }
        pub fn nullPtr(s: @This(), m: [*:0]const u8) u16 {
            return s.inner.nullPtr(m);
        }
    };
    try std.testing.expectEqual(hb.hw_error, hb.bulkOut(Silent{ .inner = &g }, 0, 1, &data, 1));
    try std.testing.expectEqual(hb.pid_nak, g.pids[0]);
}

test "bulkIn drains packets until a short one and parks at NAK" {
    var f = Fake{ .packets = &.{ 64, 10 } };
    f.set(hb.off.pipemaxp, 64);
    f.set(hb.off.brdysts, 0x0004);
    var buf: [128]u8 = undefined;
    var got: u16 = 0;
    try std.testing.expectEqual(hb.ok, hb.bulkIn(&f, 0, 2, &buf, 128, &got));
    try std.testing.expectEqual(@as(u16, 74), got);
    try std.testing.expectEqual(@as(u16, 0x0004), f.reg(hb.off.brdyenb));
    try std.testing.expectEqual(hb.pid_buf, f.pids[0]);
    try std.testing.expectEqual(hb.pid_nak, f.pids[1]);
    try std.testing.expectEqual(@as(u8, 0x10), buf[0]);
    try std.testing.expectEqual(@as(u8, 0x20), buf[64]);
}

test "bulkIn clears the FIFO on an overrun and on a zero-length packet" {
    var f = Fake{ .packets = &.{40} };
    f.set(hb.off.pipemaxp, 64);
    f.set(hb.off.brdysts, 0x0004);
    var buf: [16]u8 = undefined;
    var got: u16 = 0;
    try std.testing.expectEqual(hb.ok, hb.bulkIn(&f, 0, 2, &buf, 16, &got));
    try std.testing.expectEqual(@as(u16, 16), got);
    try std.testing.expectEqual(hb.fifoctr_bclr, f.reg(hb.off.cfifoctr));
    var z = Fake{ .packets = &.{0} };
    z.set(hb.off.pipemaxp, 64);
    z.set(hb.off.brdysts, 0x0004);
    try std.testing.expectEqual(hb.ok, hb.bulkIn(&z, 0, 2, &buf, 16, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
    try std.testing.expectEqual(hb.fifoctr_bclr, z.reg(hb.off.cfifoctr));
}

test "bulkIn reports nulls, range, unset MPS and FRDY failures" {
    var f = Fake{};
    var buf: [8]u8 = undefined;
    var got: u16 = 7;
    try std.testing.expectEqual(hb.null_ptr, hb.bulkIn(&f, 0, 1, null, 8, &got));
    try std.testing.expectEqual(hb.null_ptr, hb.bulkIn(&f, 0, 1, &buf, 8, null));
    try std.testing.expectEqual(hb.invalid_arg, hb.bulkIn(&f, 3, 1, &buf, 8, &got));
    try std.testing.expectEqual(hb.invalid_arg, hb.bulkIn(&f, 0, 0, &buf, 8, &got));
    try std.testing.expectEqual(hb.invalid_state, hb.bulkIn(&f, 0, 1, &buf, 8, &got));
    f.set(hb.off.pipemaxp, 8);
    f.set(hb.off.brdysts, 0x0002);
    f.frdy_err = hb.hw_timeout;
    try std.testing.expectEqual(hb.hw_timeout, hb.bulkIn(&f, 0, 1, &buf, 8, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
    try std.testing.expectEqual(hb.pid_nak, f.pids[1]);
}

test "lineState masks SYSSTS0.LNST and is zero without a controller" {
    var f = Fake{};
    f.set(hb.off.syssts0, 0xFFFE);
    try std.testing.expectEqual(@as(u16, 2), hb.lineState(&f, 0));
    try std.testing.expectEqual(@as(u16, 0), hb.lineState(&f, 5));
}
