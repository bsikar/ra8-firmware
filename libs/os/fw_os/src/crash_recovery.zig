//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NOINIT SRAM boot-loop counter, retained crash telemetry (256-byte CRC-32
//! protected block matching `NOINIT_CRASHLOG`), and safe-mode recovery shell
//! trigger. Zero heap, freestanding Cortex-M85 ready.

const std = @import("std");

pub const CRASH_BLOCK_MAGIC: u32 = 0x474F4C43; // "CLOG" LE
pub const CRASH_BLOCK_VERSION: u16 = 1;
pub const CRASH_BLOCK_SIZE: usize = 256;

pub const ResetReason = enum(u8) {
    power_on = 0,
    software = 1,
    watchdog = 2,
    hard_fault = 3,
    mem_manage = 4,
    bus_fault = 5,
    usage_fault = 6,
    brownout = 7,
    fwapp_fault = 8,
    user_recovery = 9,
};

pub const BootMode = enum(u8) {
    normal = 0,
    safe_mode = 1,
};

pub const SafeModeReason = enum(u8) {
    none = 0,
    boot_loop_threshold = 1,
    repeated_watchdog = 2,
    manual_combo = 3,
    latched_safe_mode = 4,
};

pub const RecoveryShellAction = enum(u8) {
    none = 0,
    reboot_normal = 1,
    disable_fwapp = 2,
    reset_settings = 3,
    enter_usb_dfu = 4,
};

/// 256-byte CRC-32 protected block intended for `.noinit` SRAM retention across
/// warm resets, watchdogs, and Cortex-M85 faults.
pub const NoinitCrashBlock = extern struct {
    magic: u32 = 0,
    version: u16 = 0,
    flags: u16 = 0,
    boot_attempts: u16 = 0,
    crash_count: u16 = 0,
    last_reset_reason: u8 = 0,
    safe_mode_latched: u8 = 0,
    last_app_id_len: u8 = 0,
    last_panic_len: u8 = 0,
    fault_pc: u32 = 0,
    fault_lr: u32 = 0,
    fault_cfsr: u32 = 0,
    fault_hfsr: u32 = 0,
    fault_mmfar: u32 = 0,
    fault_bfar: u32 = 0,
    uptime_before_crash_ms: u64 = 0,
    last_app_id: [24]u8 = @splat(0),
    last_panic_msg: [128]u8 = @splat(0),
    reserved: [52]u8 = @splat(0),
    crc32: u32 = 0,

    comptime {
        if (@sizeOf(NoinitCrashBlock) != CRASH_BLOCK_SIZE) {
            @compileError("NoinitCrashBlock must be exactly 256 bytes");
        }
    }

    pub fn computeCrc(self: *const NoinitCrashBlock) u32 {
        const bytes = std.mem.asBytes(self);
        return std.hash.Crc32.hash(bytes[0 .. CRASH_BLOCK_SIZE - 4]);
    }

    pub fn isValid(self: *const NoinitCrashBlock) bool {
        if (self.magic != CRASH_BLOCK_MAGIC or self.version != CRASH_BLOCK_VERSION) return false;
        if (self.last_app_id_len > self.last_app_id.len) return false;
        if (self.last_panic_len > self.last_panic_msg.len) return false;
        return self.crc32 == self.computeCrc();
    }

    pub fn seal(self: *NoinitCrashBlock) void {
        self.magic = CRASH_BLOCK_MAGIC;
        self.version = CRASH_BLOCK_VERSION;
        self.crc32 = self.computeCrc();
    }

    pub fn lastAppId(self: *const NoinitCrashBlock) []const u8 {
        const n = @min(@as(usize, self.last_app_id_len), self.last_app_id.len);
        return self.last_app_id[0..n];
    }

    pub fn lastPanicMsg(self: *const NoinitCrashBlock) []const u8 {
        const n = @min(@as(usize, self.last_panic_len), self.last_panic_msg.len);
        return self.last_panic_msg[0..n];
    }

    pub fn resetReason(self: *const NoinitCrashBlock) ResetReason {
        return switch (self.last_reset_reason) {
            0 => .power_on,
            1 => .software,
            2 => .watchdog,
            3 => .hard_fault,
            4 => .mem_manage,
            5 => .bus_fault,
            6 => .usage_fault,
            7 => .brownout,
            8 => .fwapp_fault,
            9 => .user_recovery,
            else => .power_on,
        };
    }
};

pub const FaultRecord = struct {
    reason: ResetReason = .hard_fault,
    pc: u32 = 0,
    lr: u32 = 0,
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    uptime_ms: u64 = 0,
    app_id: []const u8 = "",
    panic_msg: []const u8 = "",
};

pub const BootPolicy = struct {
    max_boot_loops: u16 = 3,
    watchdog_safe_threshold: u16 = 2,
    healthy_uptime_ms: u32 = 15_000,
};

pub const BootDecision = struct {
    mode: BootMode = .normal,
    reason: SafeModeReason = .none,
    cold_boot_initialized: bool = false,
    consecutive_boot_loops: u16 = 0,
    has_crash_report: bool = false,
};

