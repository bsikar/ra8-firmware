// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side programmable MMIO fault seam.
//!
//! Pure-Zig configuration functions (`reset`, `failWait`, `satisfyAfter`,
//! `failNthWait`, `setPollHook`, `setWaitHook`) are called directly via
//! `@import("ra8_test_mocks")`.
//!
//! W5C boundary: the four `export fn ra8_fake_mmio_{wait_eval,poll,
//! read_to_set32,write1_clear32}` entry points remain exported until
//! `libs/hal/ra8_hal/src/{hal_common.zig,direct/ipc_sem_ring.zig}` drop their
//! hosted `extern fn` seams.

const err = @import("fw_core").err;
const hal = @import("ra8_hal");

pub const Err = err.Err;
pub const max_faults: usize = 8;
pub const ra8_fake_mmio_max_faults: u8 = max_faults;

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

pub const PollHook = ?*const fn () void;
pub const WaitHook = ?*const fn (?*const volatile anyopaque, u32) void;

var s_faults: [max_faults]Fault = @splat(.{});
var s_poll_hook: PollHook = null;
var s_wait_hook: WaitHook = null;

fn internalFind(addr: usize) ?*Fault {
    if (addr == 0) return null;
    for (&s_faults) |*slot| {
        if (slot.addr == addr) return slot;
    }
    return null;
}

pub fn installHooks() void {
    hal.setFakeMmioHooks(.{
        .wait_eval = &ra8_fake_mmio_wait_eval,
        .poll = &ra8_fake_mmio_poll,
        .read_to_set32 = &ra8_fake_mmio_read_to_set32,
        .write1_clear32 = &ra8_fake_mmio_write1_clear32,
    });
}

fn internalArm(reg: ?*const volatile anyopaque, mode: Mode, arg: u32) Err {
    installHooks();
    const p = reg orelse return err.null_ptr;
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
    const target = slot orelse return err.no_mem;
    target.addr = addr;
    target.mode = mode;
    target.arg = arg;
    target.wait_seen = 0;
    return err.ok;
}

pub fn reset() void {
    installHooks();
    for (&s_faults) |*slot| {
        slot.* = .{};
    }
    s_poll_hook = null;
    s_wait_hook = null;
}

pub fn failWait(reg: ?*const volatile anyopaque) Err {
    return internalArm(reg, .fail, 0);
}

pub fn satisfyAfter(reg: ?*const volatile anyopaque, n: u32) Err {
    return internalArm(reg, .satisfy_after, n);
}

pub fn failNthWait(reg: ?*const volatile anyopaque, n: u32) Err {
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

pub fn setPollHook(hook: PollHook) void {
    installHooks();
    s_poll_hook = hook;
}

pub fn setWaitHook(hook: WaitHook) void {
    installHooks();
    s_wait_hook = hook;
}

pub const ra8_fake_mmio_reset = reset;
pub const ra8_fake_mmio_fail_wait = failWait;
pub const ra8_fake_mmio_satisfy_after = satisfyAfter;
pub const ra8_fake_mmio_fail_nth_wait = failNthWait;
pub const ra8_fake_mmio_set_poll_hook = setPollHook;
pub const ra8_fake_mmio_set_wait_hook = setWaitHook;

// W5C boundary: externally linked by `libs/hal/ra8_hal/src/hal_common.zig`.
pub fn ra8_fake_mmio_wait_eval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool {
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

// W5C boundary: externally linked by `libs/hal/ra8_hal/src/hal_common.zig`.
pub fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool {
    if (s_poll_hook) |hook| {
        hook();
    }
    const addr = @intFromPtr(reg);
    const slot = internalFind(addr) orelse return flag_set;
    return internalArmedEval(slot, iter);
}

// W5C boundary: externally linked by `libs/hal/ra8_hal/src/direct/ipc_sem_ring.zig`.
pub fn ra8_fake_mmio_read_to_set32(reg: ?*volatile u32, set_mask: u32) u32 {
    const r = reg orelse return 0;
    if (s_poll_hook) |hook| {
        hook();
    }
    const prev = r.*;
    r.* = prev | set_mask;
    return prev;
}

// W5C boundary: externally linked by `libs/hal/ra8_hal/src/direct/ipc_sem_ring.zig`.
pub fn ra8_fake_mmio_write1_clear32(reg: ?*volatile u32, w1c_mask: u32, value: u32) void {
    const r = reg orelse return;
    const prev = r.*;
    r.* = (prev & ~(value & w1c_mask)) | (value & ~w1c_mask);
}
