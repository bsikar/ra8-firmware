// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side programmable MMIO fault seam.

const c = @import("mocks_src_compat");

const Mode = enum(u8) {
    none = 0,
    fail = 1,
    satisfy_after = 2,
    fail_nth = 3,
};

const Fault = struct {
    addr: usize = 0,
    arg: u32 = 0,
    wait_seen: u32 = 0,
    mode: Mode = .none,
};

pub const PollHook = ?*const fn () callconv(.c) void;
pub const WaitHook = ?*const fn (?*const volatile anyopaque, u32) callconv(.c) void;

var s_faults: [c.k_ra8_fake_mmio_max_faults]Fault = @splat(.{});
var s_poll_hook: PollHook = null;
var s_wait_hook: WaitHook = null;

fn internalFind(addr: usize) ?*Fault {
    if (addr == 0) return null;
    for (&s_faults) |*slot| {
        if (slot.addr == addr) return slot;
    }
    return null;
}

fn internalArm(reg: ?*const volatile anyopaque, mode: Mode, arg: u32) c.ra8_err_t {
    const p = reg orelse return c.k_ra8_err_null_ptr;
    const addr = @intFromPtr(p);
    var slot = internalFind(addr);
    if (slot == null) {
        for (&s_faults) |*candidate| {
            if (candidate.addr == 0) {
                slot = candidate;
                break;
            }
        }
    }
    const target = slot orelse return c.k_ra8_err_no_mem;
    target.addr = addr;
    target.mode = mode;
    target.arg = arg;
    target.wait_seen = 0;
    return c.k_ra8_ok;
}

export fn ra8_fake_mmio_reset() callconv(.c) void {
    for (&s_faults) |*slot| {
        slot.* = .{};
    }
    s_poll_hook = null;
    s_wait_hook = null;
}

export fn ra8_fake_mmio_fail_wait(reg: ?*const volatile anyopaque) callconv(.c) c.ra8_err_t {
    return internalArm(reg, .fail, 0);
}

export fn ra8_fake_mmio_satisfy_after(reg: ?*const volatile anyopaque, n: u32) callconv(.c) c.ra8_err_t {
    return internalArm(reg, .satisfy_after, n);
}

export fn ra8_fake_mmio_fail_nth_wait(reg: ?*const volatile anyopaque, n: u32) callconv(.c) c.ra8_err_t {
    return internalArm(reg, .fail_nth, n);
}

fn internalArmedEval(slot: *Fault, iter: u32) bool {
    switch (slot.mode) {
        .satisfy_after => return iter >= slot.arg,
        .fail_nth => {
            if (iter == 0) {
                slot.wait_seen += 1;
            }
            return (slot.wait_seen - 1) != slot.arg;
        },
        .fail, .none => return false,
    }
}

export fn ra8_fake_mmio_set_poll_hook(hook: PollHook) callconv(.c) void {
    s_poll_hook = hook;
}

export fn ra8_fake_mmio_set_wait_hook(hook: WaitHook) callconv(.c) void {
    s_wait_hook = hook;
}

export fn ra8_fake_mmio_wait_eval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) callconv(.c) bool {
    if (s_wait_hook) |hook| {
        hook(reg, iter);
    }
    const addr = if (reg) |p| @intFromPtr(p) else 0;
    const slot = internalFind(addr) orelse {
        _ = real_cond;
        return true;
    };
    return internalArmedEval(slot, iter);
}

export fn ra8_fake_mmio_poll(reg: ?*const volatile anyopaque, iter: u32, flag_set: bool) callconv(.c) bool {
    if (s_poll_hook) |hook| {
        hook();
    }
    const addr = if (reg) |p| @intFromPtr(p) else 0;
    const slot = internalFind(addr) orelse return flag_set;
    return internalArmedEval(slot, iter);
}

export fn ra8_fake_mmio_read_to_set32(reg: ?*volatile u32, set_mask: u32) callconv(.c) u32 {
    const r = reg orelse return 0;
    if (s_poll_hook) |hook| {
        hook();
    }
    const prev = r.*;
    r.* = prev | set_mask;
    return prev;
}

export fn ra8_fake_mmio_write1_clear32(reg: ?*volatile u32, w1c_mask: u32, value: u32) callconv(.c) void {
    const r = reg orelse return;
    const prev = r.*;
    r.* = (prev & ~(value & w1c_mask)) | (value & ~w1c_mask);
}
