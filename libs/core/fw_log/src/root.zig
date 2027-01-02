//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `fw_log`: structured ring-buffer kernel logger
//! (`RA8FW-1813`), persistent post-mortem crashdump recorder (`RA8FW-1814`),
//! and deterministic power-state governor with refcounted wake-locks (`RA8FW-1816`).

pub const ring_log = @import("ring_log.zig");
pub const crashdump = @import("crashdump.zig");
pub const power = @import("power.zig");
pub const ra8_mram_store = @import("ra8_mram_store.zig");

pub const RingLog = ring_log.RingLog;
pub const DefaultRingLog = ring_log.DefaultRingLog;
pub const CrashDump = crashdump.CrashDump;
pub const PowerGovernor = power.Governor;
pub const PowerState = power.PowerState;
pub const MramStore = ra8_mram_store.MramStore;
pub const XspiNorStore = ra8_mram_store.XspiNorStore;
pub const Ra8LpmAdapter = ra8_mram_store.Ra8LpmAdapter;

const std = @import("std");

test {
    std.testing.refAllDecls(@This());
}

const fw_log = @This();

const SimNorFlash = struct {
    data: [4096]u8 = @splat(0xFF),
    erase_count: usize = 0,
    write_count: usize = 0,
    enforce_nor_rules: bool = true,
    torn_write_limit: ?usize = null,

    fn eraseRegion(ctx: ?*anyopaque, offset: u32, len: usize) bool {
        const self: *SimNorFlash = @ptrCast(@alignCast(ctx.?));
        if (offset + len > self.data.len) return false;
        @memset(self.data[offset .. offset + len], 0xFF);
        self.erase_count += 1;
        return true;
    }

    fn eraseAll(ctx: ?*anyopaque) bool {
        const self: *SimNorFlash = @ptrCast(@alignCast(ctx.?));
        @memset(&self.data, 0xFF);
        self.erase_count += 1;
        return true;
    }

    fn writeBytes(ctx: ?*anyopaque, offset: u32, src: []const u8) bool {
        const self: *SimNorFlash = @ptrCast(@alignCast(ctx.?));
        if (offset + src.len > self.data.len) return false;
        const limit = if (self.torn_write_limit) |n| @min(n, src.len) else src.len;
        for (0..limit) |i| {
            const dst = &self.data[offset + i];
            if (self.enforce_nor_rules) {
                // Real NOR flash can only clear 1-bits to 0-bits without erase.
                if ((dst.* & src[i]) != src[i]) return false;
                dst.* &= src[i];
            } else {
                dst.* = src[i];
            }
        }
        self.write_count += 1;
        return limit == src.len;
    }

    fn readBytes(ctx: ?*anyopaque, offset: u32, out: []u8) bool {
        const self: *SimNorFlash = @ptrCast(@alignCast(ctx.?));
        if (offset + out.len > self.data.len) return false;
        @memcpy(out, self.data[offset .. offset + out.len]);
        return true;
    }

    fn crashStorage(self: *SimNorFlash) fw_log.crashdump.Storage {
        return .{
            .ctx = self,
            .capacity = self.data.len,
            .eraseFn = eraseAll,
            .writeFn = writeBytes,
            .readFn = readBytes,
        };
    }

    fn logSink(self: *SimNorFlash) fw_log.ring_log.FlashSink {
        return .{
            .ctx = self,
            .eraseFn = eraseRegion,
            .writeFn = writeBytes,
        };
    }
};

