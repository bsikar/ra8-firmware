//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Watchdog-supervisor policy core: the registry shape, the deadline
//! arithmetic and the refresh verdict, with no ThreadX and no C ABI in sight.
//! `fw_wdt_supervisor_abi.zig` owns the exported symbols, the module state and
//! the kernel seam; everything decidable without a kernel lives here so it can
//! be tested as plain values.

const std = @import("std");

/// Max simultaneously registered threads (`k_ra8_wdt_sup_max_threads`).
pub const max_threads: u8 = 8;
/// Max bytes, NUL included, kept for a thread name (`k_ra8_wdt_sup_name_max`).
pub const name_max: usize = 16;
/// Sentinel written to `*out_handle` on a failed registration.
pub const handle_invalid: u8 = 0xFF;
/// Smallest supervisor stack the config gate accepts, in bytes.
pub const min_stack_bytes: u32 = 512;
/// Highest legal ThreadX priority.
const max_priority: u32 = 31;
/// Default kernel tick, in milliseconds: a 1 kHz tick.
pub const default_tick_ms: u32 = 1;

/// Slot tag: empty.
const slot_free: u8 = 0;
/// Slot tag: registered.
const slot_used: u8 = 1;

/// One row of the registry. Module-private in the C too, so the layout is not
/// part of the ABI; it stays `extern` only to keep the field order readable.
pub const Slot = extern struct {
    state: u8 = slot_free,
    name: [name_max]u8 = @splat(0),
    deadline_ms: u32 = 0,
    last_checkin_ms: u32 = 0,
};

/// Which of the two config errors the gate reports.
pub const CfgFault = enum { null_ptr, invalid_arg };

/// The config fields the gate actually reads, lifted out of the C struct so the
/// gate is testable without a pointer.
pub const CfgView = struct {
    has_stack: bool,
    stack_size_bytes: u32,
    priority: u32,
    refresh_period_ms: u32,
};

/// Validate the public configuration block.
///
/// Guard order is the contract: a missing block and a missing stack both report
/// `null_ptr`, then stack size, then period, then priority.
pub fn validateCfg(cfg: ?CfgView) ?CfgFault {
    const view = cfg orelse return .null_ptr;
    if (!view.has_stack) return .null_ptr;
    if (view.stack_size_bytes < min_stack_bytes) return .invalid_arg;
    if (view.refresh_period_ms == 0) return .invalid_arg;
    if (view.priority > max_priority) return .invalid_arg;
    return null;
}

/// True when `now - last_checkin` has run past `deadline`.
///
/// Wrapping subtraction, exactly as the C's unsigned arithmetic: correct for
/// any real gap below 2^31 ms (~24.8 days).
fn isOverdue(now: u32, last_checkin: u32, deadline: u32) bool {
    const gap = now -% last_checkin;
    return gap > deadline;
}

/// Copy at most `name_max - 1` bytes of a NUL-terminated name, zero-filling the
/// rest so the stored name is always terminated.
pub fn copyName(dst: *[name_max]u8, name: [*:0]const u8) void {
    @memset(dst, 0);
    var k: usize = 0;
    while (k < name_max - 1) : (k += 1) {
        const ch = name[k];
        if (ch == 0) break;
        dst[k] = ch;
    }
}

/// What one supervisor tick concluded about the registry.
pub const Verdict = struct {
    any_present: bool,
    all_alive: bool,

    /// Refresh only when at least one thread is registered and every registered
    /// thread is inside its deadline. Zero workers deliberately does NOT kick
    /// the dog: the supervisor would otherwise mask a degenerate config.
    pub fn willRefresh(self: Verdict) bool {
        return self.any_present and self.all_alive;
    }
};

/// The statically-allocated check-in registry.
pub const Registry = extern struct {
    slots: [max_threads]Slot = @splat(.{}),

    /// Return every slot to the free state.
    pub fn clear(self: *Registry) void {
        self.* = .{};
    }

    /// Index of the first free slot, or null when the registry is full.
    pub fn findFree(self: *const Registry) ?u8 {
        var i: u8 = 0;
        while (i < max_threads) : (i += 1) {
            if (self.slots[i].state == slot_free) return i;
        }
        return null;
    }

    /// Populate a free slot, priming the check-in stamp to `now` so the first
    /// tick cannot call a freshly registered thread overdue.
    pub fn fill(self: *Registry, idx: u8, name: [*:0]const u8, deadline_ms: u32, now: u32) void {
        const slot = &self.slots[idx];
        slot.state = slot_used;
        slot.deadline_ms = deadline_ms;
        slot.last_checkin_ms = now;
        copyName(&slot.name, name);
    }

    /// True when `handle` names a registered slot.
    pub fn isRegistered(self: *const Registry, handle: u8) bool {
        if (handle >= max_threads) return false;
        return self.slots[handle].state == slot_used;
    }

    /// Number of registered slots.
    pub fn used(self: *const Registry) u8 {
        var count: u8 = 0;
        var i: u8 = 0;
        while (i < max_threads) : (i += 1) {
            if (self.slots[i].state == slot_used) count += 1;
        }
        return count;
    }

    /// Walk the registry once and decide whether this tick refreshes the WDT.
    /// Stops at the first overdue slot, as the C loop does.
    pub fn verdict(self: *const Registry, now: u32) Verdict {
        var result = Verdict{ .any_present = false, .all_alive = true };
        var i: u8 = 0;
        while (i < max_threads) : (i += 1) {
            const slot = self.slots[i];
            if (slot.state != slot_used) continue;
            result.any_present = true;
            if (isOverdue(now, slot.last_checkin_ms, slot.deadline_ms)) {
                result.all_alive = false;
                break;
            }
        }
        return result;
    }
};

