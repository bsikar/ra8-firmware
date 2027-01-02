//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CANFD MRAM ECC logic (RA8FW-793). ECCMB0/1 sit
//! at 0x4036F200 + 0x100*n; masks follow ra8_cnecc_regs (HUM Ch 42.2).

pub const codes = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const not_initialized: u16 = 0x10F;
    pub const crc_mismatch: u16 = 0x405;
    pub const null_ptr: u16 = 0x504;
};

pub const count: u8 = 2;
pub const base0: usize = 0x4036_F200;
pub const stride: usize = 0x100;

pub const off = struct {
    pub const ctl: usize = 0x00;
    pub const tmc: usize = 0x04;
    pub const ted: usize = 0x0C;
    pub const ead: usize = 0x10;
};

pub const ctl = struct {
    pub const ecemf: u32 = 0x0000_0001;
    pub const ecer1f: u32 = 0x0000_0002;
    pub const ecer2f: u32 = 0x0000_0004;
    pub const ec1edic: u32 = 0x0000_0008;
    pub const ec2edic: u32 = 0x0000_0010;
    pub const ec1ecp: u32 = 0x0000_0020;
    pub const ecervf: u32 = 0x0000_0040;
    pub const ecovff: u32 = 0x0000_0800;
    pub const emca: u32 = 0x0000_C000;
    pub const emca_unlock: u32 = 0x0000_4000;
    pub const ecsedf0: u32 = 0x0001_0000;
    pub const ecdedf0: u32 = 0x0002_0000;
    pub const clear_all: u32 = 0x0000_0600;
    pub const irq_all: u32 = 0x0000_0018;
    pub const writable: u32 = 0x0000_C67F;
};

pub const tmc = struct {
    pub const ectmce: u16 = 0x0080;
    pub const test_disable: u16 = 0x8000;
    pub const test_enable: u16 = 0x8080;
    pub const test_subst: u16 = 0x8082;
};

pub const ead_mask: u32 = 0x3FF;
pub const mstp_ids = [2]u16{ (2 << 8) | 27, (2 << 8) | 26 };
pub const events = [2]u16{ 0x338, 0x339 };
pub const prio_max: u8 = 15;

pub const InstanceCfg = extern struct {
    correct_1bit: bool = false,
    irq_1bit: bool = false,
    irq_2bit: bool = false,
    enable: bool = false,
};

pub const Config = extern struct { instances: [2]InstanceCfg = @splat(.{}) };

pub const Counters = extern struct {
    one_bit_count: u32 = 0,
    two_bit_count: u32 = 0,
    overflow_count: u32 = 0,
};

pub const Inject = extern struct { substitute: u32 = 0, one_bit_flip: bool = false };

pub const Status = extern struct {
    raw_ctl: u32 = 0,
    raw_tmc: u16 = 0,
    reserved0: u16 = 0,
    one_bit_count: u32 = 0,
    two_bit_count: u32 = 0,
    overflow_count: u32 = 0,
    last_addr: u16 = 0,
    err_present: bool = false,
    err_1bit: bool = false,
    err_2bit: bool = false,
    overflow: bool = false,
    addr_is_1bit: bool = false,
    addr_is_2bit: bool = false,
    judgment_active: bool = false,
    correct_enabled: bool = false,
    irq1_enabled: bool = false,
    irq2_enabled: bool = false,
    test_mode: bool = false,
    reserved1: bool = false,
};

pub const ErrorFn = *const fn (ctx: ?*anyopaque, instance: u8, is_2bit: bool, err_addr: u16) void;

comptime {
    if (@sizeOf(InstanceCfg) != 4 or @sizeOf(Config) != 8) @compileError("Config");
    if (@sizeOf(Counters) != 12 or @sizeOf(Inject) != 8) @compileError("Counters/Inject");
    if (@sizeOf(Status) != 36 or @offsetOf(Status, "last_addr") != 20 or @offsetOf(Status, "test_mode") != 32)
        @compileError("Status");
}

pub fn base(instance: u8) usize {
    return base0 + @as(usize, instance) * stride;
}

