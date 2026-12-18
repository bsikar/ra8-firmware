//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ethernet Common Agent (inc/ra8_eth_coma.h, RA8FW-550). HUM Ch 31
//! "Ethernet Common Agent (COMA)" p 1590, Ch 31.3.2.7 "CABPIRM" p 1599.

/// COMA control/status block (shares the MFWD window, inc/ra8_ether_regs.h).
pub const regs_base: usize = 0x403C0000;
/// COMA bring-up agent block (RRC / RCEC / CABPIRM).
pub const agent_base: usize = 0x403C9000;

pub const off_ctrl: usize = 0x00;
pub const off_sts: usize = 0x04;
pub const off_ie: usize = 0x08;
pub const off_iclr: usize = 0x0C;

const off_rrc: usize = 0x004;
const off_rcec: usize = 0x008;
const off_cabpirm: usize = 0x140;

pub const rrc_rr: u32 = 1 << 0;
const rcec_rce: u32 = 1 << 16;
const rcec_ace_mask: u32 = 0x7F;
const cabpirm_bpiog: u32 = 1 << 0;
const cabpirm_bpr: u32 = 1 << 1;

pub const Error = error{BprTimeout};

/// Register windows plus the bring-up timing; host tests point the bases at
/// fake blocks and set `delay_iters` to 0.
pub const Window = struct {
    regs: usize = regs_base,
    agent: usize = agent_base,
    delay_iters: u32 = 3_000_000,
    bpr_budget: u32 = 1_000_000,

    pub fn reg(w: Window, off: usize) *volatile u32 {
        return @ptrFromInt(w.regs + off);
    }

    pub fn agentReg(w: Window, off: usize) *volatile u32 {
        return @ptrFromInt(w.agent + off);
    }
};

/// Zero CTRL, STS, IE and ICLR (ra8_eth_coma_init after MSTP).
pub fn reset(w: Window) void {
    w.reg(off_ctrl).* = 0;
    w.reg(off_sts).* = 0;
    w.reg(off_ie).* = 0;
    w.reg(off_iclr).* = 0;
}

/// Zero CTRL and IE (ra8_eth_coma_deinit).
pub fn quiesce(w: Window) void {
    w.reg(off_ctrl).* = 0;
    w.reg(off_ie).* = 0;
}

pub fn status(w: Window) u32 {
    return w.reg(off_sts).*;
}

/// ICLR = mask, then STS &= ~mask.
pub fn clearStatus(w: Window, mask: u32) void {
    w.reg(off_iclr).* = mask;
    w.reg(off_sts).* = w.reg(off_sts).* & ~mask;
}

/// Read STS, clear it through ICLR and STS, return what was pending.
pub fn takeStatus(w: Window) u32 {
    const mask = w.reg(off_sts).*;
    w.reg(off_iclr).* = mask;
    w.reg(off_sts).* = 0;
    return mask;
}

fn settle(w: Window) void {
    var i: u32 = 0;
    while (i < w.delay_iters) : (i += 1) asm volatile ("nop");
}

const RawEval = struct {
    pub fn eval(_: RawEval, _: *const volatile anyopaque, _: u32, cond: bool) bool {
        return cond;
    }
};

/// Poll CABPIRM.BPR within the budget (HUM Ch 31.3.2.7 p 1599).
fn waitPool(w: Window) Error!void {
    return waitPoolEval(w, RawEval{});
}

/// Poll CABPIRM.BPR through `ops.eval(reg, iter, cond)` (host fake-MMIO seam).
pub fn waitPoolEval(w: Window, ops: anytype) Error!void {
    const reg = w.agentReg(off_cabpirm);
    var i: u32 = 0;
    while (i < w.bpr_budget) : (i += 1) {
        const cond = (reg.* & cabpirm_bpr) != 0;
        if (ops.eval(reg, i, cond)) return;
    }
    return error.BprTimeout;
}

/// Steps 1 and 2: pulse RRC.RR, then enable the switch clock alone.
fn resetAndClock(w: Window) void {
    w.agentReg(off_rrc).* = rrc_rr;
    w.agentReg(off_rrc).* = 0;
    settle(w);
    w.agentReg(off_rcec).* = rcec_rce;
    settle(w);
}

/// Step 3a: start the buffer-pool reset; BPR self-sets 512 clocks later.
fn kickPool(w: Window) void {
    w.agentReg(off_cabpirm).* = cabpirm_bpiog;
}

/// Step 4: fan out every per-agent clock (RCE | ACE[6:0]).
fn enableAgents(w: Window) void {
    w.agentReg(off_rcec).* = rcec_rce | rcec_ace_mask;
    settle(w);
}

/// Reset pulse, switch clock, buffer-pool init, then every agent clock.
pub fn bringup(w: Window) Error!void {
    return bringupEval(w, RawEval{});
}

