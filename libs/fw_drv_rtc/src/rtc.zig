//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig RA8P1 `ABS07-LR` 32.768 kHz RTC & VBATT backup-domain driver.
//!
//! Hardware contract (`bsikar/ra8-hardware` Rev 1.1 + RA8P1 HUM Ch 12 & Ch 26):
//! - Crystal: Abracon `ABS07-LR-32.768KHZ-6-1-T` (6.0 pF load, 2x 4.0 pF NP0 caps)
//!   on `P215/L17` (`XCIN`) and `P214/L16` (`XCOUT`), domain `+3V3_AON` (`VBATT` M16).
//! - Required drive: `SOMCR.SODRV = 0b10` (low-power mode 2).
//! - RTC MMIO base: `0x4020_2000`; System/CGC/VBATT MMIO base: `0x4001_E000`.
//! - Alarm scheduling enforces `fw_os.PowerPolicy` wake-source semantics for
//!   sleep and deep-sleep wakeups without taking any external package dependency.

const std = @import("std");
const bus = @import("bus.zig");
const calendar = @import("calendar.zig");

pub const Error = bus.Error;

/// RA8P1 RTC (`0x4020_2000`) and System/CGC/VBATT (`0x4001_E000`) register map.
pub const regs = struct {
    pub const rtc_base_addr: usize = 0x4020_2000;
    pub const sysc_base_addr: usize = 0x4001_E000;

    // RTC block offsets (HUM Ch 26).
    pub const off_r64cnt: usize = 0x00;
    pub const off_rseccnt: usize = 0x02;
    pub const off_rmincnt: usize = 0x04;
    pub const off_rhrcnt: usize = 0x06;
    pub const off_rwkcnt: usize = 0x08;
    pub const off_rdaycnt: usize = 0x0A;
    pub const off_rmoncnt: usize = 0x0C;
    pub const off_ryrcnt: usize = 0x0E;
    pub const off_rsecar: usize = 0x10;
    pub const off_rminar: usize = 0x12;
    pub const off_rhrar: usize = 0x14;
    pub const off_rwkar: usize = 0x16;
    pub const off_rdayar: usize = 0x18;
    pub const off_rmonar: usize = 0x1A;
    pub const off_ryrar: usize = 0x1C;
    pub const off_ryraren: usize = 0x1E;
    pub const off_rcr1: usize = 0x22;
    pub const off_rcr2: usize = 0x24;
    pub const off_rcr4: usize = 0x28;
    pub const off_rfrh: usize = 0x2A;
    pub const off_rfrl: usize = 0x2C;
    pub const off_radj: usize = 0x2E;

    // RCR1 bits.
    pub const rcr1_aie: u8 = 0x01;
    pub const rcr1_cie: u8 = 0x02;
    pub const rcr1_pie: u8 = 0x04;

    // RCR2 bits.
    pub const rcr2_start: u8 = 0x01;
    pub const rcr2_reset: u8 = 0x02;
    pub const rcr2_adj30: u8 = 0x04;
    pub const rcr2_rtcoe: u8 = 0x08;
    pub const rcr2_aadje: u8 = 0x10;
    pub const rcr2_aadjp: u8 = 0x20;
    pub const rcr2_hr24: u8 = 0x40;
    pub const rcr2_cntmd: u8 = 0x80;

    // RCR4 bits: RCKSEL 0 = 32.768 kHz sub-clock, 1 = LOCO.
    pub const rcr4_rcksel_subclock: u8 = 0x00;
    pub const rcr4_rcksel_loco: u8 = 0x01;

    // Alarm register ENB bit.
    pub const alarm_enb: u8 = 0x80;

    // RADJ bits: PMADJ[7:6], ADJ[5:0].
    pub const radj_pmadj_none: u8 = 0x00;
    pub const radj_pmadj_add: u8 = 0x40;
    pub const radj_pmadj_sub: u8 = 0x80;
    pub const radj_pmadj_mask: u8 = 0xC0;
    pub const radj_adj_mask: u8 = 0x3F;

    // System / CGC / VBATT block offsets (HUM Ch 9 & Ch 12).
    pub const off_prcr: usize = 0x3FA;
    pub const off_vbtbpcr1: usize = 0xA88;
    pub const off_sosccr: usize = 0xC00;
    pub const off_somcr: usize = 0xC01;
    pub const off_vbtber: usize = 0xC40;
    pub const off_vbtbpcr2: usize = 0xC45;
    pub const off_vbtbpsr: usize = 0xC46;
    pub const off_vbtadsr: usize = 0xC48;
    pub const off_vbtbkr0: usize = 0xD00;

    // PRCR key + protection bits.
    pub const prcr_unlock_cgc: u16 = 0xA501;
    pub const prcr_unlock_lpm: u16 = 0xA502;
    pub const prcr_lock_all: u16 = 0xA500;

    // SOSCCR / VBTBER / VBTBPSR / VBTADSR bit masks.
    pub const sosccr_sostp: u8 = 0x01;
    pub const vbtber_vbae: u8 = 0x08;
    pub const vbtbpsr_vbporf: u8 = 0x01;
    pub const vbtbpsr_vbporm: u8 = 0x10;
    pub const vbtbpsr_swm: u8 = 0x20;
    pub const vbtadsr_adf_all: u8 = 0x07;
};

/// `SOMCR.SODRV[1:0]` sub-clock oscillator drive capability.
pub const SubClockDrive = enum(u2) {
    standard = 0b00,
    low_power_1 = 0b01,
    /// Mandatory Rev 1.1 setting for Abracon `ABS07-LR-32.768KHZ-6-1-T` (6.0 pF).
    low_power_2 = 0b10,
    low_power_3 = 0b11,
};

