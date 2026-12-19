//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! VBATT battery backup domain (HUM Ch 12), RA8FW-601. Pure register
//! sequences; the HAL export and the domain's shared state live in bkup.zig.
//! `regs` provides read8/write8(off), read32/write32(off) and prcr(u16);
//! `c` provides the log lines, the VBAE settle spin and the shared state.

pub const base: usize = 0x4001_E000;
pub const off_prcr: usize = 0x3FA;
pub const off_vbattmnselr: usize = 0xA84;
const off_vbtbpcr1: usize = 0xA88;
const off_vbtber: usize = 0xC40;
const off_vbtbpcr2: usize = 0xC45;
const off_vbtbpsr: usize = 0xC46;
pub const off_vbtadsr: usize = 0xC48;
pub const off_vbtadcr1: usize = 0xC49;
pub const off_vbtadcr2: usize = 0xC4A;
pub const off_vbtictlr: usize = 0xC4C;
pub const off_vbtictlr2: usize = 0xC4D;
const off_vbtbkr0: usize = 0xD00;

pub const reg_count: u16 = 128;
pub const word_count: u8 = 32;

/// PRCR key | PRC1 (low power + VBATT), key | PRC3 (PVD + VBATTMNSELR).
pub const unlock_lpm: u16 = 0xA502;
pub const unlock_pvd: u16 = 0xA508;
pub const lock_all: u16 = 0xA500;

const vbae: u8 = 0x08;
const bpwswstp: u8 = 0x01;
const vdete: u8 = 0x10;
const lvl_mask: u8 = 0x07;
const vbporf: u8 = 0x01;
const vbporm: u8 = 0x10;
const swm: u8 = 0x20;
pub const adf_all: u8 = 0x07;
const ie_all: u8 = 0x07;
const vbtmnsel: u8 = 0x01;
/// Highest legal VDETLVL (`k_ra8_bkup_vdet_1p75v`).
pub const max_vdet_level: u8 = 5;
/// VDETLVL 110b, the no-switch "initial value" (HUM 12.3.7.3).
const no_switch_lvl: u8 = 0x06;
/// W0C value that clears VBPORF and leaves every other VBTBPSR bit.
const clear_keep: u8 = ~vbporf;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_initialized: u16 = 0x10F;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

/// `ra8_bkup_config_t`, 3 bytes.
pub const Config = extern struct {
    vdet_level: u8 = 0,
    enable_switch: bool = false,
    enable_backup: bool = false,
};

/// `ra8_bkup_status_t`, 5 bytes. `source` 1 = VCC, 0 = VBATT.
pub const Status = extern struct {
    source: u8 = 0,
    vbatt_r_ok: bool = false,
    por_detected: bool = false,
    tamper_flags: u8 = 0,
    raw_vbtbpsr: u8 = 0,
};

/// `priv_ra8_bkup_internal_rmw8` against a register offset.
pub fn rmw8(regs: anytype, off: usize, mask: u8, enable: bool, unlock: u16) void {
    const live = regs.read8(off);
    regs.prcr(unlock);
    regs.write8(off, if (enable) live | mask else live & ~mask);
    regs.prcr(lock_all);
}

/// Spin until VBPORM reads `want`; false after `iters` reads.
fn waitVbporm(regs: anytype, want: bool, iters: u32) bool {
    var i: u32 = 0;
    while (i < iters) : (i += 1) {
        if (((regs.read8(off_vbtbpsr) & vbporm) != 0) == want) return true;
    }
    return false;
}

fn armVdet(regs: anytype, level: u8) void {
    regs.write8(off_vbtbpcr2, level & lvl_mask);
    regs.write8(off_vbtbpcr2, (level & lvl_mask) | vdete);
}

