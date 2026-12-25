//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Backup SRAM (`VBTBKR[8..23]`) A/B CRC-32 persistent store and live
//! 32.768 kHz sub-clock oscillator-stop / fault monitor for `fw_drv_rtc`.
//!
//! Layout inside the 128-byte RA8P1 VBATT backup register file (`0x4001_ED00`):
//! - Words `0..4` (`+0x00..+0x13`): `Ra8Rtc` core retention header.
//! - Words `8..15` (`+0x20..+0x3F`): Slot A (`BackupPayload` + IEEE CRC-32).
//! - Words `16..23` (`+0x40..+0x5F`): Slot B (`BackupPayload` + IEEE CRC-32).

const std = @import("std");
const bus = @import("bus.zig");
const dst_engine = @import("dst_engine.zig");
const rtc = @import("rtc.zig");

pub const Error = bus.Error;

const slot_magic: u32 = 0x5242_4B32; // 'R','B','K','2'
const slot_a_byte_off: usize = rtc.regs.off_vbtbkr0 + 32; // words 8..15
const slot_b_byte_off: usize = rtc.regs.off_vbtbkr0 + 64; // words 16..23
const slot_words: usize = 8;

/// Persistent reading-streak, timezone, trim, and oscillator-fault record
/// stored across main rail power-off in VBATT-backed `VBTBKR`.
pub const BackupPayload = struct {
    streak_epoch_sec: i64 = 0,
    streak_day_index: u32 = 0,
    base_trim_ppm_tenths: i16 = 0,
    tz_std_offset_min: i16 = 0,
    tz_profile: dst_engine.DstProfile = .none,
    tz_dst_delta_min: u8 = 60,
    osc_fault_count: u16 = 0,
};

pub const BackupReadStatus = enum(u8) {
    ok = 0,
    recovered_fallback = 1,
    empty = 2,
    corrupt = 3,
    por_lost = 4,
};

pub const BackupReadResult = struct {
    status: BackupReadStatus,
    seq: u32 = 0,
    active_slot: u8 = 0,
    payload: BackupPayload = .{},
};

const SlotDecode = struct {
    present: bool = false,
    valid: bool = false,
    seq: u32 = 0,
    payload: BackupPayload = .{},
};