pub const SupplySource = enum(u8) {
    vbatt = 0,
    vcc = 1,
};

/// Mirrors `fw_os.PowerMode` wake-mask semantics with zero cross-lib dependencies.
pub const PowerPolicyWakeMode = enum(u8) {
    active = 0,
    dimmed = 1,
    screensaver = 2,
    sleep = 3,
    deep_sleep = 4,

    /// Matches `fw_os.WakeMask` defaults: `screensaver` disables `rtc_alarm`,
    /// whereas `sleep`, `deep_sleep`, `active`, and `dimmed` permit `rtc_alarm`.
    pub fn allowsRtcAlarm(self: PowerPolicyWakeMode) bool {
        return switch (self) {
            .screensaver => false,
            .active, .dimmed, .sleep, .deep_sleep => true,
        };
    }
};

pub const RetentionState = enum(u8) {
    valid = 0,
    por_lost = 1,
    magic_mismatch = 2,
    crc_mismatch = 3,
    drive_mismatch = 4,
};

pub const VbattStatus = struct {
    supply_source: SupplySource = .vcc,
    vbatt_rail_ok: bool = false,
    por_detected: bool = false,
    tamper_ch0: bool = false,
    tamper_ch1: bool = false,
    tamper_ch2: bool = false,
    tamper_mask: u8 = 0,
    raw_vbtbpsr: u8 = 0,
    raw_vbtadsr: u8 = 0,

    pub fn hasTamper(self: VbattStatus) bool {
        return self.tamper_mask != 0;
    }
};

pub const InitResult = struct {
    warm_start: bool,
    retention: RetentionState,
    vbatt: VbattStatus,
    somcr_sodrv: SubClockDrive,
    last_sync_epoch: ?i64,
};

pub const Config = struct {
    /// Required `SOMCR.SODRV` drive mode (defaults to `0b10` for ABS07-LR).
    drive: SubClockDrive = .low_power_2,
    /// Sub-clock oscillator stabilization delay in ms.
    stabilization_ms: u32 = 1000,
    /// Enable `VBTBER.VBAE` for backup-domain retention magic storage.
    enable_backup_ram: bool = true,
    /// Initial drift trim in tenths of ppm (0 = disabled).
    drift_trim_ppm_tenths: i32 = 0,
    /// Poll iterations when waiting for `RCR2.START`/`RESET` transitions.
    max_poll_iters: u32 = 64,
};

/// Calendar alarm match specification. `null` fields act as wildcards.
pub const AlarmMatch = struct {
    second: ?u8 = null,
    minute: ?u8 = null,
    hour: ?u8 = null,
    weekday: ?u8 = null,
    day: ?u8 = null,
    month: ?u8 = null,
    year: ?u16 = null,
};

/// Result of scheduling an RTC alarm wakeup for `PowerPolicy` sleep/deep-sleep.
pub const WakeSchedule = struct {
    target_epoch: i64,
    target_dt: calendar.DateTime,
    mode: PowerPolicyWakeMode,
    wake_irq_enabled: bool,
};

/// Encoded RA8P1 `RCR2.AADJE`/`AADJP` + `RADJ` drift-trim parameters.
pub const DriftTrimEncoding = struct {
    aadje: bool,
    aadjp_10s: bool,
    radj: u8,
    realized_ppm_tenths: i32,
};

/// Hardware calendar year origin for RA8P1 `RYRCNT` (00..99 => 2000..2099).
pub const rtc_year_base: u16 = 2000;
pub const rtc_year_max: u16 = 2099;

/// Backup-domain retention header magic `"RA8R"` stored in `VBTBKR[0..4]`.
pub const retention_magic: u32 = 0x5241_3852;
pub const retention_version: u16 = 1;

/// Maximum magnitude in `0.1 ppm` for 60s fine mode (`63 / (60 * 32768) = 32.04 ppm`).
pub const max_fine_ppm_tenths: i32 = 320;
/// Maximum magnitude in `0.1 ppm` for 10s coarse mode (`63 / (10 * 32768) = 192.26 ppm`).
pub const max_coarse_ppm_tenths: i32 = 1923;

pub fn binToBcd(val: u8) u8 {
    return ((val / 10) << 4) | (val % 10);
}

pub fn bcdToBin(bcd: u8) u8 {
    return ((bcd >> 4) & 0x0F) * 10 + (bcd & 0x0F);
}

