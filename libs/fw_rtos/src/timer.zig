//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static hashed SysTick timer wheel and Cortex-M SysTick reload arithmetic.
//! Zero heap allocation; O(1) insert, cancel, and per-tick bucket scan.

const cfg_mod = @import("config.zig");

const TimerId = cfg_mod.TimerId;
const invalid_timer_id = cfg_mod.invalid_timer_id;
const RtosError = cfg_mod.RtosError;
/// Maximum 24-bit reload value accepted by ARMv8-M `SYST_RVR`.
pub const systick_reload_max: u32 = 0x00FF_FFFF;

/// Pure SysTick reload computation: `cpuclk_hz / tick_hz - 1`.
/// Rejects zero inputs, clocks slower than `tick_hz`, and reloads exceeding
/// the architectural 24-bit `SYST_RVR` range.
pub fn systickReloadFor(cpuclk_hz: u32, tick_hz: u32) RtosError!u32 {
    if (cpuclk_hz == 0 or tick_hz == 0) return RtosError.InvalidArg;
    if (cpuclk_hz < tick_hz) return RtosError.InvalidArg;
    const cycles_per_tick = cpuclk_hz / tick_hz;
    const reload = cycles_per_tick - 1;
    if (reload > systick_reload_max) return RtosError.OutOfRange;
    return reload;
}

pub const TimerCallback = *const fn (arg: usize, now_ticks: u64) void;

pub const TimerSlot = struct {
    id: TimerId = invalid_timer_id,
    allocated: bool = false,
    active: bool = false,
    pending_fire: bool = false,
    periodic: bool = false,
    period_ticks: u32 = 0,
    expire_tick: u64 = 0,
    callback: ?TimerCallback = null,
    arg: usize = 0,
    bucket: usize = 0,
    prev: TimerId = invalid_timer_id,
    next: TimerId = invalid_timer_id,
    fire_count: u64 = 0,
};

/// Static hashed timer wheel over `cfg.timer_wheel_slots` buckets.
pub fn TimerWheel(comptime cfg: cfg_mod.KernelConfig) type {
    comptime cfg.validate();

    const slot_mask: usize = cfg.timer_wheel_slots - 1;

    return struct {
        const Self = @This();

        now_ticks: u64 = 0,
        slots: [cfg.max_timers]TimerSlot = @splat(.{}),
        buckets: [cfg.timer_wheel_slots]TimerId =
            @splat(invalid_timer_id),

        pub fn init() Self {
            var self = Self{};
            for (&self.slots, 0..) |*slot, idx| {
                slot.id = @intCast(idx);
            }
            return self;
        }

        pub fn create(
            self: *Self,
            period_ticks: u32,
            periodic: bool,
            callback: ?TimerCallback,
            arg: usize,
        ) RtosError!TimerId {
            if (periodic and period_ticks == 0) return RtosError.InvalidArg;
            for (&self.slots) |*slot| {
                if (!slot.allocated) {
                    slot.* = .{
                        .id = slot.id,
                        .allocated = true,
                        .active = false,
                        .periodic = periodic,
                        .period_ticks = period_ticks,
                        .expire_tick = 0,
                        .callback = callback,
                        .arg = arg,
                    };
                    return slot.id;
                }
            }
            return RtosError.OutOfSlots;
        }

        pub fn start(self: *Self, id: TimerId, delay_ticks: u32) RtosError!void {
            if (id >= cfg.max_timers or !self.slots[id].allocated) {
                return RtosError.InvalidArg;
            }
            const delay = if (delay_ticks == 0) self.slots[id].period_ticks else delay_ticks;
            if (delay == 0) return RtosError.InvalidArg;

            if (self.slots[id].active) {
                self.unlink(id);
            }
            self.slots[id].pending_fire = false;
            const expire = self.now_ticks + @as(u64, delay);
            self.insert(id, expire);
        }

        pub fn stop(self: *Self, id: TimerId) RtosError!void {
            if (id >= cfg.max_timers or !self.slots[id].allocated) {
                return RtosError.InvalidArg;
            }
            self.slots[id].pending_fire = false;
            if (self.slots[id].active) {
                self.unlink(id);
            }
        }

        pub fn destroy(self: *Self, id: TimerId) RtosError!void {
            if (id >= cfg.max_timers or !self.slots[id].allocated) {
                return RtosError.InvalidArg;
            }
            self.slots[id].pending_fire = false;
            if (self.slots[id].active) {
                self.unlink(id);
            }
            self.slots[id].allocated = false;
            self.slots[id].periodic = false;
            self.slots[id].period_ticks = 0;
            self.slots[id].callback = null;
        }

        pub fn fireCount(self: *const Self, id: TimerId) RtosError!u64 {
            if (id >= cfg.max_timers or !self.slots[id].allocated) {
                return RtosError.InvalidArg;
            }
            return self.slots[id].fire_count;
        }

        pub fn isActive(self: *const Self, id: TimerId) bool {
            if (id >= cfg.max_timers or !self.slots[id].allocated) return false;
            return self.slots[id].active;
        }

        /// Advance the wheel by one tick and fire all timers expiring at the new tick.
        /// Returns the number of timers that expired on this tick.
        pub fn advanceTick(self: *Self) u32 {
            self.now_ticks += 1;
            const bidx: usize = @intCast(self.now_ticks & slot_mask);

            // Collect expiring timers first so callbacks may safely start/stop timers.
            var expired_ids: [cfg.max_timers]TimerId = undefined;
            var expired_len: usize = 0;

            var cur = self.buckets[bidx];
            while (cur != invalid_timer_id) {
                const next = self.slots[cur].next;
                if (self.slots[cur].expire_tick <= self.now_ticks) {
                    self.unlink(cur);
                    self.slots[cur].pending_fire = true;
                    expired_ids[expired_len] = cur;
                    expired_len += 1;
                }
                cur = next;
            }

            var fired: u32 = 0;
            for (expired_ids[0..expired_len]) |tid| {
                const slot = &self.slots[tid];
                if (!slot.allocated or !slot.pending_fire) continue;
                slot.pending_fire = false;
                slot.fire_count += 1;
                fired += 1;
                const cb = slot.callback;
                const arg = slot.arg;
                if (slot.periodic and slot.period_ticks > 0) {
                    self.insert(tid, self.now_ticks + @as(u64, slot.period_ticks));
                }
                if (cb) |func| {
                    func(arg, self.now_ticks);
                }
            }

            return fired;
        }

        fn insert(self: *Self, id: TimerId, expire_tick: u64) void {
            const bidx: usize = @intCast(expire_tick & slot_mask);
            const head = self.buckets[bidx];
            self.slots[id].active = true;
            self.slots[id].expire_tick = expire_tick;
            self.slots[id].bucket = bidx;
            self.slots[id].prev = invalid_timer_id;
            self.slots[id].next = head;
            if (head != invalid_timer_id) {
                self.slots[head].prev = id;
            }
            self.buckets[bidx] = id;
        }

        fn unlink(self: *Self, id: TimerId) void {
            const slot = &self.slots[id];
            const prev = slot.prev;
            const next = slot.next;
            if (prev != invalid_timer_id) {
                self.slots[prev].next = next;
            } else {
                self.buckets[slot.bucket] = next;
            }
            if (next != invalid_timer_id) {
                self.slots[next].prev = prev;
            }
            slot.prev = invalid_timer_id;
            slot.next = invalid_timer_id;
            slot.active = false;
        }
    };
}