/// Dual-slot A/B IEEE CRC-32 backup SRAM store over `VBTBKR[8..23]`.
pub const BackupSramStore = struct {
    sysc_bus: bus.RegBus,

    pub fn init(sysc_bus: bus.RegBus) BackupSramStore {
        return .{ .sysc_bus = sysc_bus };
    }

    fn computeCrc(words: [7]u32) u32 {
        var bytes: [28]u8 = undefined;
        for (words, 0..) |w, i| {
            std.mem.writeInt(u32, bytes[i * 4 ..][0..4], w, .little);
        }
        return std.hash.Crc32.hash(&bytes);
    }

    fn enableAccess(self: *const BackupSramStore) Error!void {
        try self.sysc_bus.write16(rtc.regs.off_prcr, rtc.regs.prcr_unlock_lpm);
        errdefer self.sysc_bus.write16(rtc.regs.off_prcr, rtc.regs.prcr_lock_all) catch {};
        try self.sysc_bus.write8(rtc.regs.off_vbtber, rtc.regs.vbtber_vbae);
        try self.sysc_bus.write16(rtc.regs.off_prcr, rtc.regs.prcr_lock_all);
    }

    fn readSlot(self: *const BackupSramStore, base_off: usize) Error!SlotDecode {
        var raw: [slot_words]u32 = undefined;
        var all_zero = true;
        for (&raw, 0..) |*slot, i| {
            const v = try self.sysc_bus.read32(base_off + i * 4);
            slot.* = v;
            if (v != 0) all_zero = false;
        }
        if (all_zero) return .{ .present = false, .valid = false };
        if (raw[0] != slot_magic) return .{ .present = true, .valid = false };
        const expected = computeCrc(raw[0..7].*);
        if (raw[7] != expected) return .{ .present = true, .valid = false };

        const epoch_u64: u64 = (@as(u64, raw[3]) << 32) | @as(u64, raw[2]);
        const trim_u16: u16 = @truncate(raw[5] & 0xFFFF);
        const tz_off_u16: u16 = @truncate(raw[5] >> 16);
        const prof_raw: u8 = @truncate(raw[6] & 0xFF);
        const profile = std.enums.fromInt(dst_engine.DstProfile, prof_raw) orelse
            return .{ .present = true, .valid = false };

        return .{
            .present = true,
            .valid = true,
            .seq = raw[1],
            .payload = .{
                .streak_epoch_sec = @bitCast(epoch_u64),
                .streak_day_index = raw[4],
                .base_trim_ppm_tenths = @bitCast(trim_u16),
                .tz_std_offset_min = @bitCast(tz_off_u16),
                .tz_profile = profile,
                .tz_dst_delta_min = @truncate((raw[6] >> 8) & 0xFF),
                .osc_fault_count = @truncate(raw[6] >> 16),
            },
        };
    }

    /// Reads and validates both A/B slots, automatically recovering from a
    /// single-slot torn write or bit-flip using the intact alternate slot.
    pub fn load(self: *const BackupSramStore) Error!BackupReadResult {
        const bpsr = try self.sysc_bus.read8(rtc.regs.off_vbtbpsr);
        if ((bpsr & rtc.regs.vbtbpsr_vbporf) != 0) {
            return .{ .status = .por_lost };
        }
        try self.enableAccess();
        const a = try self.readSlot(slot_a_byte_off);
        const b = try self.readSlot(slot_b_byte_off);

        if (a.valid and b.valid) {
            const pick_a = a.seq >= b.seq;
            const win = if (pick_a) a else b;
            return .{
                .status = .ok,
                .seq = win.seq,
                .active_slot = if (pick_a) 0 else 1,
                .payload = win.payload,
            };
        }
        if (a.valid) {
            return .{
                .status = if (b.present) .recovered_fallback else .ok,
                .seq = a.seq,
                .active_slot = 0,
                .payload = a.payload,
            };
        }
        if (b.valid) {
            return .{
                .status = if (a.present) .recovered_fallback else .ok,
                .seq = b.seq,
                .active_slot = 1,
                .payload = b.payload,
            };
        }
        if (!a.present and !b.present) return .{ .status = .empty };
        return .{ .status = .corrupt };
    }

    /// Commits `payload` to the inactive A/B slot with an incremented sequence
    /// number and IEEE CRC-32 under `PRCR = 0xA502` protection.
    pub fn save(self: *const BackupSramStore, payload: BackupPayload) Error!u32 {
        try self.enableAccess();
        const a = try self.readSlot(slot_a_byte_off);
        const b = try self.readSlot(slot_b_byte_off);

        var next_seq: u32 = 1;
        var target_slot: u8 = 0;
        if (a.valid and b.valid) {
            if (a.seq >= b.seq) {
                next_seq = a.seq +% 1;
                target_slot = 1;
            } else {
                next_seq = b.seq +% 1;
                target_slot = 0;
            }
        } else if (a.valid) {
            next_seq = a.seq +% 1;
            target_slot = 1;
        } else if (b.valid) {
            next_seq = b.seq +% 1;
            target_slot = 0;
        }
        if (next_seq == 0) next_seq = 1;

        const epoch_u64: u64 = @bitCast(payload.streak_epoch_sec);
        const trim_u16: u16 = @bitCast(payload.base_trim_ppm_tenths);
        const tz_off_u16: u16 = @bitCast(payload.tz_std_offset_min);
        const w0_6 = [7]u32{
            slot_magic,
            next_seq,
            @truncate(epoch_u64 & 0xFFFF_FFFF),
            @truncate(epoch_u64 >> 32),
            payload.streak_day_index,
            @as(u32, trim_u16) | (@as(u32, tz_off_u16) << 16),
            @as(u32, @backingInt(payload.tz_profile)) |
                (@as(u32, payload.tz_dst_delta_min) << 8) |
                (@as(u32, payload.osc_fault_count) << 16),
        };
        const crc = computeCrc(w0_6);
        const target_off = if (target_slot == 0) slot_a_byte_off else slot_b_byte_off;

        try self.sysc_bus.write16(rtc.regs.off_prcr, rtc.regs.prcr_unlock_lpm);
        errdefer self.sysc_bus.write16(rtc.regs.off_prcr, rtc.regs.prcr_lock_all) catch {};
        try self.sysc_bus.write8(rtc.regs.off_vbtber, rtc.regs.vbtber_vbae);
        for (w0_6, 0..) |w, i| {
            try self.sysc_bus.write32(target_off + i * 4, w);
        }
        try self.sysc_bus.write32(target_off + 28, crc);
        try self.sysc_bus.write16(rtc.regs.off_prcr, rtc.regs.prcr_lock_all);
        return next_seq;
    }
};