comptime {
    std.debug.assert(@offsetOf(Slot, "state") == 0);
    std.debug.assert(@offsetOf(Slot, "name") == 1);
    std.debug.assert(name_max == 16);
    std.debug.assert(max_threads == 8);
}

// --- tests ---

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const core = @import("root.zig");

    fn goodCfg() core.CfgView {
        return .{
            .has_stack = true,
            .stack_size_bytes = 1024,
            .priority = 4,
            .refresh_period_ms = 50,
        };
    }

    test "validateCfg accepts a populated block" {
        try std.testing.expect(core.validateCfg(goodCfg()) == null);
    }

    test "validateCfg reports null_ptr for a missing block" {
        try std.testing.expectEqual(core.CfgFault.null_ptr, core.validateCfg(null).?);
    }

    test "validateCfg reports null_ptr for a missing stack" {
        var cfg = goodCfg();
        cfg.has_stack = false;
        try std.testing.expectEqual(core.CfgFault.null_ptr, core.validateCfg(cfg).?);
    }

    test "validateCfg reports invalid_arg below the stack floor" {
        var cfg = goodCfg();
        cfg.stack_size_bytes = core.min_stack_bytes - 1;
        try std.testing.expectEqual(core.CfgFault.invalid_arg, core.validateCfg(cfg).?);
    }

    test "validateCfg accepts exactly the stack floor" {
        var cfg = goodCfg();
        cfg.stack_size_bytes = core.min_stack_bytes;
        try std.testing.expect(core.validateCfg(cfg) == null);
    }

    test "validateCfg reports invalid_arg for a zero period" {
        var cfg = goodCfg();
        cfg.refresh_period_ms = 0;
        try std.testing.expectEqual(core.CfgFault.invalid_arg, core.validateCfg(cfg).?);
    }

    test "validateCfg reports invalid_arg above the priority ceiling" {
        var cfg = goodCfg();
        cfg.priority = max_priority + 1;
        try std.testing.expectEqual(core.CfgFault.invalid_arg, core.validateCfg(cfg).?);
    }

    test "validateCfg accepts exactly the priority ceiling" {
        var cfg = goodCfg();
        cfg.priority = max_priority;
        try std.testing.expect(core.validateCfg(cfg) == null);
    }

    test "validateCfg checks the stack before the size" {
        var cfg = goodCfg();
        cfg.has_stack = false;
        cfg.stack_size_bytes = 0;
        try std.testing.expectEqual(core.CfgFault.null_ptr, core.validateCfg(cfg).?);
    }

    test "isOverdue is false inside the deadline" {
        try std.testing.expect(!isOverdue(100, 60, 50));
    }

    test "isOverdue is false exactly on the deadline" {
        try std.testing.expect(!isOverdue(110, 60, 50));
    }

    test "isOverdue is true one millisecond past the deadline" {
        try std.testing.expect(isOverdue(111, 60, 50));
    }

    test "isOverdue handles a zero deadline" {
        try std.testing.expect(!isOverdue(60, 60, 0));
        try std.testing.expect(isOverdue(61, 60, 0));
    }

    test "isOverdue survives a 32-bit wrap" {
        const last: u32 = 0xFFFF_FFF0;
        try std.testing.expect(!isOverdue(last +% 10, last, 50));
        try std.testing.expect(isOverdue(last +% 60, last, 50));
    }

    test "copyName copies a short name and terminates it" {
        var dst: [core.name_max]u8 = undefined;
        core.copyName(&dst, "worker");
        try std.testing.expectEqualStrings("worker", std.mem.sliceTo(&dst, 0));
        try std.testing.expectEqual(@as(u8, 0), dst[core.name_max - 1]);
    }

    test "copyName truncates at name_max - 1 bytes" {
        var dst: [core.name_max]u8 = undefined;
        core.copyName(&dst, "0123456789abcdefghij");
        try std.testing.expectEqualStrings("0123456789abcde", std.mem.sliceTo(&dst, 0));
        try std.testing.expectEqual(@as(u8, 0), dst[core.name_max - 1]);
    }

    test "copyName accepts an empty name" {
        var dst: [core.name_max]u8 = undefined;
        core.copyName(&dst, "");
        try std.testing.expectEqual(@as(usize, 0), std.mem.sliceTo(&dst, 0).len);
    }

    test "copyName zero-fills stale bytes" {
        var dst: [core.name_max]u8 = @splat('x');
        core.copyName(&dst, "ab");
        try std.testing.expectEqualStrings("ab", std.mem.sliceTo(&dst, 0));
        try std.testing.expectEqual(@as(u8, 0), dst[2]);
        try std.testing.expectEqual(@as(u8, 0), dst[core.name_max - 1]);
    }

    test "a fresh registry is empty" {
        var reg = core.Registry{};
        try std.testing.expectEqual(@as(u8, 0), reg.used());
        try std.testing.expectEqual(@as(u8, 0), reg.findFree().?);
    }

    test "fill marks a slot used and stamps the check-in" {
        var reg = core.Registry{};
        reg.fill(0, "io", 25, 1000);
        try std.testing.expectEqual(@as(u8, 1), reg.used());
        try std.testing.expect(reg.isRegistered(0));
        try std.testing.expectEqual(@as(u32, 25), reg.slots[0].deadline_ms);
        try std.testing.expectEqual(@as(u32, 1000), reg.slots[0].last_checkin_ms);
        try std.testing.expectEqualStrings("io", std.mem.sliceTo(&reg.slots[0].name, 0));
    }

    test "findFree walks past used slots" {
        var reg = core.Registry{};
        reg.fill(0, "a", 10, 0);
        reg.fill(1, "b", 10, 0);
        try std.testing.expectEqual(@as(u8, 2), reg.findFree().?);
    }

    test "findFree returns null when the registry is full" {
        var reg = core.Registry{};
        var i: u8 = 0;
        while (i < core.max_threads) : (i += 1) reg.fill(i, "w", 10, 0);
        try std.testing.expect(reg.findFree() == null);
        try std.testing.expectEqual(core.max_threads, reg.used());
    }

    test "isRegistered rejects an out-of-range handle" {
        var reg = core.Registry{};
        reg.fill(0, "a", 10, 0);
        try std.testing.expect(!reg.isRegistered(core.max_threads));
        try std.testing.expect(!reg.isRegistered(1));
    }

    test "clear returns every slot to free" {
        var reg = core.Registry{};
        reg.fill(3, "c", 10, 7);
        reg.clear();
        try std.testing.expectEqual(@as(u8, 0), reg.used());
        try std.testing.expectEqual(@as(u32, 0), reg.slots[3].last_checkin_ms);
    }

    test "an empty registry does not refresh" {
        const reg = core.Registry{};
        const verdict = reg.verdict(500);
        try std.testing.expect(!verdict.any_present);
        try std.testing.expect(verdict.all_alive);
        try std.testing.expect(!verdict.willRefresh());
    }

    test "one live thread refreshes" {
        var reg = core.Registry{};
        reg.fill(0, "a", 50, 100);
        const verdict = reg.verdict(140);
        try std.testing.expect(verdict.any_present);
        try std.testing.expect(verdict.all_alive);
        try std.testing.expect(verdict.willRefresh());
    }

    test "one overdue thread stops the refresh" {
        var reg = core.Registry{};
        reg.fill(0, "a", 50, 100);
        try std.testing.expect(!reg.verdict(151).willRefresh());
    }

    test "one overdue thread among live ones stops the refresh" {
        var reg = core.Registry{};
        reg.fill(0, "a", 50, 100);
        reg.fill(1, "b", 10, 100);
        reg.fill(2, "c", 50, 100);
        const verdict = reg.verdict(140);
        try std.testing.expect(verdict.any_present);
        try std.testing.expect(!verdict.all_alive);
        try std.testing.expect(!verdict.willRefresh());
    }

    test "a gap in the registry does not break the walk" {
        var reg = core.Registry{};
        reg.fill(5, "late", 50, 100);
        try std.testing.expect(reg.verdict(120).willRefresh());
    }

    test "every registered thread is checked against its own deadline" {
        var reg = core.Registry{};
        reg.fill(0, "fast", 10, 100);
        reg.fill(1, "slow", 1000, 100);
        try std.testing.expect(reg.verdict(109).willRefresh());
        try std.testing.expect(!reg.verdict(111).willRefresh());
    }

    test "the verdict survives a wrapping clock" {
        var reg = core.Registry{};
        const last: u32 = 0xFFFF_FF00;
        reg.fill(0, "a", 500, last);
        try std.testing.expect(reg.verdict(last +% 400).willRefresh());
        try std.testing.expect(!reg.verdict(last +% 600).willRefresh());
    }
};