/// Computes RA8P1 `RADJ` + `RCR2.AADJE`/`AADJP` encoding from signed `0.1 ppm` trim.
/// Positive `ppm_tenths` advances the clock (crystal running slow -> `PMADJ = 0b01`);
/// negative `ppm_tenths` retards the clock (crystal running fast -> `PMADJ = 0b10`).
pub fn encodeDriftTrim(ppm_tenths: i32) Error!DriftTrimEncoding {
    if (ppm_tenths < -max_coarse_ppm_tenths or ppm_tenths > max_coarse_ppm_tenths) {
        return error.OutOfRange;
    }
    if (ppm_tenths == 0) {
        return .{
            .aadje = false,
            .aadjp_10s = false,
            .radj = 0,
            .realized_ppm_tenths = 0,
        };
    }

    const positive = ppm_tenths > 0;
    const abs_tenths: u64 = @abs(ppm_tenths);
    const pmadj: u8 = if (positive) regs.radj_pmadj_add else regs.radj_pmadj_sub;

    const use_10s = abs_tenths > @as(u64, @intCast(max_fine_ppm_tenths));
    var adj_raw: u64 = if (use_10s)
        // 1 step = 1 / (10 * 32768) = 3.051758 ppm -> tenths * 32768 / 1_000_000
        (abs_tenths * 32_768 + 500_000) / 1_000_000
    else
        // 1 step = 1 / (60 * 32768) = 0.508626 ppm -> tenths * 196608 / 1_000_000
        (abs_tenths * 196_608 + 500_000) / 1_000_000;

    if (adj_raw == 0) {
        return .{
            .aadje = false,
            .aadjp_10s = false,
            .radj = 0,
            .realized_ppm_tenths = 0,
        };
    }
    if (adj_raw > 63) adj_raw = 63;

    const adj_u8: u8 = @intCast(adj_raw);
    const radj = pmadj | (adj_u8 & regs.radj_adj_mask);
    const realized = decodeDriftTrimPpmTenths(true, use_10s, radj);
    return .{
        .aadje = true,
        .aadjp_10s = use_10s,
        .radj = radj,
        .realized_ppm_tenths = realized,
    };
}

/// Decodes RA8P1 `RCR2.AADJE`/`AADJP` + `RADJ` back into signed `0.1 ppm` units.
pub fn decodeDriftTrimPpmTenths(aadje: bool, aadjp_10s: bool, radj: u8) i32 {
    if (!aadje) return 0;
    const pmadj = radj & regs.radj_pmadj_mask;
    const adj: u64 = radj & regs.radj_adj_mask;
    if (adj == 0 or (pmadj != regs.radj_pmadj_add and pmadj != regs.radj_pmadj_sub)) return 0;

    const mag_u64: u64 = if (aadjp_10s)
        (adj * 10_000_000 + 163_840) / 327_680
    else
        (adj * 10_000_000 + 983_040) / 1_966_080;

    const mag: i32 = @intCast(mag_u64);
    return if (pmadj == regs.radj_pmadj_add) mag else -mag;
}