/// Bring-up sequence delegating the CABPIRM.BPR wait decision to `ops.eval`.
pub fn bringupEval(w: Window, ops: anytype) Error!void {
    resetAndClock(w);
    kickPool(w);
    try waitPoolEval(w, ops);
    enableAgents(w);
}

// --- tests ---

const std = @import("std");
const coma = @This();

const Fake = struct {
    regs: [4]u32 = @splat(0xFFFF_FFFF),
    agent: [0x144 / 4]u32 = @splat(0),

    fn window(f: *Fake, budget: u32) coma.Window {
        return .{ .regs = @intFromPtr(&f.regs), .agent = @intFromPtr(&f.agent), .delay_iters = 0, .bpr_budget = budget };
    }
};

test "reset zeroes CTRL, STS, IE and ICLR" {
    var f: Fake = .{};
    coma.reset(f.window(1));
    try std.testing.expectEqualSlices(u32, &.{ 0, 0, 0, 0 }, &f.regs);
}

test "quiesce zeroes CTRL and IE only" {
    var f: Fake = .{};
    coma.quiesce(f.window(1));
    try std.testing.expectEqualSlices(u32, &.{ 0, 0xFFFF_FFFF, 0, 0xFFFF_FFFF }, &f.regs);
}

test "clearStatus writes ICLR and drops only the masked STS bits" {
    var f: Fake = .{};
    f.regs[1] = 0b1111;
    coma.clearStatus(f.window(1), 0b0101);
    try std.testing.expectEqual(@as(u32, 0b1010), f.regs[1]);
    try std.testing.expectEqual(@as(u32, 0b0101), f.regs[3]);
    try std.testing.expectEqual(@as(u32, 0b1010), coma.status(f.window(1)));
}

test "takeStatus returns STS, mirrors it to ICLR and zeroes STS" {
    var f: Fake = .{};
    f.regs[1] = 0x8001;
    try std.testing.expectEqual(@as(u32, 0x8001), coma.takeStatus(f.window(1)));
    try std.testing.expectEqual(@as(u32, 0x8001), f.regs[3]);
    try std.testing.expectEqual(@as(u32, 0), f.regs[1]);
}

test "resetAndClock leaves RRC released and only the switch clock on" {
    var f: Fake = .{};
    coma.resetAndClock(f.window(1));
    try std.testing.expectEqual(@as(u32, 0), f.agent[coma.off_rrc / 4]);
    try std.testing.expectEqual(coma.rcec_rce, f.agent[coma.off_rcec / 4]);
}

test "kickPool writes BPIOG and waitPool returns once BPR is set" {
    var f: Fake = .{};
    coma.kickPool(f.window(4));
    try std.testing.expectEqual(coma.cabpirm_bpiog, f.agent[coma.off_cabpirm / 4]);
    f.agent[coma.off_cabpirm / 4] |= coma.cabpirm_bpr;
    try coma.waitPool(f.window(4));
}

test "enableAgents turns on RCE and every agent clock" {
    var f: Fake = .{};
    coma.enableAgents(f.window(1));
    try std.testing.expectEqual(coma.rcec_rce | 0x7F, f.agent[coma.off_rcec / 4]);
}

test "bringup times out when BPR never sets and leaves agent clocks off" {
    var f: Fake = .{};
    try std.testing.expectError(error.BprTimeout, coma.bringup(f.window(8)));
    try std.testing.expectEqual(coma.rcec_rce, f.agent[coma.off_rcec / 4]);
}

test "default window carries the hardware bases and C timing" {
    const w: coma.Window = .{};
    try std.testing.expectEqual(@as(usize, 0x403C0000), w.regs);
    try std.testing.expectEqual(@as(usize, 0x403C9000), w.agent);
    try std.testing.expectEqual(@as(u32, 3_000_000), w.delay_iters);
    try std.testing.expectEqual(@as(u32, 1_000_000), w.bpr_budget);
}

test "bringupEval honours the wait-eval hook over raw CABPIRM.BPR" {
    const Hook = struct {
        override: bool,
        calls: u32 = 0,
        last_reg: usize = 0,
        pub fn eval(self: *@This(), reg: *const volatile anyopaque, _: u32, _: bool) bool {
            self.calls += 1;
            self.last_reg = @intFromPtr(reg);
            return self.override;
        }
    };

    var f: Fake = .{};
    var allow: Hook = .{ .override = true };
    try coma.bringupEval(f.window(4), &allow);
    try std.testing.expectEqual(@as(u32, 1), allow.calls);
    try std.testing.expectEqual(@intFromPtr(&f.agent) + coma.off_cabpirm, allow.last_reg);
    try std.testing.expectEqual(coma.rcec_rce | coma.rcec_ace_mask, f.agent[coma.off_rcec / 4]);

    var deny: Hook = .{ .override = false };
    f.agent[coma.off_cabpirm / 4] = coma.cabpirm_bpr;
    try std.testing.expectError(error.BprTimeout, coma.bringupEval(f.window(3), &deny));
    try std.testing.expectEqual(@as(u32, 3), deny.calls);
}