fn ctlValue(c: InstanceCfg) u32 {
    var v: u32 = ctl.emca_unlock;
    if (c.irq_1bit) v |= ctl.ec1edic;
    if (c.irq_2bit) v |= ctl.ec2edic;
    if (!c.correct_1bit) v |= ctl.ec1ecp;
    if (c.enable) v |= ctl.ecervf;
    return v;
}

/// Keep the writable bits, never echo a W1C clear, splice the requested
/// bits and re-assert EMCA = 01b so ECERVF writes land.
pub fn ctlRmw(live: u32, new_bits: u32, mask: u32) u32 {
    const kept = live & ctl.writable & ~ctl.clear_all;
    const spliced = (kept & ~mask) | (new_bits & mask);
    return (spliced & ~ctl.emca) | ctl.emca_unlock;
}

pub fn irqBits(irq_1bit: bool, irq_2bit: bool) u32 {
    return (if (irq_1bit) ctl.ec1edic else 0) | (if (irq_2bit) ctl.ec2edic else 0);
}

fn has(v: u32, m: u32) bool {
    return v & m != 0;
}

pub fn decode(c: u32, t: u16, ead: u32, n: Counters) Status {
    return .{
        .raw_ctl = c,
        .raw_tmc = t,
        .reserved0 = 0,
        .one_bit_count = n.one_bit_count,
        .two_bit_count = n.two_bit_count,
        .overflow_count = n.overflow_count,
        .last_addr = @truncate(ead & ead_mask),
        .err_present = has(c, ctl.ecemf),
        .err_1bit = has(c, ctl.ecer1f),
        .err_2bit = has(c, ctl.ecer2f),
        .overflow = has(c, ctl.ecovff),
        .addr_is_1bit = has(c, ctl.ecsedf0),
        .addr_is_2bit = has(c, ctl.ecdedf0),
        .judgment_active = has(c, ctl.ecervf),
        .correct_enabled = !has(c, ctl.ec1ecp),
        .irq1_enabled = has(c, ctl.ec1edic),
        .irq2_enabled = has(c, ctl.ec2edic),
        .test_mode = t & tmc.ectmce != 0,
        .reserved1 = false,
    };
}

/// Reflected CRC32 (poly 0xEDB88320, seed and xorout 0xFFFFFFFF).
pub fn crc32(data: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (data) |b| {
        crc ^= b;
        for (0..8) |_| crc = (crc >> 1) ^ (if (crc & 1 != 0) @as(u32, 0xEDB8_8320) else 0);
    }
    return crc ^ 0xFFFF_FFFF;
}

pub fn computeCheck(addr: u32, len: u32) u16 {
    if (addr == 0) return codes.null_ptr;
    if (addr % 4 != 0 or len < 4) return codes.invalid_arg;
    return codes.ok;
}

pub fn alignedLen(len: u32) u32 {
    return len & ~@as(u32, 3);
}

/// Per-instance init writes: clear latched flags, program CTL, test off.
pub fn applyRegs(hw: anytype, instance: u8, c: InstanceCfg) void {
    const b = base(instance);
    hw.write32(b + off.ctl, ctl.clear_all);
    hw.write32(b + off.ctl, ctlValue(c));
    hw.write16(b + off.tmc, tmc.test_disable);
}

pub fn standbyRegs(hw: anytype, instance: u8) void {
    const b = base(instance);
    hw.write32(b + off.ctl, ctl.clear_all);
    hw.write32(b + off.ctl, ctl.emca_unlock);
}

pub fn injectRegs(hw: anytype, instance: u8, substitute: u32) void {
    const b = base(instance);
    hw.write16(b + off.tmc, tmc.test_disable);
    hw.write32(b + off.ted, substitute);
    hw.write16(b + off.tmc, tmc.test_enable);
    hw.write16(b + off.tmc, tmc.test_subst);
}