/// `ra8_bkup_init`.
pub fn init(regs: anytype, c: anytype, cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse {
        c.err("cfg must not be nullptr");
        return null_ptr;
    };
    if (cfg.vdet_level > max_vdet_level) {
        c.fail("bkup_init: cfg out of range", invalid_arg);
        return invalid_arg;
    }
    regs.prcr(unlock_lpm);
    if (cfg.enable_switch) armVdet(regs, cfg.vdet_level) else regs.write8(off_vbtbpcr1, bpwswstp);
    if (cfg.enable_backup) {
        regs.write8(off_vbtber, vbae);
        c.settle();
    } else {
        regs.write8(off_vbtber, 0);
    }
    regs.write8(off_vbtbpsr, clear_keep);
    regs.write8(off_vbtadsr, 0);
    regs.prcr(lock_all);
    c.setInitialized(true);
    c.info("bkup_init");
    return ok;
}

/// `ra8_bkup_deinit`.
pub fn deinit(regs: anytype, c: anytype) u16 {
    regs.prcr(unlock_lpm);
    regs.write8(off_vbtber, 0);
    regs.write8(off_vbtbpcr1, bpwswstp);
    regs.prcr(lock_all);
    c.setInitialized(false);
    c.info("bkup_deinit");
    return ok;
}

/// `ra8_bkup_cold_start_init` (HUM 12.3.7.1).
pub fn coldStartInit(regs: anytype, c: anytype, level: u8, iters: u32) u16 {
    if (level > max_vdet_level or iters == 0) return invalid_arg;
    if (!waitVbporm(regs, true, iters)) return hw_timeout;
    regs.prcr(unlock_lpm);
    regs.write8(off_vbtbpsr, clear_keep);
    armVdet(regs, level);
    regs.write8(off_vbtbpcr1, 0);
    regs.prcr(lock_all);
    c.setInitialized(true);
    c.info("bkup_cold_start_init");
    return ok;
}

/// `ra8_bkup_warm_start_check` (HUM 12.3.7.2).
pub fn warmStartCheck(regs: anytype, c: anytype, out_opt: ?*bool, iters: u32) u16 {
    const out = out_opt orelse {
        c.err("needs_reinit must not be nullptr");
        return null_ptr;
    };
    if (iters == 0) return invalid_arg;
    if (!waitVbporm(regs, true, iters)) return hw_timeout;
    out.* = (regs.read8(off_vbtbpsr) & vbporf) != 0;
    return ok;
}

/// `ra8_bkup_no_switch_init` (HUM 12.3.7.3).
pub fn noSwitchInit(regs: anytype, c: anytype, iters: u32) u16 {
    if (iters == 0) return invalid_arg;
    regs.prcr(unlock_lpm);
    regs.write8(off_vbtbpcr1, bpwswstp);
    regs.prcr(lock_all);
    if (!waitVbporm(regs, false, iters)) return hw_timeout;
    regs.prcr(unlock_lpm);
    regs.write8(off_vbtbpcr2, no_switch_lvl);
    regs.write8(off_vbtbpsr, clear_keep);
    for ([_]usize{ off_vbtictlr, off_vbtictlr2, off_vbtadsr, off_vbtadcr1, off_vbtadcr2 }) |off| {
        regs.write8(off, 0);
    }
    regs.prcr(lock_all);
    c.setInitialized(true);
    c.info("bkup_no_switch_init");
    return ok;
}

/// `ra8_bkup_get_status`.
pub fn getStatus(regs: anytype, c: anytype, out_opt: ?*Status) u16 {
    const out = out_opt orelse {
        c.err("out must not be nullptr");
        return null_ptr;
    };
    const bpsr = regs.read8(off_vbtbpsr);
    const adsr = regs.read8(off_vbtadsr);
    out.raw_vbtbpsr = bpsr;
    out.source = if ((bpsr & swm) != 0) 1 else 0;
    out.vbatt_r_ok = (bpsr & vbporm) != 0;
    out.por_detected = (bpsr & vbporf) != 0;
    out.tamper_flags = adsr & adf_all;
    return ok;
}