/// Boot-loop guard and crash-telemetry manager backed by a caller-owned
/// `NoinitCrashBlock` (placed in `.noinit` on MCU, or stack/static on host).
pub const CrashRecovery = struct {
    block: *NoinitCrashBlock,
    policy: BootPolicy = .{},
    mode: BootMode = .normal,
    safe_reason: SafeModeReason = .none,
    uptime_ms: u64 = 0,
    boot_confirmed_healthy: bool = false,

    pub fn init(block: *NoinitCrashBlock, policy: BootPolicy) CrashRecovery {
        return .{
            .block = block,
            .policy = policy,
        };
    }

    /// Call once early in startup before launching user apps.
    pub fn onBoot(self: *CrashRecovery, reset_reason: ResetReason, manual_combo_held: bool) BootDecision {
        var cold = false;
        if (!self.block.isValid()) {
            self.block.* = .{};
            cold = true;
        }

        self.block.boot_attempts +|= 1;
        self.block.last_reset_reason = @backingInt(reset_reason);

        var mode: BootMode = .normal;
        var safe_reason: SafeModeReason = .none;

        if (manual_combo_held) {
            mode = .safe_mode;
            safe_reason = .manual_combo;
        } else if (self.block.safe_mode_latched != 0) {
            mode = .safe_mode;
            safe_reason = .latched_safe_mode;
        } else if (reset_reason == .watchdog and self.block.boot_attempts >= self.policy.watchdog_safe_threshold) {
            mode = .safe_mode;
            safe_reason = .repeated_watchdog;
        } else if (self.block.boot_attempts >= self.policy.max_boot_loops) {
            mode = .safe_mode;
            safe_reason = .boot_loop_threshold;
        }

        if (mode == .safe_mode) {
            self.block.safe_mode_latched = 1;
        }

        self.block.seal();
        self.mode = mode;
        self.safe_reason = safe_reason;
        self.uptime_ms = 0;
        self.boot_confirmed_healthy = false;

        return .{
            .mode = mode,
            .reason = safe_reason,
            .cold_boot_initialized = cold,
            .consecutive_boot_loops = self.block.boot_attempts,
            .has_crash_report = (self.block.crash_count > 0),
        };
    }

    /// Advance healthy uptime counter; once `healthy_uptime_ms` elapses in normal
    /// mode, clears the boot-loop counter so future intentional reboots stay clean.
    pub fn tickHealthy(self: *CrashRecovery, dt_ms: u32) bool {
        self.uptime_ms +|= dt_ms;
        if (self.mode != .normal or self.boot_confirmed_healthy) return false;
        if (self.uptime_ms >= self.policy.healthy_uptime_ms) {
            self.confirmHealthyBoot();
            return true;
        }
        return false;
    }

    pub fn confirmHealthyBoot(self: *CrashRecovery) void {
        self.boot_confirmed_healthy = true;
        self.block.boot_attempts = 0;
        self.block.safe_mode_latched = 0;
        self.block.seal();
    }

    /// Record fault registers and message from a HardFault/MemManage/panic hook.
    pub fn recordFault(self: *CrashRecovery, info: FaultRecord) void {
        if (!self.block.isValid()) {
            self.block.* = .{};
        }
        self.block.crash_count +|= 1;
        self.block.last_reset_reason = @backingInt(info.reason);
        self.block.fault_pc = info.pc;
        self.block.fault_lr = info.lr;
        self.block.fault_cfsr = info.cfsr;
        self.block.fault_hfsr = info.hfsr;
        self.block.fault_mmfar = info.mmfar;
        self.block.fault_bfar = info.bfar;
        self.block.uptime_before_crash_ms = info.uptime_ms;

        self.block.last_app_id = @splat(0);
        const an = @min(info.app_id.len, self.block.last_app_id.len);
        @memcpy(self.block.last_app_id[0..an], info.app_id[0..an]);
        self.block.last_app_id_len = @intCast(an);

        self.block.last_panic_msg = @splat(0);
        const pn = @min(info.panic_msg.len, self.block.last_panic_msg.len);
        @memcpy(self.block.last_panic_msg[0..pn], info.panic_msg[0..pn]);
        self.block.last_panic_len = @intCast(pn);

        self.block.seal();
    }

    pub fn requestSafeModeNextBoot(self: *CrashRecovery) void {
        if (!self.block.isValid()) {
            self.block.* = .{};
        }
        self.block.safe_mode_latched = 1;
        self.block.seal();
    }

    pub fn clearSafeModeAndCounters(self: *CrashRecovery) void {
        self.block.boot_attempts = 0;
        self.block.safe_mode_latched = 0;
        self.block.seal();
        self.mode = .normal;
        self.safe_reason = .none;
    }

    /// Execute a recovery shell command, updating retained NOINIT state safely.
    pub fn applyRecoveryAction(self: *CrashRecovery, action: RecoveryShellAction) RecoveryShellAction {
        switch (action) {
            .none => {},
            .reboot_normal, .disable_fwapp, .reset_settings => {
                self.clearSafeModeAndCounters();
            },
            .enter_usb_dfu => {
                self.block.boot_attempts = 0;
                self.block.seal();
            },
        }
        return action;
    }

    /// Format a compact ASCII diagnostic banner for the safe-mode recovery shell.
    pub fn formatSummary(self: *const CrashRecovery, out: []u8) []const u8 {
        const app_str = if (self.block.lastAppId().len > 0) self.block.lastAppId() else "system";
        return std.fmt.bufPrint(
            out,
            "SAFE MODE reason={s} loops={d} crashes={d} app={s} pc=0x{x:0>8} cfsr=0x{x:0>8}",
            .{
                @tagName(self.safe_reason),
                self.block.boot_attempts,
                self.block.crash_count,
                app_str,
                self.block.fault_pc,
                self.block.fault_cfsr,
            },
        ) catch out[0..0];
    }
};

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

const testing = std.testing;
const os = @import("fw_os.zig");