pub const State = struct {
    counts: [2]Counters = .{ .{}, .{} },
    mirror: [2]?*Counters = .{ null, null },
    cfg: Config = .{ .instances = @splat(.{ .correct_1bit = false, .irq_1bit = false, .irq_2bit = false, .enable = false }) },
    handler: ?ErrorFn = null,
    ctx: ?*anyopaque = null,
    initialized: bool = false,
    isr_attached: bool = false,

    pub fn clearCounts(self: *State, i: u8) void {
        self.counts[i] = .{};
    }

    pub fn resetCounts(self: *State, i: u8) void {
        self.clearCounts(i);
        if (self.mirror[i]) |m| m.* = .{};
    }

    pub fn setMirror(self: *State, i: u8, m: ?*Counters) void {
        self.mirror[i] = m;
        if (m) |p| p.* = self.counts[i];
    }

    pub fn dispatch(self: *State, i: u8, is_2bit: bool, addr: u16) void {
        if (i >= count) return;
        if (is_2bit) {
            self.counts[i].two_bit_count +%= 1;
            if (self.mirror[i]) |m| m.two_bit_count +%= 1;
        } else {
            self.counts[i].one_bit_count +%= 1;
            if (self.mirror[i]) |m| m.one_bit_count +%= 1;
        }
        if (self.handler) |f| f(self.ctx, i, is_2bit, addr);
    }

    pub fn dispatchOverflow(self: *State, i: u8) void {
        if (i >= count) return;
        self.counts[i].overflow_count +%= 1;
        if (self.mirror[i]) |m| m.overflow_count +%= 1;
    }
};

const std = @import("std");
const cn = @This();

const Write = struct { addr: usize, val: u32 };

const Rec = struct {
    log: [16]Write = undefined,
    n: usize = 0,
    pub fn write16(self: *Rec, a: usize, v: u16) void {
        self.log[self.n] = .{ .addr = a, .val = v };
        self.n += 1;
    }
    pub fn write32(self: *Rec, a: usize, v: u32) void {
        self.log[self.n] = .{ .addr = a, .val = v };
        self.n += 1;
    }
    fn expect(self: *Rec, want: []const Write) !void {
        try std.testing.expectEqualSlices(Write, want, self.log[0..self.n]);
    }
};

test "ctlValue sets IRQ enables, inverted correction, EMCA unlock and ECERVF" {
    const all = cn.InstanceCfg{ .correct_1bit = true, .irq_1bit = true, .irq_2bit = true, .enable = true };
    try std.testing.expectEqual(@as(u32, 0x4058), cn.ctlValue(all));
    const none = cn.InstanceCfg{ .correct_1bit = false, .irq_1bit = false, .irq_2bit = false, .enable = false };
    try std.testing.expectEqual(@as(u32, 0x4020), cn.ctlValue(none));
    try std.testing.expectEqual(@as(u32, 0x18), cn.irqBits(true, true));
    try std.testing.expectEqual(@as(u32, 0x10), cn.irqBits(false, true));
}

test "ctlRmw drops status and W1C bits and re-asserts EMCA 01b" {
    // Live: every status flag, both W1C bits, EMCA 11b, ECERVF and EC1EDIC.
    const live: u32 = 0x0003_CE4F;
    // Writable keeps bits 6..0 (as the C mask 0xC67F does); ECOVFF, the
    // address flags and the W1C bits never echo back.
    try std.testing.expectEqual(@as(u32, 0x400F), cn.ctlRmw(live, 0, cn.ctl.ecervf));
    try std.testing.expectEqual(@as(u32, 0x4057), cn.ctlRmw(live, cn.ctl.ec2edic, cn.ctl.irq_all));
    try std.testing.expectEqual(@as(u32, 0x4060), cn.ctlRmw(0x4040, cn.ctl.ec1ecp, cn.ctl.ec1ecp));
}

test "decode maps CTL, TMC and EAD onto the status mirror" {
    const s = cn.decode(0x0003_0877, 0x8082, 0xFFFF_F6AB, .{ .one_bit_count = 3, .two_bit_count = 2, .overflow_count = 1 });
    try std.testing.expectEqual(@as(u16, 0x2AB), s.last_addr);
    try std.testing.expect(s.err_present and s.err_1bit and s.err_2bit and s.overflow);
    try std.testing.expect(s.addr_is_1bit and s.addr_is_2bit and s.judgment_active);
    try std.testing.expect(!s.correct_enabled and !s.irq1_enabled and s.irq2_enabled and s.test_mode);
    try std.testing.expectEqual(@as(u32, 2), s.two_bit_count);
    const q = cn.decode(0x4008, 0x8000, 0, .{});
    try std.testing.expect(q.correct_enabled and q.irq1_enabled and !q.test_mode and !q.reserved1);
}