/// RA8P1 `ABS07-LR` 32.768 kHz RTC & VBATT backup-domain driver.
pub const Ra8Rtc = struct {
    rtc_bus: bus.RegBus,
    sysc_bus: bus.RegBus,
    clock: bus.Clock,
    cfg: Config,
    initialized: bool = false,

    pub fn initHandle(rtc_bus: bus.RegBus, sysc_bus: bus.RegBus, clock: bus.Clock, cfg: Config) Ra8Rtc {
        return .{
            .rtc_bus = rtc_bus,
            .sysc_bus = sysc_bus,
            .clock = clock,
            .cfg = cfg,
        };
    }

    /// Reads and decodes `VBTBPSR` and `VBTADSR` battery-backed status & tamper flags.
    pub fn readVbattStatus(self: *const Ra8Rtc) Error!VbattStatus {
        const bpsr = try self.sysc_bus.read8(regs.off_vbtbpsr);
        const adsr = try self.sysc_bus.read8(regs.off_vbtadsr);
        const tamper = adsr & regs.vbtadsr_adf_all;
        return .{
            .supply_source = if ((bpsr & regs.vbtbpsr_swm) != 0) .vcc else .vbatt,
            .vbatt_rail_ok = (bpsr & regs.vbtbpsr_vbporm) != 0,
            .por_detected = (bpsr & regs.vbtbpsr_vbporf) != 0,
            .tamper_ch0 = (tamper & 0x01) != 0,
            .tamper_ch1 = (tamper & 0x02) != 0,
            .tamper_ch2 = (tamper & 0x04) != 0,
            .tamper_mask = tamper,
            .raw_vbtbpsr = bpsr,
            .raw_vbtadsr = adsr,
        };
    }

    /// Clears selected W0C flags in `VBTBPSR` (POR) and `VBTADSR` (tamper ch0..ch2).
    pub fn clearVbattFlags(self: *Ra8Rtc, clear_por: bool, tamper_mask: u8) Error!void {
        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_unlock_lpm);
        errdefer self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all) catch {};

        if (clear_por) {
            try self.sysc_bus.write8(regs.off_vbtbpsr, ~regs.vbtbpsr_vbporf);
        }
        const masked = tamper_mask & regs.vbtadsr_adf_all;
        if (masked != 0) {
            try self.sysc_bus.write8(regs.off_vbtadsr, (~masked) & regs.vbtadsr_adf_all);
        }
        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all);
    }

    /// Ensures `VBTBER.VBAE` is enabled so `VBTBKR[0..31]` backup registers are accessible.
    fn enableBackupAccess(self: *Ra8Rtc) Error!void {
        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_unlock_lpm);
        errdefer self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all) catch {};
        try self.sysc_bus.write8(regs.off_vbtber, regs.vbtber_vbae);
        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all);
    }

    fn computeRetentionCrc(w0: u32, w1: u32, w2: u32, w3: u32) u32 {
        var bytes: [16]u8 = undefined;
        std.mem.writeInt(u32, bytes[0..4], w0, .little);
        std.mem.writeInt(u32, bytes[4..8], w1, .little);
        std.mem.writeInt(u32, bytes[8..12], w2, .little);
        std.mem.writeInt(u32, bytes[12..16], w3, .little);
        return std.hash.Crc32.hash(&bytes);
    }

    /// Validates `VBTBKR[0..4]` retention magic, `SOMCR.SODRV` contract, and CRC-32.
    pub fn checkBackupRetention(self: *Ra8Rtc) Error!struct { state: RetentionState, last_sync_epoch: ?i64 } {
        const vbatt = try self.readVbattStatus();
        if (vbatt.por_detected) {
            return .{ .state = .por_lost, .last_sync_epoch = null };
        }
        if (self.cfg.enable_backup_ram) {
            try self.enableBackupAccess();
        }
        const w0 = try self.sysc_bus.read32(regs.off_vbtbkr0 + 0);
        const w1 = try self.sysc_bus.read32(regs.off_vbtbkr0 + 4);
        const w2 = try self.sysc_bus.read32(regs.off_vbtbkr0 + 8);
        const w3 = try self.sysc_bus.read32(regs.off_vbtbkr0 + 12);
        const stored_crc = try self.sysc_bus.read32(regs.off_vbtbkr0 + 16);

        if (w0 != retention_magic) {
            return .{ .state = .magic_mismatch, .last_sync_epoch = null };
        }
        const expected_crc = computeRetentionCrc(w0, w1, w2, w3);
        if (stored_crc != expected_crc) {
            return .{ .state = .crc_mismatch, .last_sync_epoch = null };
        }
        const stored_ver: u16 = @truncate(w1 & 0xFFFF);
        const stored_drv: u8 = @truncate((w1 >> 16) & 0x03);
        if (stored_ver != retention_version or stored_drv != @backingInt(self.cfg.drive)) {
            return .{ .state = .drive_mismatch, .last_sync_epoch = null };
        }

        const epoch_u64: u64 = (@as(u64, w3) << 32) | @as(u64, w2);
        const epoch: i64 = @bitCast(epoch_u64);
        return .{ .state = .valid, .last_sync_epoch = epoch };
    }

    /// Commits a CRC-32 protected retention record into `VBTBKR[0..4]`.
    pub fn commitBackupRetention(self: *Ra8Rtc, epoch_utc: i64) Error!void {
        if (!self.cfg.enable_backup_ram) return;
        const w0 = retention_magic;
        const w1: u32 = @as(u32, retention_version) | (@as(u32, @backingInt(self.cfg.drive)) << 16);
        const epoch_u64: u64 = @bitCast(epoch_utc);
        const w2: u32 = @truncate(epoch_u64 & 0xFFFF_FFFF);
        const w3: u32 = @truncate(epoch_u64 >> 32);
        const crc = computeRetentionCrc(w0, w1, w2, w3);

        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_unlock_lpm);
        errdefer self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all) catch {};
        try self.sysc_bus.write8(regs.off_vbtber, regs.vbtber_vbae);
        try self.sysc_bus.write32(regs.off_vbtbkr0 + 0, w0);
        try self.sysc_bus.write32(regs.off_vbtbkr0 + 4, w1);
        try self.sysc_bus.write32(regs.off_vbtbkr0 + 8, w2);
        try self.sysc_bus.write32(regs.off_vbtbkr0 + 12, w3);
        try self.sysc_bus.write32(regs.off_vbtbkr0 + 16, crc);
        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all);
    }

    fn waitRcr2Bits(self: *const Ra8Rtc, mask: u8, expected: u8) Error!void {
        var i: u32 = 0;
        while (i < self.cfg.max_poll_iters) : (i += 1) {
            const val = try self.rtc_bus.read8(regs.off_rcr2);
            if ((val & mask) == expected) return;
        }
        return error.Timeout;
    }

    /// Initializes the RA8P1 `ABS07-LR` 32.768 kHz RTC.
    /// - Preserves running time on warm start when VBATT POR is clear, backup
    ///   retention CRC is valid, `SOMCR.SODRV` matches `cfg.drive` (`0b10`),
    ///   `SOSCCR.SOSTP == 0`, and `RCR2` is already running in 24h calendar mode.
    /// - On cold start, programs `SOMCR.SODRV`, starts the sub-clock oscillator,
    ///   resets the prescaler, enables 24h calendar mode, and applies drift trim.
    pub fn init(self: *Ra8Rtc) Error!InitResult {
        const vbatt = try self.readVbattStatus();
        const ret = try self.checkBackupRetention();

        const sosccr = try self.sysc_bus.read8(regs.off_sosccr);
        const somcr = try self.sysc_bus.read8(regs.off_somcr);
        const rcr2 = try self.rtc_bus.read8(regs.off_rcr2);

        const osc_running = (sosccr & regs.sosccr_sostp) == 0;
        const drive_ok = (somcr & 0x03) == @backingInt(self.cfg.drive);
        const calendar_running = (rcr2 & (regs.rcr2_cntmd | regs.rcr2_hr24 | regs.rcr2_start)) ==
            (regs.rcr2_hr24 | regs.rcr2_start);

        if (ret.state == .valid and osc_running and drive_ok and calendar_running) {
            self.initialized = true;
            return .{
                .warm_start = true,
                .retention = .valid,
                .vbatt = vbatt,
                .somcr_sodrv = self.cfg.drive,
                .last_sync_epoch = ret.last_sync_epoch,
            };
        }

        // Cold start: program SOMCR.SODRV and start 32.768 kHz sub-oscillator.
        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_unlock_cgc);
        errdefer self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all) catch {};
        try self.sysc_bus.write8(regs.off_somcr, @backingInt(self.cfg.drive));
        try self.sysc_bus.write8(regs.off_sosccr, 0);
        try self.sysc_bus.write16(regs.off_prcr, regs.prcr_lock_all);

        self.clock.delayMs(self.cfg.stabilization_ms);

        const live_sosc = try self.sysc_bus.read8(regs.off_sosccr);
        const live_somcr = try self.sysc_bus.read8(regs.off_somcr);
        if ((live_sosc & regs.sosccr_sostp) != 0 or (live_somcr & 0x03) != @backingInt(self.cfg.drive)) {
            return error.OscillatorFault;
        }

        if (self.cfg.enable_backup_ram) {
            try self.enableBackupAccess();
        }
        if (vbatt.por_detected) {
            try self.clearVbattFlags(true, 0);
        }

        // Select sub-clock count source (RCR4.RCKSEL = 0), stop, soft-reset, 24h calendar.
        try self.rtc_bus.write8(regs.off_rcr4, regs.rcr4_rcksel_subclock);
        self.clock.delayMs(1);

        try self.rtc_bus.write8(regs.off_rcr2, 0);
        try self.waitRcr2Bits(regs.rcr2_start | regs.rcr2_cntmd, 0);

        try self.rtc_bus.write8(regs.off_rcr2, regs.rcr2_reset);
        self.clock.delayMs(5);
        try self.waitRcr2Bits(regs.rcr2_reset, 0);

        try self.rtc_bus.write8(regs.off_rcr1, 0);
        try self.rtc_bus.write8(regs.off_rcr2, regs.rcr2_hr24);
        try self.waitRcr2Bits(regs.rcr2_hr24, regs.rcr2_hr24);

        self.initialized = true;
        if (self.cfg.drift_trim_ppm_tenths != 0) {
            _ = try self.setDriftTrimPpmTenths(self.cfg.drift_trim_ppm_tenths);
        }

        const rcr2_cur = try self.rtc_bus.read8(regs.off_rcr2);
        try self.rtc_bus.write8(regs.off_rcr2, rcr2_cur | regs.rcr2_start);
        try self.waitRcr2Bits(regs.rcr2_start, regs.rcr2_start);

        return .{
            .warm_start = false,
            .retention = ret.state,
            .vbatt = vbatt,
            .somcr_sodrv = self.cfg.drive,
            .last_sync_epoch = null,
        };
    }

    /// Programs the BCD calendar counters (years 2000..2099) and commits backup retention.
    pub fn setDateTime(self: *Ra8Rtc, dt: calendar.DateTime) Error!void {
        if (!self.initialized) return error.NotInitialized;
        if (!calendar.isValidDateTime(dt)) return error.InvalidArg;
        if (dt.year < rtc_year_base or dt.year > rtc_year_max) return error.OutOfRange;

        const dow = calendar.dayOfWeek(dt.year, dt.month, dt.day);
        const epoch = try calendar.toUnixSeconds(dt);

        const prev_rcr2 = try self.rtc_bus.read8(regs.off_rcr2);
        try self.rtc_bus.write8(regs.off_rcr2, prev_rcr2 & ~regs.rcr2_start);
        try self.waitRcr2Bits(regs.rcr2_start, 0);

        try self.rtc_bus.write8(regs.off_rseccnt, binToBcd(dt.second));
        try self.rtc_bus.write8(regs.off_rmincnt, binToBcd(dt.minute));
        try self.rtc_bus.write8(regs.off_rhrcnt, binToBcd(dt.hour));
        try self.rtc_bus.write8(regs.off_rwkcnt, dow);
        try self.rtc_bus.write8(regs.off_rdaycnt, binToBcd(dt.day));
        try self.rtc_bus.write8(regs.off_rmoncnt, binToBcd(dt.month));
        try self.rtc_bus.write16(regs.off_ryrcnt, binToBcd(@intCast(dt.year - rtc_year_base)));

        try self.rtc_bus.write8(regs.off_rcr2, prev_rcr2 | regs.rcr2_hr24 | regs.rcr2_start);
        try self.waitRcr2Bits(regs.rcr2_start, regs.rcr2_start);

        try self.commitBackupRetention(epoch);
    }

    /// Reads the BCD calendar counters with rollover-tearing protection.
    pub fn getDateTime(self: *const Ra8Rtc) Error!calendar.DateTime {
        if (!self.initialized) return error.NotInitialized;

        var attempt: u8 = 0;
        while (attempt < 4) : (attempt += 1) {
            const sec1 = try self.rtc_bus.read8(regs.off_rseccnt);
            const min = try self.rtc_bus.read8(regs.off_rmincnt);
            const hr = try self.rtc_bus.read8(regs.off_rhrcnt);
            const wk = try self.rtc_bus.read8(regs.off_rwkcnt);
            const day = try self.rtc_bus.read8(regs.off_rdaycnt);
            const mon = try self.rtc_bus.read8(regs.off_rmoncnt);
            const yr16 = try self.rtc_bus.read16(regs.off_ryrcnt);
            const sec2 = try self.rtc_bus.read8(regs.off_rseccnt);

            if (sec1 != sec2) continue;

            const dt = calendar.DateTime{
                .year = rtc_year_base + bcdToBin(@truncate(yr16)),
                .month = bcdToBin(mon & 0x1F),
                .day = bcdToBin(day & 0x3F),
                .hour = bcdToBin(hr & 0x3F),
                .minute = bcdToBin(min & 0x7F),
                .second = bcdToBin(sec1 & 0x7F),
                .weekday = wk & 0x07,
            };
            if (!calendar.isValidDateTime(dt)) return error.InvalidFormat;
            return dt;
        }
        return error.Timeout;
    }

    pub fn setUnixSeconds(self: *Ra8Rtc, epoch_utc: i64) Error!void {
        const dt = try calendar.fromUnixSeconds(epoch_utc);
        return self.setDateTime(dt);
    }

    pub fn getUnixSeconds(self: *const Ra8Rtc) Error!i64 {
        const dt = try self.getDateTime();
        return calendar.toUnixSeconds(dt);
    }

    /// Programs the RA8P1 automatic drift-trim registers (`RCR2.AADJE`/`AADJP` + `RADJ`).
    pub fn setDriftTrimPpmTenths(self: *Ra8Rtc, ppm_tenths: i32) Error!DriftTrimEncoding {
        if (!self.initialized) return error.NotInitialized;
        const enc = try encodeDriftTrim(ppm_tenths);

        var rcr2 = try self.rtc_bus.read8(regs.off_rcr2);
        if (enc.aadje) {
            rcr2 |= regs.rcr2_aadje;
        } else {
            rcr2 &= ~regs.rcr2_aadje;
        }
        if (enc.aadjp_10s) {
            rcr2 |= regs.rcr2_aadjp;
        } else {
            rcr2 &= ~regs.rcr2_aadjp;
        }

        try self.rtc_bus.write8(regs.off_rcr2, rcr2);
        try self.rtc_bus.write8(regs.off_radj, enc.radj);
        return enc;
    }

    /// Reads back the active `RCR2`/`RADJ` drift-trim registers and decoded `0.1 ppm` value.
    pub fn readDriftTrim(self: *const Ra8Rtc) Error!DriftTrimEncoding {
        if (!self.initialized) return error.NotInitialized;
        const rcr2 = try self.rtc_bus.read8(regs.off_rcr2);
        const radj = try self.rtc_bus.read8(regs.off_radj);
        const aadje = (rcr2 & regs.rcr2_aadje) != 0;
        const aadjp_10s = (rcr2 & regs.rcr2_aadjp) != 0;
        return .{
            .aadje = aadje,
            .aadjp_10s = aadjp_10s,
            .radj = radj,
            .realized_ppm_tenths = decodeDriftTrimPpmTenths(aadje, aadjp_10s, radj),
        };
    }

    /// Programs alarm comparison registers and enables `RCR1.AIE`.
    pub fn scheduleAlarm(self: *Ra8Rtc, match: AlarmMatch) Error!void {
        if (!self.initialized) return error.NotInitialized;
        if (match.second) |v| if (v > 59) return error.InvalidArg;
        if (match.minute) |v| if (v > 59) return error.InvalidArg;
        if (match.hour) |v| if (v > 23) return error.InvalidArg;
        if (match.weekday) |v| if (v > 6) return error.InvalidArg;
        if (match.day) |v| if (v < 1 or v > 31) return error.InvalidArg;
        if (match.month) |v| if (v < 1 or v > 12) return error.InvalidArg;
        if (match.year) |v| if (v < rtc_year_base or v > rtc_year_max) return error.OutOfRange;

        // Mask alarm IRQ while updating match registers to prevent spurious matches.
        const rcr1_prev = try self.rtc_bus.read8(regs.off_rcr1);
        try self.rtc_bus.write8(regs.off_rcr1, rcr1_prev & ~regs.rcr1_aie);

        try self.rtc_bus.write8(regs.off_rsecar, if (match.second) |v| binToBcd(v) | regs.alarm_enb else 0);
        try self.rtc_bus.write8(regs.off_rminar, if (match.minute) |v| binToBcd(v) | regs.alarm_enb else 0);
        try self.rtc_bus.write8(regs.off_rhrar, if (match.hour) |v| binToBcd(v) | regs.alarm_enb else 0);
        try self.rtc_bus.write8(regs.off_rwkar, if (match.weekday) |v| (v & 0x07) | regs.alarm_enb else 0);
        try self.rtc_bus.write8(regs.off_rdayar, if (match.day) |v| binToBcd(v) | regs.alarm_enb else 0);
        try self.rtc_bus.write8(regs.off_rmonar, if (match.month) |v| binToBcd(v) | regs.alarm_enb else 0);
        if (match.year) |y| {
            try self.rtc_bus.write16(regs.off_ryrar, binToBcd(@intCast(y - rtc_year_base)));
            try self.rtc_bus.write8(regs.off_ryraren, regs.alarm_enb);
        } else {
            try self.rtc_bus.write16(regs.off_ryrar, 0);
            try self.rtc_bus.write8(regs.off_ryraren, 0);
        }

        try self.rtc_bus.write8(regs.off_rcr1, rcr1_prev | regs.rcr1_aie);
    }

    /// Schedules an exact calendar alarm `delta_sec` seconds from current RTC time,
    /// enforcing `fw_os.PowerPolicy` wake-source gating for sleep/deep-sleep modes.
    pub fn scheduleWakeAfterSeconds(
        self: *Ra8Rtc,
        delta_sec: u32,
        mode: PowerPolicyWakeMode,
    ) Error!WakeSchedule {
        if (!self.initialized) return error.NotInitialized;
        if (delta_sec == 0) return error.InvalidArg;
        if (!mode.allowsRtcAlarm()) return error.WakeDisabledInMode;

        const now_epoch = try self.getUnixSeconds();
        const target_epoch = now_epoch + @as(i64, delta_sec);
        const target_dt = try calendar.fromUnixSeconds(target_epoch);
        if (target_dt.year < rtc_year_base or target_dt.year > rtc_year_max) {
            return error.OutOfRange;
        }

        try self.scheduleAlarm(.{
            .second = target_dt.second,
            .minute = target_dt.minute,
            .hour = target_dt.hour,
            .day = target_dt.day,
            .month = target_dt.month,
            .year = target_dt.year,
        });

        return .{
            .target_epoch = target_epoch,
            .target_dt = target_dt,
            .mode = mode,
            .wake_irq_enabled = true,
        };
    }

    /// Disables the alarm IRQ and clears all alarm ENB match bits.
    pub fn cancelAlarm(self: *Ra8Rtc) Error!void {
        if (!self.initialized) return error.NotInitialized;
        const rcr1 = try self.rtc_bus.read8(regs.off_rcr1);
        try self.rtc_bus.write8(regs.off_rcr1, rcr1 & ~regs.rcr1_aie);
        try self.rtc_bus.write8(regs.off_rsecar, 0);
        try self.rtc_bus.write8(regs.off_rminar, 0);
        try self.rtc_bus.write8(regs.off_rhrar, 0);
        try self.rtc_bus.write8(regs.off_rwkar, 0);
        try self.rtc_bus.write8(regs.off_rdayar, 0);
        try self.rtc_bus.write8(regs.off_rmonar, 0);
        try self.rtc_bus.write16(regs.off_ryrar, 0);
        try self.rtc_bus.write8(regs.off_ryraren, 0);
    }

    pub fn isAlarmIrqEnabled(self: *const Ra8Rtc) Error!bool {
        if (!self.initialized) return error.NotInitialized;
        return ((try self.rtc_bus.read8(regs.off_rcr1)) & regs.rcr1_aie) != 0;
    }
};