pub const OscillatorFaults = struct {
    sosccr_stopped: bool = false,
    drive_mismatch: bool = false,
    clock_source_wrong: bool = false,
    counter_halted: bool = false,
    oscillator_stalled: bool = false,
    vbatt_por: bool = false,
    tamper_latched: bool = false,
    retention_corrupt: bool = false,
    backup_sram_corrupt: bool = false,

    pub fn any(self: OscillatorFaults) bool {
        return self.sosccr_stopped or
            self.drive_mismatch or
            self.clock_source_wrong or
            self.counter_halted or
            self.oscillator_stalled or
            self.vbatt_por or
            self.tamper_latched or
            self.retention_corrupt or
            self.backup_sram_corrupt;
    }
};

pub const RecoveryAction = enum(u8) {
    none = 0,
    reapply_drive_and_start = 1,
    cold_reinit_and_resync = 2,
    fallback_to_loco = 3,
};

pub const HealthReport = struct {
    faults: OscillatorFaults = .{},
    recommended_recovery: RecoveryAction = .none,
    retention_state: rtc.RetentionState = .valid,
    backup_status: BackupReadStatus = .empty,
    vbatt_status: rtc.VbattStatus = undefined,

    pub fn healthy(self: HealthReport) bool {
        return !self.faults.any();
    }
};

/// Live oscillator-stop, register-integrity, and VBATT backup SRAM fault monitor.
pub const OscillatorHealthMonitor = struct {
    probe_delay_ms: u32 = 20,
    probe_samples: u8 = 3,

    /// Inspects sub-clock control registers, live `R64CNT` progression, VBATT
    /// POR/tamper flags, core `VBTBKR[0..4]` CRC-32, and A/B `BackupSramStore` CRC-32.
    pub fn check(self: OscillatorHealthMonitor, drv: *rtc.Ra8Rtc) Error!HealthReport {
        const vbatt = try drv.readVbattStatus();
        const ret = try drv.checkBackupRetention();
        const store = BackupSramStore.init(drv.sysc_bus);
        const bk = try store.load();

        const sosccr = try drv.sysc_bus.read8(rtc.regs.off_sosccr);
        const somcr = try drv.sysc_bus.read8(rtc.regs.off_somcr);
        const rcr4 = try drv.rtc_bus.read8(rtc.regs.off_rcr4);
        const rcr2 = try drv.rtc_bus.read8(rtc.regs.off_rcr2);

        var faults = OscillatorFaults{
            .sosccr_stopped = (sosccr & rtc.regs.sosccr_sostp) != 0,
            .drive_mismatch = (somcr & 0x03) != @backingInt(drv.cfg.drive),
            .clock_source_wrong = (rcr4 & rtc.regs.rcr4_rcksel_loco) != 0,
            .counter_halted = (rcr2 & rtc.regs.rcr2_start) == 0,
            .vbatt_por = vbatt.por_detected,
            .tamper_latched = vbatt.hasTamper(),
            .retention_corrupt = (ret.state == .crc_mismatch or ret.state == .magic_mismatch),
            .backup_sram_corrupt = (bk.status == .corrupt),
        };

        if (!faults.sosccr_stopped and !faults.counter_halted) {
            const r64_start = try drv.rtc_bus.read8(rtc.regs.off_r64cnt);
            var advanced = false;
            var i: u8 = 0;
            while (i < self.probe_samples) : (i += 1) {
                drv.clock.delayMs(self.probe_delay_ms);
                const now = try drv.rtc_bus.read8(rtc.regs.off_r64cnt);
                if (now != r64_start) {
                    advanced = true;
                    break;
                }
            }
            if (!advanced) faults.oscillator_stalled = true;
        }

        const action: RecoveryAction = if (faults.oscillator_stalled)
            .fallback_to_loco
        else if (faults.vbatt_por or faults.retention_corrupt or faults.backup_sram_corrupt or faults.clock_source_wrong)
            .cold_reinit_and_resync
        else if (faults.sosccr_stopped or faults.drive_mismatch or faults.counter_halted)
            .reapply_drive_and_start
        else
            .none;

        return .{
            .faults = faults,
            .recommended_recovery = action,
            .retention_state = ret.state,
            .backup_status = bk.status,
            .vbatt_status = vbatt,
        };
    }

    /// Executes automated recovery for a detected oscillator/retention fault and
    /// increments `osc_fault_count` in the A/B backup SRAM store.
    pub fn attemptRecovery(self: OscillatorHealthMonitor, drv: *rtc.Ra8Rtc) Error!HealthReport {
        const before = try self.check(drv);
        if (before.healthy()) return before;

        const store = BackupSramStore.init(drv.sysc_bus);
        var payload = switch (before.backup_status) {
            .ok, .recovered_fallback => (try store.load()).payload,
            else => BackupPayload{},
        };
        payload.osc_fault_count +|= 1;

        if (before.faults.vbatt_por) {
            try drv.clearVbattFlags(true, 0);
        }
        _ = try drv.init();
        _ = try store.save(payload);
        return self.check(drv);
    }
};