/// `ra8_bkup_clear_status`: W0C on VBPORF and the selected VBTADFn.
pub fn clearStatus(regs: anytype, mask: u8) u16 {
    if ((mask & vbporf) != 0) rmw8(regs, off_vbtbpsr, vbporf, false, unlock_lpm);
    const adf = mask & adf_all;
    if (adf != 0) rmw8(regs, off_vbtadsr, adf, false, unlock_lpm);
    return ok;
}

pub fn wordOff(index: u8) usize {
    return off_vbtbkr0 + @as(usize, index) * 4;
}

pub fn byteOff(index: u16) usize {
    return off_vbtbkr0 + index;
}

/// `ra8_bkup_read_word`.
pub fn readWord(regs: anytype, c: anytype, index: u8, out_opt: ?*u32) u16 {
    const out = out_opt orelse {
        c.err("out must not be nullptr");
        return null_ptr;
    };
    if (index >= word_count) return invalid_arg;
    out.* = regs.read32(wordOff(index));
    return ok;
}

/// `ra8_bkup_write_word`; VBTBKRn drops unprotected stores.
pub fn writeWord(regs: anytype, index: u8, value: u32) u16 {
    if (index >= word_count) return invalid_arg;
    regs.prcr(unlock_lpm);
    regs.write32(wordOff(index), value);
    regs.prcr(lock_all);
    return ok;
}

/// `ra8_bkup_read_byte`.
pub fn readByte(regs: anytype, c: anytype, index: u16, out_opt: ?*u8) u16 {
    const out = out_opt orelse {
        c.err("out must not be nullptr");
        return null_ptr;
    };
    if (index >= reg_count) return invalid_arg;
    out.* = regs.read8(byteOff(index));
    return ok;
}

/// `ra8_bkup_write_byte`.
pub fn writeByte(regs: anytype, index: u16, value: u8) u16 {
    if (index >= reg_count) return invalid_arg;
    regs.prcr(unlock_lpm);
    regs.write8(byteOff(index), value);
    regs.prcr(lock_all);
    return ok;
}

/// `ra8_bkup_zero_all`: one PRC1 window over all 128 bytes.
pub fn zeroAll(regs: anytype) u16 {
    regs.prcr(unlock_lpm);
    var i: u16 = 0;
    while (i < reg_count) : (i += 1) regs.write8(byteOff(i), 0);
    regs.prcr(lock_all);
    return ok;
}

/// `ra8_bkup_set_voltage_monitor`; VBATTMNSELR sits under PRC3.
pub fn setVoltageMonitor(regs: anytype, enable: bool) u16 {
    rmw8(regs, off_vbattmnselr, vbtmnsel, enable, unlock_pvd);
    return ok;
}

/// `ra8_bkup_get_voltage_monitor_enabled`.
pub fn getVoltageMonitor(regs: anytype, c: anytype, out_opt: ?*bool) u16 {
    const out = out_opt orelse {
        c.err("enabled_out must not be nullptr");
        return null_ptr;
    };
    out.* = (regs.read8(off_vbattmnselr) & vbtmnsel) != 0;
    return ok;
}

/// `ra8_bkup_isr_handle`: clear and dispatch the enabled flags that fired.
pub fn isrHandle(regs: anytype, c: anytype) u16 {
    if (!c.isInitialized()) return not_initialized;
    const fired = regs.read8(off_vbtadsr) & adf_all & (regs.read8(off_vbtadcr1) & ie_all);
    if (fired != 0) {
        rmw8(regs, off_vbtadsr, fired, false, unlock_lpm);
        c.dispatch(fired);
    }
    return ok;
}

// --- tests ---

const std = @import("std");
const b = @This();

const Op = struct { kind: u8, off: usize, value: u32 };