const mock = @import("mock.zig");

test "Ra8Rtc cold start enforces SOMCR.SODRV=0b10 and detects oscillator fault" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    const res = try drv.init();

    try std.testing.expect(!res.warm_start);
    try std.testing.expectEqual(RetentionState.por_lost, res.retention);
    try std.testing.expectEqual(SubClockDrive.low_power_2, res.somcr_sodrv);
    try std.testing.expectEqual(@as(u8, 0b10), sysc_hw.somcr);
    try std.testing.expectEqual(@as(u8, 0), sysc_hw.sosccr);
    try std.testing.expectEqual(@as(u16, 0), sysc_hw.prcr_bits);
    try std.testing.expectEqual(@as(u32, 0), sysc_hw.dropped_protected_writes);
    try std.testing.expectEqual(@as(u8, regs.rcr2_hr24 | regs.rcr2_start), rtc_hw.mem[regs.off_rcr2]);
    try std.testing.expect(clk.total_delay_ms >= 1006);

    // Oscillator stuck stopped must fail with OscillatorFault.
    var bad_sysc = mock.MockSyscRegs{ .force_sostp_stuck = true };
    var bad_rtc = mock.MockRtcRegs{};
    var bad_drv = Ra8Rtc.initHandle(bad_rtc.busView(), bad_sysc.busView(), clk.clock(), .{});
    try std.testing.expectError(error.OscillatorFault, bad_drv.init());
}

