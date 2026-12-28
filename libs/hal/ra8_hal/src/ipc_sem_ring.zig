//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the IPC semaphore, NMI and ring functions (RA8FW-606).
//! `ra8_ipc_send_event` lives in `ipc.zig`. Freestanding Arm targets perform
//! direct volatile MMIO; hosted archive builds retain the `ra8_fake_mmio`
//! read-to-set / W1C compat seam for legacy host test harnesses.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const ipc = @import("internal/ipc_sem_ring.zig");

const tag = "IPC";

extern fn ra8_ipc_send_event(channel: u8, event_id: u8) u16;

var nmi_slot: ipc.NmiSlot = .{};

const hosted = builtin.os.tag != .freestanding;
const compat_seam = struct {
    extern fn ra8_fake_mmio_read_to_set32(reg: *volatile u32, set_mask: u32) u32;
    extern fn ra8_fake_mmio_write1_clear32(reg: *volatile u32, w1c_mask: u32, value: u32) void;
};
const sem_lock: u32 = 1;

fn isSem(addr: usize) bool {
    return addr >= ipc.base and addr < ipc.semAddr(ipc.sem_count);
}

const Hw = struct {
    pub fn read32(_: Hw, addr: usize) u32 {
        if (comptime hosted and !builtin.is_test) {
            if (isSem(addr)) {
                return compat_seam.ra8_fake_mmio_read_to_set32(@ptrFromInt(addr), sem_lock);
            }
        }
        return common.AbsMmio.read32(.{}, addr);
    }
    pub fn write32(_: Hw, addr: usize, value: u32) void {
        if (comptime hosted and !builtin.is_test) {
            if (isSem(addr)) {
                return compat_seam.ra8_fake_mmio_write1_clear32(@ptrFromInt(addr), sem_lock, value);
            }
        }
        common.AbsMmio.write32(.{}, addr, value);
    }
    /// DMB 0xF on Arm targets, no-op off-target.
    pub fn barrier(_: Hw) void {
        if (comptime builtin.cpu.arch.isArm()) asm volatile ("dmb 0xF" ::: .{ .memory = true });
    }
    pub fn sendEvent(_: Hw, channel: u8, event_id: u8) u16 {
        return ra8_ipc_send_event(channel, event_id);
    }
    pub const err = common.Log(tag).err;
};

export fn ra8_ipc_sem_try_take(sem_id: u8) u16 {
    return ipc.semTryTake(Hw{}, sem_id);
}

export fn ra8_ipc_sem_take_timeout(sem_id: u8, max_spins: u16) u16 {
    return ipc.semTakeTimeout(Hw{}, sem_id, max_spins);
}

export fn ra8_ipc_sem_release(sem_id: u8) u16 {
    return ipc.semRelease(Hw{}, sem_id);
}

export fn ra8_ipc_sem_is_locked(sem_id: u8, out_locked: ?*bool) u16 {
    return ipc.semIsLocked(Hw{}, sem_id, out_locked);
}

export fn ra8_ipc_nmi_send(unit: u8) u16 {
    return ipc.nmiSend(Hw{}, unit);
}

export fn ra8_ipc_nmi_clear(unit: u8) u16 {
    return ipc.nmiClear(Hw{}, unit);
}

export fn ra8_ipc_nmi_get_status(unit: u8, out_pending: ?*bool) u16 {
    return ipc.nmiGetStatus(Hw{}, unit, out_pending);
}

export fn ra8_ipc_attach_nmi_handler(func: ?ipc.NmiFn, ctx: ?*anyopaque) u16 {
    nmi_slot = .{ .func = func, .ctx = ctx };
    return ipc.ok;
}

export fn ra8_ipc_dispatch_nmi(unit: u8) void {
    ipc.dispatchNmi(Hw{}, &nmi_slot, unit);
}

export fn ra8_ipc_ring_init(ring: ?*ipc.Ring) u16 {
    return ipc.ringInit(Hw{}, ring);
}

export fn ra8_ipc_ring_produce(ring: ?*ipc.Ring, payload: u32) u16 {
    return ipc.ringProduce(Hw{}, ring, payload);
}

export fn ra8_ipc_ring_consume(ring: ?*ipc.Ring, out_payload: ?*u32) u16 {
    return ipc.ringConsume(Hw{}, ring, out_payload);
}

export fn ra8_ipc_ring_is_empty(ring: ?*const ipc.Ring, out_empty: ?*bool) u16 {
    return ipc.ringIsEmpty(Hw{}, ring, out_empty);
}

export fn ra8_ipc_ring_is_full(ring: ?*const ipc.Ring, out_full: ?*bool) u16 {
    return ipc.ringIsFull(Hw{}, ring, out_full);
}