const Fake = struct {
    mem: [0x1000]u8 = @splat(0),
    ops: [160]Op = undefined,
    n: usize = 0,
    reads: usize = 0,
    fn log(self: *Fake, kind: u8, off: usize, value: u32) void {
        if (self.n < self.ops.len) self.ops[self.n] = .{ .kind = kind, .off = off, .value = value };
        self.n += 1;
    }
    pub fn read8(self: *Fake, off: usize) u8 {
        self.reads += 1;
        return self.mem[off];
    }
    pub fn write8(self: *Fake, off: usize, value: u8) void {
        self.log('w', off, value);
        self.mem[off] = value;
    }
    pub fn read32(self: *Fake, off: usize) u32 {
        return std.mem.readInt(u32, self.mem[off..][0..4], .little);
    }
    pub fn write32(self: *Fake, off: usize, value: u32) void {
        self.log('W', off, value);
        std.mem.writeInt(u32, self.mem[off..][0..4], value, .little);
    }
    pub fn prcr(self: *Fake, value: u16) void {
        self.log('p', b.off_prcr, value);
    }
};

const Ctx = struct {
    errs: usize = 0,
    fails: usize = 0,
    infos: usize = 0,
    settles: usize = 0,
    initialized: bool = false,
    dispatched: ?u8 = null,
    pub fn err(self: *Ctx, _: [*:0]const u8) void {
        self.errs += 1;
    }
    pub fn fail(self: *Ctx, _: [*:0]const u8, _: u16) void {
        self.fails += 1;
    }
    pub fn info(self: *Ctx, _: [*:0]const u8) void {
        self.infos += 1;
    }
    pub fn settle(self: *Ctx) void {
        self.settles += 1;
    }
    pub fn setInitialized(self: *Ctx, value: bool) void {
        self.initialized = value;
    }
    pub fn isInitialized(self: *Ctx) bool {
        return self.initialized;
    }
    pub fn dispatch(self: *Ctx, flags: u8) void {
        self.dispatched = flags;
    }
};

fn expectOps(f: *const Fake, want: []const Op) !void {
    try std.testing.expectEqual(want.len, f.n);
    for (want, f.ops[0..f.n]) |w, got| try std.testing.expectEqual(w, got);
}

test "struct layouts match the C header" {
    try std.testing.expectEqual(@as(usize, 3), @sizeOf(b.Config));
    try std.testing.expectEqual(@as(usize, 1), @offsetOf(b.Config, "enable_switch"));
    try std.testing.expectEqual(@as(usize, 5), @sizeOf(b.Status));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(b.Status, "raw_vbtbpsr"));
}

test "init with switch and backup arms VDET, enables VBAE and settles" {
    var f = Fake{};
    var c = Ctx{};
    const cfg = b.Config{ .vdet_level = 3, .enable_switch = true, .enable_backup = true };
    try std.testing.expectEqual(b.ok, b.init(&f, &c, &cfg));
    try expectOps(&f, &.{
        .{ .kind = 'p', .off = b.off_prcr, .value = 0xA502 },
        .{ .kind = 'w', .off = b.off_vbtbpcr2, .value = 0x03 },
        .{ .kind = 'w', .off = b.off_vbtbpcr2, .value = 0x13 },
        .{ .kind = 'w', .off = b.off_vbtber, .value = 0x08 },
        .{ .kind = 'w', .off = b.off_vbtbpsr, .value = 0xFE },
        .{ .kind = 'w', .off = b.off_vbtadsr, .value = 0 },
        .{ .kind = 'p', .off = b.off_prcr, .value = 0xA500 },
    });
    try std.testing.expectEqual(@as(usize, 1), c.settles);
    try std.testing.expect(c.initialized);
}

test "init without switch stops it and leaves VBAE clear" {
    var f = Fake{};
    var c = Ctx{};
    try std.testing.expectEqual(b.ok, b.init(&f, &c, &b.Config{}));
    try std.testing.expectEqual(@as(u32, 0x01), f.ops[1].value);
    try std.testing.expectEqual(b.off_vbtbpcr1, f.ops[1].off);
    try std.testing.expectEqual(@as(u8, 0), f.mem[b.off_vbtber]);
    try std.testing.expectEqual(@as(usize, 0), c.settles);
}