test "Ra8Rtc warm start preserves time via VBTBKR CRC-32 and detects POR or corruption" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    _ = try drv.init();

    const target = calendar.DateTime{
        .year = 2028,
        .month = 2,
        .day = 29,
        .hour = 23,
        .minute = 59,
        .second = 58,
    };
    try drv.setDateTime(target);
    const saved_epoch = try calendar.toUnixSeconds(target);

    // Re-initialize after MCU reset (VBATT domain retained, no POR): must warm-start.
    var warm_drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    const warm_res = try warm_drv.init();
    try std.testing.expect(warm_res.warm_start);
    try std.testing.expectEqual(RetentionState.valid, warm_res.retention);
    try std.testing.expectEqual(saved_epoch, warm_res.last_sync_epoch.?);

    const read_back = try warm_drv.getDateTime();
    try std.testing.expectEqual(@as(u16, 2028), read_back.year);
    try std.testing.expectEqual(@as(u8, 2), read_back.month);
    try std.testing.expectEqual(@as(u8, 29), read_back.day);
    try std.testing.expectEqual(@as(u8, 23), read_back.hour);
    try std.testing.expectEqual(@as(u8, 59), read_back.minute);
    try std.testing.expectEqual(@as(u8, 58), read_back.second);

    // Corrupt a backup register bit -> CRC mismatch forces cold start.
    sysc_hw.vbtbkr[2] ^= 0x0001_0000;
    var crc_drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    const crc_res = try crc_drv.init();
    try std.testing.expect(!crc_res.warm_start);
    try std.testing.expectEqual(RetentionState.crc_mismatch, crc_res.retention);

    // Simulate VBATT loss / POR -> por_lost forces cold start.
    sysc_hw.simulatePor();
    var por_drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    const por_res = try por_drv.init();
    try std.testing.expect(!por_res.warm_start);
    try std.testing.expectEqual(RetentionState.por_lost, por_res.retention);
}