const mock = @import("mock.zig");

test "BackupSramStore A/B CRC-32 persists metadata and recovers cleanly from torn-write corruption" {
    var sysc_hw = mock.MockSyscRegs{};
    sysc_hw.vbtbpsr &= ~rtc.regs.vbtbpsr_vbporf;

    const store = BackupSramStore.init(sysc_hw.busView());
    const empty = try store.load();
    try std.testing.expectEqual(BackupReadStatus.empty, empty.status);

    const p1 = BackupPayload{
        .streak_epoch_sec = 1_798_156_800,
        .streak_day_index = 20_812,
        .base_trim_ppm_tenths = -150,
        .tz_std_offset_min = -300,
        .tz_profile = .us,
        .tz_dst_delta_min = 60,
        .osc_fault_count = 0,
    };
    const s1 = try store.save(p1);
    try std.testing.expectEqual(@as(u32, 1), s1);

    var p2 = p1;
    p2.streak_epoch_sec += 86_400;
    p2.streak_day_index += 1;
    p2.osc_fault_count = 1;
    const s2 = try store.save(p2);
    try std.testing.expectEqual(@as(u32, 2), s2);

    const loaded = try store.load();
    try std.testing.expectEqual(BackupReadStatus.ok, loaded.status);
    try std.testing.expectEqual(@as(u32, 2), loaded.seq);
    try std.testing.expectEqual(@as(u8, 1), loaded.active_slot);
    try std.testing.expectEqual(p2.streak_day_index, loaded.payload.streak_day_index);
    try std.testing.expectEqual(@as(i16, -150), loaded.payload.base_trim_ppm_tenths);
    try std.testing.expectEqual(dst_engine.DstProfile.us, loaded.payload.tz_profile);

    sysc_hw.vbtbkr[18] ^= 0x0000_0040;
    const recovered = try store.load();
    try std.testing.expectEqual(BackupReadStatus.recovered_fallback, recovered.status);
    try std.testing.expectEqual(@as(u32, 1), recovered.seq);
    try std.testing.expectEqual(@as(u8, 0), recovered.active_slot);
    try std.testing.expectEqual(p1.streak_day_index, recovered.payload.streak_day_index);

    sysc_hw.vbtbkr[10] ^= 0x8000_0000;
    const corrupt = try store.load();
    try std.testing.expectEqual(BackupReadStatus.corrupt, corrupt.status);

    sysc_hw.vbtbpsr |= rtc.regs.vbtbpsr_vbporf;
    sysc_hw.vbtbkr = @splat(0);
    const por = try store.load();
    try std.testing.expectEqual(BackupReadStatus.por_lost, por.status);
}

test "OscillatorHealthMonitor detects live tick health, oscillator stop, stalled crystal, and recovers" {
    var rtc_hw = mock.MockRtcRegs{ .auto_tick_r64cnt = true };
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = rtc.Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    _ = try drv.init();
    try drv.setDateTime(.{ .year = 2026, .month = 12, .day = 25, .hour = 8, .minute = 0, .second = 0 });

    const mon = OscillatorHealthMonitor{ .probe_delay_ms = 10, .probe_samples = 2 };
    const ok_rep = try mon.check(&drv);
    try std.testing.expect(ok_rep.healthy());
    try std.testing.expectEqual(RecoveryAction.none, ok_rep.recommended_recovery);

    rtc_hw.auto_tick_r64cnt = false;
    const stall_rep = try mon.check(&drv);
    try std.testing.expect(!stall_rep.healthy());
    try std.testing.expect(stall_rep.faults.oscillator_stalled);
    try std.testing.expectEqual(RecoveryAction.fallback_to_loco, stall_rep.recommended_recovery);

    rtc_hw.auto_tick_r64cnt = true;
    sysc_hw.sosccr = rtc.regs.sosccr_sostp;
    sysc_hw.somcr = 0x00;
    const stop_rep = try mon.check(&drv);
    try std.testing.expect(stop_rep.faults.sosccr_stopped);
    try std.testing.expect(stop_rep.faults.drive_mismatch);
    try std.testing.expectEqual(RecoveryAction.reapply_drive_and_start, stop_rep.recommended_recovery);

    const post_rec = try mon.attemptRecovery(&drv);
    try std.testing.expect(post_rec.healthy());
    const store = BackupSramStore.init(sysc_hw.busView());
    const bk = try store.load();
    try std.testing.expectEqual(BackupReadStatus.ok, bk.status);
    try std.testing.expectEqual(@as(u16, 1), bk.payload.osc_fault_count);
}