test "init rejects null and out-of-range configs before any write" {
    var f = Fake{};
    var c = Ctx{};
    try std.testing.expectEqual(b.null_ptr, b.init(&f, &c, null));
    try std.testing.expectEqual(b.invalid_arg, b.init(&f, &c, &b.Config{ .vdet_level = 6 }));
    try std.testing.expectEqual(@as(usize, 1), c.errs);
    try std.testing.expectEqual(@as(usize, 1), c.fails);
    try std.testing.expectEqual(@as(usize, 0), f.n);
}

test "deinit drops VBAE, stops the switch and clears the flag" {
    var f = Fake{};
    var c = Ctx{ .initialized = true };
    try std.testing.expectEqual(b.ok, b.deinit(&f, &c));
    try std.testing.expectEqual(@as(u8, 0x01), f.mem[b.off_vbtbpcr1]);
    try std.testing.expect(!c.initialized);
}

test "cold start waits for VBPORM then programs the switch" {
    var f = Fake{};
    var c = Ctx{};
    try std.testing.expectEqual(b.hw_timeout, b.coldStartInit(&f, &c, 2, 5));
    try std.testing.expectEqual(@as(usize, 5), f.reads);
    f.mem[b.off_vbtbpsr] = b.vbporm;
    try std.testing.expectEqual(b.ok, b.coldStartInit(&f, &c, 2, 5));
    try std.testing.expectEqual(@as(u8, 0x12), f.mem[b.off_vbtbpcr2]);
    try std.testing.expectEqual(@as(u8, 0), f.mem[b.off_vbtbpcr1]);
    try std.testing.expect(c.initialized);
    try std.testing.expectEqual(b.invalid_arg, b.coldStartInit(&f, &c, 6, 5));
    try std.testing.expectEqual(b.invalid_arg, b.coldStartInit(&f, &c, 1, 0));
}

test "warm start reports VBPORF once VBPORM is up" {
    var f = Fake{};
    var c = Ctx{};
    var reinit = false;
    f.mem[b.off_vbtbpsr] = b.vbporm | b.vbporf;
    try std.testing.expectEqual(b.ok, b.warmStartCheck(&f, &c, &reinit, 1));
    try std.testing.expect(reinit);
    try std.testing.expectEqual(b.null_ptr, b.warmStartCheck(&f, &c, null, 1));
    try std.testing.expectEqual(b.invalid_arg, b.warmStartCheck(&f, &c, &reinit, 0));
}

test "no-switch init waits for VBPORM low and zeroes the tamper paths" {
    var f = Fake{};
    var c = Ctx{};
    f.mem[b.off_vbtbpsr] = b.vbporm;
    try std.testing.expectEqual(b.hw_timeout, b.noSwitchInit(&f, &c, 3));
    f.mem[b.off_vbtbpsr] = 0;
    @memset(f.mem[b.off_vbtadsr .. b.off_vbtictlr2 + 1], 0xFF);
    try std.testing.expectEqual(b.ok, b.noSwitchInit(&f, &c, 3));
    try std.testing.expectEqual(@as(u8, 0x06), f.mem[b.off_vbtbpcr2]);
    for ([_]usize{ b.off_vbtictlr, b.off_vbtictlr2, b.off_vbtadsr, b.off_vbtadcr1, b.off_vbtadcr2 }) |off| {
        try std.testing.expectEqual(@as(u8, 0), f.mem[off]);
    }
    try std.testing.expect(c.initialized);
}

test "get status decodes VBTBPSR and the tamper flags" {
    var f = Fake{};
    var c = Ctx{};
    var st = b.Status{};
    f.mem[b.off_vbtbpsr] = 0x31;
    f.mem[b.off_vbtadsr] = 0xFD;
    try std.testing.expectEqual(b.ok, b.getStatus(&f, &c, &st));
    try std.testing.expectEqual(b.Status{ .source = 1, .vbatt_r_ok = true, .por_detected = true, .tamper_flags = 0x05, .raw_vbtbpsr = 0x31 }, st);
    try std.testing.expectEqual(b.null_ptr, b.getStatus(&f, &c, null));
}