test "crc32 matches the standard check value" {
    try std.testing.expectEqual(@as(u32, 0xCBF4_3926), cn.crc32("123456789"));
    try std.testing.expectEqual(@as(u32, 0), cn.crc32(""));
    try std.testing.expectEqual(@as(u32, 8), cn.alignedLen(11));
    try std.testing.expectEqual(cn.codes.null_ptr, cn.computeCheck(0, 8));
    try std.testing.expectEqual(cn.codes.invalid_arg, cn.computeCheck(0x2000_0002, 8));
    try std.testing.expectEqual(cn.codes.invalid_arg, cn.computeCheck(0x2000_0000, 3));
    try std.testing.expectEqual(cn.codes.ok, cn.computeCheck(0x2000_0000, 4));
}

test "apply, standby and inject write in the HUM order" {
    var r = Rec{};
    const b1 = cn.base(1);
    try std.testing.expectEqual(@as(usize, 0x4036_F300), b1);
    cn.applyRegs(&r, 1, .{ .correct_1bit = true, .irq_1bit = false, .irq_2bit = true, .enable = true });
    cn.standbyRegs(&r, 1);
    cn.injectRegs(&r, 1, 0xDEAD_BEEF);
    try r.expect(&.{
        .{ .addr = b1, .val = 0x600 },
        .{ .addr = b1, .val = 0x4050 },
        .{ .addr = b1 + 4, .val = 0x8000 },
        .{ .addr = b1, .val = 0x600 },
        .{ .addr = b1, .val = 0x4000 },
        .{ .addr = b1 + 4, .val = 0x8000 },
        .{ .addr = b1 + 0xC, .val = 0xDEAD_BEEF },
        .{ .addr = b1 + 4, .val = 0x8080 },
        .{ .addr = b1 + 4, .val = 0x8082 },
    });
}

var seen: struct { ctx: ?*anyopaque = null, inst: u8 = 0xFF, two: bool = false, addr: u16 = 0, calls: u32 = 0 } = .{};

fn onError(ctx: ?*anyopaque, inst: u8, two: bool, addr: u16) void {
    seen = .{ .ctx = ctx, .inst = inst, .two = two, .addr = addr, .calls = seen.calls + 1 };
}

test "dispatch counts each kind, mirrors it and calls the handler" {
    var st = cn.State{};
    var m = cn.Counters{ .one_bit_count = 99 };
    st.setMirror(1, &m);
    try std.testing.expectEqual(@as(u32, 0), m.one_bit_count);
    var tagv: u8 = 0;
    st.handler = &onError;
    st.ctx = &tagv;
    st.dispatch(1, true, 0x123);
    st.dispatch(1, false, 0x3FF);
    st.dispatchOverflow(1);
    st.dispatch(2, true, 0);
    st.dispatchOverflow(2);
    try std.testing.expectEqual(cn.Counters{ .one_bit_count = 1, .two_bit_count = 1, .overflow_count = 1 }, st.counts[1]);
    try std.testing.expectEqual(st.counts[1], m);
    try std.testing.expectEqual(@as(u32, 2), seen.calls);
    try std.testing.expect(seen.inst == 1 and !seen.two and seen.addr == 0x3FF and seen.ctx == @as(?*anyopaque, &tagv));
}

test "reset clears counters and mirror; clearCounts leaves the mirror" {
    var st = cn.State{};
    var m = cn.Counters{};
    st.setMirror(0, &m);
    st.dispatchOverflow(0);
    st.clearCounts(0);
    try std.testing.expectEqual(cn.Counters{}, st.counts[0]);
    try std.testing.expectEqual(@as(u32, 1), m.overflow_count);
    st.counts[0].two_bit_count = std.math.maxInt(u32);
    st.dispatch(0, true, 0);
    try std.testing.expectEqual(@as(u32, 0), st.counts[0].two_bit_count);
    st.resetCounts(0);
    try std.testing.expectEqual(cn.Counters{}, m);
    try std.testing.expectEqual(@as(u16, (2 << 8) | 27), cn.mstp_ids[0]);
    try std.testing.expectEqual(@as(u16, 0x339), cn.events[1]);
}