test "fault capture persists across simulated reboot and clears after recovery" {
    var crash_flash = SimNorFlash{};
    var log_flash = SimNorFlash{};

    // --- Boot 1: runtime logging followed by a BusFault panic ---
    {
        var logger = fw_log.RingLog(16).init(.info);
        logger.setSubsystemLevel(.driver, .debug);
        _ = logger.log(10_000, .info, .kernel, 0, "ra8d2 boot #1");
        _ = logger.log(25_000, .debug, .driver, 3, "ospi flash probed");
        _ = logger.log(99_500, .err, .mem, 7, "precise bus fault at 0x60000004");

        const flush_res = try logger.panicFlush(log_flash.logSink(), 0, 2048);
        try std.testing.expectEqual(@as(u32, 3), flush_res.entries_written);

        var dump = fw_log.CrashDump{
            .boot_count = 1,
            .uptime_us = 99_500,
            .active_task_id = 7,
            .exc_number = 5,
            .fault_kind = .bus_fault,
            .regs = .{
                .r = .{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0, 0, 0, 0, 0xCC },
                .sp = 0x2200_4F80,
                .lr = 0x0200_1101,
                .pc = 0x0200_1488,
                .xpsr = 0x2100_0000,
                .msp = 0x2200_1000,
                .psp = 0x2200_4F80,
                .exc_return = 0xFFFF_FFFD,
            },
            .fault = .{
                .cfsr = (1 << 9) | (1 << 15),
                .hfsr = 1 << 30,
                .bfar = 0x6000_0004,
            },
        };
        dump.setTaskName("ospi_io");
        const stack_frame = [_]u8{
            0x01, 0x11, 0x00, 0x02,
            0x88, 0x14, 0x00, 0x02,
            0x00, 0x00, 0x00, 0x21,
            0xEF, 0xBE, 0xAD, 0xDE,
        };
        dump.setStackSlice(0x2200_4F80, &stack_frame);

        _ = try fw_log.crashdump.recordToStorage(crash_flash.crashStorage(), &dump);
    }

    // --- Boot 2: fresh RAM state recovers flash crashdump and panic logs ---
    {
        try std.testing.expect(fw_log.crashdump.hasValidDump(crash_flash.crashStorage()));
        const recovered = try fw_log.crashdump.loadFromStorage(crash_flash.crashStorage());
        try std.testing.expectEqual(@as(u32, 1), recovered.boot_count);
        try std.testing.expectEqual(fw_log.crashdump.FaultKind.bus_fault, recovered.fault_kind);
        try std.testing.expectEqual(@as(u16, 7), recovered.active_task_id);
        try std.testing.expectEqualStrings("ospi_io", recovered.taskName());
        try std.testing.expectEqual(@as(u32, 0x6000_0004), recovered.fault.bfar);
        try std.testing.expectEqual(@as(usize, 16), recovered.stackSlice().len);

        var recovered_logs: [16]fw_log.ring_log.Entry = undefined;
        const summary = try fw_log.ring_log.parseFlushed(&log_flash.data, &recovered_logs);
        try std.testing.expectEqual(@as(u32, 3), summary.total_entries);
        try std.testing.expectEqualStrings("precise bus fault at 0x60000004", recovered_logs[2].message());

        try fw_log.crashdump.clearStorage(crash_flash.crashStorage());
        try std.testing.expect(!fw_log.crashdump.hasValidDump(crash_flash.crashStorage()));
    }
}

test "torn flash write during power loss is safely rejected on reboot" {
    var crash_flash = SimNorFlash{ .torn_write_limit = 120 };
    var dump = fw_log.CrashDump{
        .boot_count = 2,
        .uptime_us = 5_000,
        .fault_kind = .hard_fault,
    };
    dump.setTaskName("shell");
    dump.setStackSlice(0x2200_2000, &[_]u8{ 0xAA, 0xBB, 0xCC, 0xDD });

    try std.testing.expectError(error.WriteFailed, fw_log.crashdump.recordToStorage(crash_flash.crashStorage(), &dump));
    try std.testing.expect(!fw_log.crashdump.hasValidDump(crash_flash.crashStorage()));
}

test "power governor wake-lock lifecycle across deep sleep and wake recovery" {
    var gov = try fw_log.PowerGovernor.init(.{
        .light_sleep_idle_us = 5_000,
        .deep_sleep_idle_us = 50_000,
        .hibernation_idle_us = 500_000,
    }, .{}, 0);

    const flash_lock = try gov.registerLock("flash_write", .active);
    const uart_lock = try gov.registerLock("uart_rx", .light_sleep);

    // While flash write holds an Active lock, long idle must stay Active.
    _ = try gov.acquire(flash_lock, 1_000);
    try std.testing.expectEqual(fw_log.PowerState.active, gov.stepIdle(100_000, 99_000).current);

    // Release flash lock while UART holds LightSleep ceiling -> enters LightSleep only.
    _ = try gov.acquire(uart_lock, 100_000);
    _ = try gov.release(flash_lock, 100_000);
    const light = gov.stepIdle(160_000, 60_000);
    try std.testing.expect(light.transitioned);
    try std.testing.expectEqual(fw_log.PowerState.light_sleep, light.current);

    // Release UART lock -> next idle step enters DeepSleep.
    _ = try gov.release(uart_lock, 160_000);
    const deep = gov.stepIdle(220_000, 60_000);
    try std.testing.expect(deep.transitioned);
    try std.testing.expectEqual(fw_log.PowerState.deep_sleep, deep.current);

    // Acquiring an Active wake-lock while in DeepSleep immediately wakes governor to Active.
    _ = try gov.acquire(flash_lock, 300_000);
    try std.testing.expectEqual(fw_log.PowerState.active, gov.state);
    try std.testing.expectEqual(fw_log.power.WakeReason.wake_lock, gov.last_wake_reason);
    try std.testing.expectEqual(@as(u64, 80_000), gov.residencyUs(.deep_sleep));
}