test "clear status is W0C under PRC1 on each register named" {
    var f = Fake{};
    f.mem[b.off_vbtbpsr] = 0x31;
    f.mem[b.off_vbtadsr] = 0x07;
    try std.testing.expectEqual(b.ok, b.clearStatus(&f, 0x03));
    try std.testing.expectEqual(@as(u8, 0x30), f.mem[b.off_vbtbpsr]);
    try std.testing.expectEqual(@as(u8, 0x04), f.mem[b.off_vbtadsr]);
    try std.testing.expectEqual(@as(usize, 6), f.n);
    try std.testing.expectEqual(@as(u32, 0xA502), f.ops[0].value);
}

test "backup words and bytes round-trip inside a PRC1 window" {
    var f = Fake{};
    var c = Ctx{};
    var w: u32 = 0;
    var by: u8 = 0;
    try std.testing.expectEqual(b.ok, b.writeWord(&f, 31, 0xDEAD_BEEF));
    try std.testing.expectEqual(@as(u32, 0xA502), f.ops[0].value);
    try std.testing.expectEqual(b.ok, b.readWord(&f, &c, 31, &w));
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), w);
    try std.testing.expectEqual(b.ok, b.readByte(&f, &c, 127, &by));
    try std.testing.expectEqual(@as(u8, 0xDE), by);
    try std.testing.expectEqual(b.ok, b.writeByte(&f, 0, 0x5A));
    try std.testing.expectEqual(@as(u8, 0x5A), f.mem[b.off_vbtbkr0]);
}

test "backup accessors range-check and null-check" {
    var f = Fake{};
    var c = Ctx{};
    var w: u32 = 0;
    var by: u8 = 0;
    try std.testing.expectEqual(b.invalid_arg, b.readWord(&f, &c, 32, &w));
    try std.testing.expectEqual(b.invalid_arg, b.writeWord(&f, 32, 1));
    try std.testing.expectEqual(b.invalid_arg, b.readByte(&f, &c, 128, &by));
    try std.testing.expectEqual(b.invalid_arg, b.writeByte(&f, 128, 1));
    try std.testing.expectEqual(b.null_ptr, b.readWord(&f, &c, 0, null));
    try std.testing.expectEqual(b.null_ptr, b.readByte(&f, &c, 0, null));
    try std.testing.expectEqual(@as(usize, 2), c.errs);
    try std.testing.expectEqual(@as(usize, 0), f.n);
}

test "zero all clears 128 bytes in one window" {
    var f = Fake{};
    @memset(f.mem[b.off_vbtbkr0 .. b.off_vbtbkr0 + 128], 0xAA);
    try std.testing.expectEqual(b.ok, b.zeroAll(&f));
    try std.testing.expectEqual(@as(usize, 130), f.n);
    for (f.mem[b.off_vbtbkr0 .. b.off_vbtbkr0 + 128]) |v| try std.testing.expectEqual(@as(u8, 0), v);
}

test "voltage monitor uses PRC3 and reads back" {
    var f = Fake{};
    var c = Ctx{};
    var on = false;
    try std.testing.expectEqual(b.ok, b.setVoltageMonitor(&f, true));
    try std.testing.expectEqual(@as(u32, 0xA508), f.ops[0].value);
    try std.testing.expectEqual(b.ok, b.getVoltageMonitor(&f, &c, &on));
    try std.testing.expect(on);
    try std.testing.expectEqual(b.null_ptr, b.getVoltageMonitor(&f, &c, null));
}

test "isr clears and dispatches only enabled flags that fired" {
    var f = Fake{};
    var c = Ctx{};
    try std.testing.expectEqual(b.not_initialized, b.isrHandle(&f, &c));
    c.initialized = true;
    f.mem[b.off_vbtadsr] = 0x06;
    f.mem[b.off_vbtadcr1] = 0x13;
    try std.testing.expectEqual(b.ok, b.isrHandle(&f, &c));
    try std.testing.expectEqual(@as(?u8, 0x02), c.dispatched);
    try std.testing.expectEqual(@as(u8, 0x04), f.mem[b.off_vbtadsr]);
}