test "Ra8Rtc decodes VBATT supply source, POR, and tamper flags with W0C clear" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    sysc_hw.setSupplySource(false); // running on VBATT
    sysc_hw.tripTamper(0b101); // channels 0 and 2 tripped

    var drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    const st = try drv.readVbattStatus();
    try std.testing.expectEqual(SupplySource.vbatt, st.supply_source);
    try std.testing.expect(st.vbatt_rail_ok);
    try std.testing.expect(st.por_detected);
    try std.testing.expect(st.hasTamper());
    try std.testing.expect(st.tamper_ch0);
    try std.testing.expect(!st.tamper_ch1);
    try std.testing.expect(st.tamper_ch2);

    // Clear POR and channel 0 only; channel 2 must remain latched.
    try drv.clearVbattFlags(true, 0b001);
    const st2 = try drv.readVbattStatus();
    try std.testing.expect(!st2.por_detected);
    try std.testing.expect(!st2.tamper_ch0);
    try std.testing.expect(st2.tamper_ch2);
    try std.testing.expectEqual(@as(u8, 0b100), st2.tamper_mask);
}

test "Ra8Rtc PowerPolicy deep-sleep wakeup scheduling and rollover tearing retry" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    _ = try drv.init();

    // Set time 10 seconds before New Year 2027 to test full rollover across year boundary.
    try drv.setDateTime(.{
        .year = 2026,
        .month = 12,
        .day = 31,
        .hour = 23,
        .minute = 59,
        .second = 50,
    });

    // Screensaver mode disables RTC alarm per fw_os.PowerPolicy.screensaver_default.
    try std.testing.expectError(
        error.WakeDisabledInMode,
        drv.scheduleWakeAfterSeconds(30, .screensaver),
    );
    try std.testing.expectError(
        error.InvalidArg,
        drv.scheduleWakeAfterSeconds(0, .deep_sleep),
    );

    // Deep-sleep wake 15s later -> 2027-01-01T00:00:05Z.
    const sched = try drv.scheduleWakeAfterSeconds(15, .deep_sleep);
    try std.testing.expect(sched.wake_irq_enabled);
    try std.testing.expectEqual(@as(u16, 2027), sched.target_dt.year);
    try std.testing.expectEqual(@as(u8, 1), sched.target_dt.month);
    try std.testing.expectEqual(@as(u8, 1), sched.target_dt.day);
    try std.testing.expectEqual(@as(u8, 0), sched.target_dt.hour);
    try std.testing.expectEqual(@as(u8, 0), sched.target_dt.minute);
    try std.testing.expectEqual(@as(u8, 5), sched.target_dt.second);
    try std.testing.expect(try drv.isAlarmIrqEnabled());
    try std.testing.expectEqual(@as(u8, binToBcd(5) | regs.alarm_enb), rtc_hw.mem[regs.off_rsecar]);
    try std.testing.expectEqual(@as(u8, regs.alarm_enb), rtc_hw.mem[regs.off_ryraren]);

    try drv.cancelAlarm();
    try std.testing.expect(!(try drv.isAlarmIrqEnabled()));

    // Verify tearing retry succeeds when RSECCNT ticks once mid-read.
    rtc_hw.tearing_bumps_remaining = 1;
    const stable_dt = try drv.getDateTime();
    try std.testing.expectEqual(@as(u8, 51), stable_dt.second);
}

