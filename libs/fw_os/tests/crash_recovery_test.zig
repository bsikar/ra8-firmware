//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "CrashRecovery initializes uninitialized NOINIT SRAM garbage cleanly on cold boot" {
    var block: os.NoinitCrashBlock = undefined;
    @memset(std.mem.asBytes(&block), 0xA5);
    try testing.expect(!block.isValid());

    var rec = os.CrashRecovery.init(&block, .{ .max_boot_loops = 3, .healthy_uptime_ms = 10_000 });
    const d0 = rec.onBoot(.power_on, false);
    try testing.expect(d0.cold_boot_initialized);
    try testing.expectEqual(os.BootMode.normal, d0.mode);
    try testing.expectEqual(os.SafeModeReason.none, d0.reason);
    try testing.expectEqual(@as(u16, 1), d0.consecutive_boot_loops);
    try testing.expect(block.isValid());

    // Reaching healthy uptime clears consecutive boot-loop counter.
    try testing.expect(!rec.tickHealthy(5_000));
    try testing.expect(rec.tickHealthy(5_000));
    try testing.expectEqual(@as(u16, 0), block.boot_attempts);
}

test "CrashRecovery trips safe-mode shell on boot-loop threshold and retains crash registers" {
    var block = os.NoinitCrashBlock{};
    var rec = os.CrashRecovery.init(&block, .{ .max_boot_loops = 3, .healthy_uptime_ms = 15_000 });

    // Boot 1 -> crashes in reader app before healthy uptime.
    try testing.expectEqual(os.BootMode.normal, rec.onBoot(.power_on, false).mode);
    rec.recordFault(.{
        .reason = .hard_fault,
        .pc = 0x0204_1234,
        .lr = 0x0204_1001,
        .cfsr = 0x0000_8200,
        .hfsr = 0x4000_0000,
        .mmfar = 0x0000_0000,
        .bfar = 0xDEAD_BEEF,
        .uptime_ms = 420,
        .app_id = "reader",
        .panic_msg = "index out of bounds",
    });

    // Boot 2 -> crashes again.
    try testing.expectEqual(os.BootMode.normal, rec.onBoot(.hard_fault, false).mode);
    rec.recordFault(.{
        .reason = .mem_manage,
        .pc = 0x0204_5678,
        .cfsr = 0x0000_0082,
        .app_id = "chess.fwapp",
        .panic_msg = "mpu violation",
    });

    // Boot 3 -> hits threshold (3) and enters safe-mode recovery shell!
    const d3 = rec.onBoot(.mem_manage, false);
    try testing.expectEqual(os.BootMode.safe_mode, d3.mode);
    try testing.expectEqual(os.SafeModeReason.boot_loop_threshold, d3.reason);
    try testing.expect(d3.has_crash_report);
    try testing.expectEqual(@as(u16, 2), block.crash_count);
    try testing.expectEqualStrings("chess.fwapp", block.lastAppId());
    try testing.expectEqualStrings("mpu violation", block.lastPanicMsg());

    var summary_buf: [160]u8 = undefined;
    const summary = rec.formatSummary(&summary_buf);
    try testing.expect(std.mem.indexOf(u8, summary, "SAFE MODE") != null);
    try testing.expect(std.mem.indexOf(u8, summary, "chess.fwapp") != null);
    try testing.expect(std.mem.indexOf(u8, summary, "0x02045678") != null);

    // Latched safe mode persists across software reset until recovery action clears it.
    const d4 = rec.onBoot(.software, false);
    try testing.expectEqual(os.BootMode.safe_mode, d4.mode);
    try testing.expectEqual(os.SafeModeReason.latched_safe_mode, d4.reason);

    try testing.expectEqual(os.RecoveryShellAction.disable_fwapp, rec.applyRecoveryAction(.disable_fwapp));
    try testing.expectEqual(os.BootMode.normal, rec.onBoot(.software, false).mode);
}

test "CrashRecovery triggers safe mode on repeated watchdog or manual recovery combo" {
    var block = os.NoinitCrashBlock{};
    var rec = os.CrashRecovery.init(&block, .{ .max_boot_loops = 4, .watchdog_safe_threshold = 2 });

    try testing.expectEqual(os.BootMode.normal, rec.onBoot(.watchdog, false).mode);
    const d_wdt = rec.onBoot(.watchdog, false);
    try testing.expectEqual(os.BootMode.safe_mode, d_wdt.mode);
    try testing.expectEqual(os.SafeModeReason.repeated_watchdog, d_wdt.reason);

    rec.clearSafeModeAndCounters();
    const d_manual = rec.onBoot(.user_recovery, true);
    try testing.expectEqual(os.BootMode.safe_mode, d_manual.mode);
    try testing.expectEqual(os.SafeModeReason.manual_combo, d_manual.reason);
}