test "Ra8Rtc RADJ drift-trim math selects 60s fine and 10s coarse periods accurately" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    _ = try drv.init();

    // Fine 60s mode: +10.0 ppm -> 20 counts (+10.2 ppm), AADJP = 0.
    const fine_pos = try drv.setDriftTrimPpmTenths(100);
    try std.testing.expect(fine_pos.aadje);
    try std.testing.expect(!fine_pos.aadjp_10s);
    try std.testing.expectEqual(@as(u8, regs.radj_pmadj_add | 20), fine_pos.radj);
    try std.testing.expectEqual(@as(i32, 102), fine_pos.realized_ppm_tenths);
    const rb1 = try drv.readDriftTrim();
    try std.testing.expectEqual(fine_pos.radj, rb1.radj);
    try std.testing.expectEqual(fine_pos.realized_ppm_tenths, rb1.realized_ppm_tenths);

    // Fine 60s mode: -25.0 ppm -> 49 counts (-24.9 ppm), AADJP = 0.
    const fine_neg = try drv.setDriftTrimPpmTenths(-250);
    try std.testing.expect(fine_neg.aadje);
    try std.testing.expect(!fine_neg.aadjp_10s);
    try std.testing.expectEqual(@as(u8, regs.radj_pmadj_sub | 49), fine_neg.radj);
    try std.testing.expectEqual(@as(i32, -249), fine_neg.realized_ppm_tenths);

    // Coarse 10s mode: +100.0 ppm -> 33 counts (+100.7 ppm), AADJP = 1.
    const coarse_pos = try drv.setDriftTrimPpmTenths(1000);
    try std.testing.expect(coarse_pos.aadje);
    try std.testing.expect(coarse_pos.aadjp_10s);
    try std.testing.expectEqual(@as(u8, regs.radj_pmadj_add | 33), coarse_pos.radj);
    try std.testing.expectEqual(@as(i32, 1007), coarse_pos.realized_ppm_tenths);

    // Disable drift trim (0 ppm).
    const disabled = try drv.setDriftTrimPpmTenths(0);
    try std.testing.expect(!disabled.aadje);
    try std.testing.expectEqual(@as(u8, 0), disabled.radj);

    // Out-of-range trim (> +/-192.3 ppm) rejected.
    try std.testing.expectError(error.OutOfRange, drv.setDriftTrimPpmTenths(2000));
    try std.testing.expectError(error.OutOfRange, drv.setDriftTrimPpmTenths(-2000));
}

test "encodeDriftTrim rejects minInt(i32) and maxInt(i32) without signed negation overflow" {
    try std.testing.expectError(error.OutOfRange, encodeDriftTrim(std.math.minInt(i32)));
    try std.testing.expectError(error.OutOfRange, encodeDriftTrim(std.math.maxInt(i32)));
}
