//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points and `MmioBus` DI driver for `ra8_mpu`.
//!
//! Validation and encoding rules live in `internal/root.zig`. Register access
//! is routed through `ra8_hal.mmio` (`AbsMmio` on freestanding Arm with zero
//! `.data`/`.bss` footprint so `ra8_mpu_apply_boot_map()` stays safe from
//! `SystemInit()` before `.data` init; injectable `MmioBus` / `ByteBank` in
//! host unit tests).
//!
//! Register layout and field positions follow the Arm Cortex-M85 TRM "MPU
//! register summary"; SHCSR.MEMFAULTENA follows Armv8-M ARM B3.2.10.

const std = @import("std");
const builtin = @import("builtin");
const build_config = @import("build_config");
const implementation = @import("internal/root.zig");
const hal = @import("ra8_hal");
const mmio = hal.mmio;

pub const MmioBus = mmio.MmioBus;

/// One MPU region descriptor.
pub const Region = implementation.Region;
/// Whole-MPU static configuration.
pub const Config = implementation.Config;

/// Subset of `ra8_err_t` this library returns.
pub const MpuError = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    null_ptr = 0x504,
};

const tag: [:0]const u8 = "MPU";

const compat = @import("compat_exports.zig");

pub const setErrorLogHook = compat.setErrorLogHook;
pub const setBarrierHooks = compat.setBarrierHooks;

inline fn dsb() void {
    if (build_config.off_target) {
        compat.offTargetDsb();
    } else {
        asm volatile ("dsb sy" ::: .{ .memory = true });
    }
}

inline fn isb() void {
    if (build_config.off_target) {
        compat.offTargetIsb();
    } else {
        asm volatile ("isb sy" ::: .{ .memory = true });
    }
}

/// Architectural Cortex-M85 MPU register block (`RMpuRegs`).
pub const Regs = extern struct {
    TYPE: u32 = 0,
    CTRL: u32 = 0,
    RNR: u32 = 0,
    RBAR: u32 = 0,
    RLAR: u32 = 0,
    RBAR_A1: u32 = 0,
    RLAR_A1: u32 = 0,
    RBAR_A2: u32 = 0,
    RLAR_A2: u32 = 0,
    RBAR_A3: u32 = 0,
    RLAR_A3: u32 = 0,
    reserved0: u32 = 0,
    MAIR0: u32 = 0,
    MAIR1: u32 = 0,
};

comptime {
    std.debug.assert(@offsetOf(Regs, "TYPE") == 0x00);
    std.debug.assert(@offsetOf(Regs, "CTRL") == 0x04);
    std.debug.assert(@offsetOf(Regs, "RNR") == 0x08);
    std.debug.assert(@offsetOf(Regs, "RBAR") == 0x0C);
    std.debug.assert(@offsetOf(Regs, "RLAR") == 0x10);
    std.debug.assert(@offsetOf(Regs, "MAIR0") == 0x30);
    std.debug.assert(@offsetOf(Regs, "MAIR1") == 0x34);
    std.debug.assert(@sizeOf(Regs) == 0x38);
}

/// Architectural MPU base address.
pub const core_base_addr: usize = 0xE000ED90;
/// SCB->SHCSR (Armv8-M ARM B3.2.10).
pub const shcsr_addr: usize = 0xE000ED24;
/// SHCSR.MEMFAULTENA, bit 16.
pub const shcsr_memfaultena: u32 = 1 << 16;

const off_type: usize = @offsetOf(Regs, "TYPE");
const off_ctrl: usize = @offsetOf(Regs, "CTRL");
const off_rnr: usize = @offsetOf(Regs, "RNR");
const off_rbar: usize = @offsetOf(Regs, "RBAR");
const off_rlar: usize = @offsetOf(Regs, "RLAR");
const off_mair0: usize = @offsetOf(Regs, "MAIR0");
const off_mair1: usize = @offsetOf(Regs, "MAIR1");

/// Injectable MPU register-bus driver for pure-Zig callers and host unit tests.
pub const Driver = struct {
    bus: MmioBus,
    barrier_dsb: *const fn () void = &noopBarrier,
    barrier_isb: *const fn () void = &noopBarrier,
    log_error: *const fn (msg: [:0]const u8) void = &noopLog,

    fn noopBarrier() void {}
    fn noopLog(_: [:0]const u8) void {}

    fn readReg(self: Driver, off: usize) u32 {
        return self.bus.read32(core_base_addr + off);
    }

    fn writeReg(self: Driver, off: usize, val: u32) void {
        self.bus.write32(core_base_addr + off, val);
    }

    pub fn dregionCount(self: Driver) u8 {
        return implementation.dregionOf(self.readReg(off_type));
    }

    fn programRegion(self: Driver, region: u8, r: *const Region) void {
        self.writeReg(off_rnr, region);
        self.writeReg(off_rbar, implementation.buildRbar(r));
        self.writeReg(off_rlar, implementation.buildRlar(r));
    }

    fn clearRegion(self: Driver, region: u8) void {
        self.writeReg(off_rnr, region);
        self.writeReg(off_rlar, 0);
    }

    fn validateCfg(self: Driver, cfg: *const Config) MpuError {
        if (cfg.region_count > self.dregionCount()) return .invalid_arg;
        if (cfg.region_count > 0 and cfg.regions == null) return .null_ptr;
        const regions = cfg.regions orelse return .ok;
        for (0..cfg.region_count) |i| {
            if (implementation.checkRegion(&regions[i]) != .ok) return .invalid_arg;
            for (0..i) |j| {
                if (implementation.regionsOverlap(&regions[j], &regions[i])) return .invalid_arg;
            }
        }
        return .ok;
    }

    pub fn configure(self: Driver, cfg: ?*const Config) MpuError {
        const config = cfg orelse {
            self.log_error("cfg must not be nullptr");
            return .null_ptr;
        };
        const verdict = self.validateCfg(config);
        if (verdict != .ok) return verdict;

        self.writeReg(off_ctrl, 0);
        self.barrier_dsb();
        self.barrier_isb();
        self.writeReg(off_mair0, config.mair0);
        self.writeReg(off_mair1, config.mair1);

        if (config.regions) |regions| {
            for (0..config.region_count) |i| {
                self.programRegion(@intCast(i), &regions[i]);
            }
        }
        const implemented = self.dregionCount();
        for (config.region_count..implemented) |i| {
            self.clearRegion(@intCast(i));
        }
        self.barrier_dsb();
        self.writeReg(off_ctrl, implementation.buildCtrl(config));
        self.barrier_dsb();
        self.barrier_isb();

        self.bus.rmw32(shcsr_addr, 0, shcsr_memfaultena);
        return .ok;
    }

    pub fn enable(self: Driver) MpuError {
        self.barrier_dsb();
        self.writeReg(off_ctrl, self.readReg(off_ctrl) | implementation.ctrl_enable);
        self.barrier_dsb();
        self.barrier_isb();
        return .ok;
    }

    pub fn disable(self: Driver) MpuError {
        self.barrier_dsb();
        self.writeReg(off_ctrl, self.readReg(off_ctrl) & ~implementation.ctrl_enable);
        self.barrier_dsb();
        self.barrier_isb();
        return .ok;
    }

    pub fn setRegion(self: Driver, region: u8, region_cfg: ?*const Region) MpuError {
        const descriptor = region_cfg orelse {
            self.log_error("region_cfg must not be nullptr");
            return .null_ptr;
        };
        if (region >= self.dregionCount()) return .invalid_arg;
        if (implementation.checkRegion(descriptor) != .ok) return .invalid_arg;
        self.clearRegion(region);
        self.barrier_dsb();
        self.programRegion(region, descriptor);
        self.barrier_dsb();
        self.barrier_isb();
        return .ok;
    }

    pub fn applyBootMap(self: Driver) MpuError {
        const implemented = self.dregionCount();
        if (implemented < implementation.boot_region_count) return .invalid_arg;

        self.writeReg(off_ctrl, 0);
        self.writeReg(off_mair0, implementation.boot_mair0);
        self.writeReg(off_mair1, implementation.boot_mair1);

        for (implementation.boot_region_count..implemented) |i| {
            self.clearRegion(@intCast(i));
        }
        for (0..implementation.boot_region_count) |j| {
            self.programRegion(@intCast(j), &implementation.boot_regions[j]);
        }

        self.barrier_dsb();
        self.writeReg(off_ctrl, implementation.ctrl_enable | implementation.ctrl_privdefena);
        self.bus.rmw32(shcsr_addr, 0, shcsr_memfaultena);
        self.barrier_dsb();
        self.barrier_isb();
        return .ok;
    }

    pub fn isEnabled(self: Driver) bool {
        return (self.readReg(off_ctrl) & implementation.ctrl_enable) != 0;
    }
};

// Host unit tests address a module-local fake register block via an MmioBus
// adapter without linking `ra8_fake_mmap.o`. Production freestanding builds
// emit literal volatile MMIO with zero `.data`/`.bss` so `SystemInit()` can
// call `ra8_mpu_apply_boot_map()` before `.data` initialization.
const fake = if (builtin.is_test) struct {
    var regs_block: Regs = .{};
    var shcsr_word: u32 = 0;

    fn read32(_: *anyopaque, addr: usize) u32 {
        if (addr == shcsr_addr) return shcsr_word;
        if (addr >= core_base_addr and addr + 4 <= core_base_addr + @sizeOf(Regs)) {
            const bytes: [*]const u8 = @ptrCast(&regs_block);
            const off = addr - core_base_addr;
            return std.mem.readInt(u32, bytes[off..][0..4], .little);
        }
        return 0;
    }

    fn write32(_: *anyopaque, addr: usize, val: u32) void {
        if (addr == shcsr_addr) {
            shcsr_word = val;
            return;
        }
        if (addr >= core_base_addr and addr + 4 <= core_base_addr + @sizeOf(Regs)) {
            const bytes: [*]u8 = @ptrCast(&regs_block);
            const off = addr - core_base_addr;
            std.mem.writeInt(u32, bytes[off..][0..4], val, .little);
        }
    }

    fn read8(_: *anyopaque, _: usize) u8 {
        return 0;
    }
    fn write8(_: *anyopaque, _: usize, _: u8) void {}
    fn read16(_: *anyopaque, _: usize) u16 {
        return 0;
    }
    fn write16(_: *anyopaque, _: usize, _: u16) void {}

    const vtable: MmioBus.VTable = .{
        .read8 = &read8,
        .write8 = &write8,
        .read16 = &read16,
        .write16 = &write16,
        .read32 = &read32,
        .write32 = &write32,
    };

    var token: u8 = 0;

    fn bus() MmioBus {
        return .{ .ptr = @ptrCast(&token), .vtable = &vtable };
    }
} else struct {};

fn hwLogError(msg: [:0]const u8) void {
    compat.emitError(tag.ptr, msg.ptr);
}

fn hwDsbFn() void {
    dsb();
}

fn hwIsbFn() void {
    isb();
}

inline fn activeDriver() Driver {
    return .{
        .bus = if (builtin.is_test) fake.bus() else MmioBus.hardware(),
        .barrier_dsb = &hwDsbFn,
        .barrier_isb = &hwIsbFn,
        .log_error = &hwLogError,
    };
}

/// Test-only view of the register block driven by the C-ABI compat exports.
pub fn testRegs() *volatile Regs {
    if (!builtin.is_test) @compileError("test-only accessor");
    return &fake.regs_block;
}

/// Test-only view of the SHCSR word driven by the C-ABI compat exports.
pub fn testShcsr() *volatile u32 {
    if (!builtin.is_test) @compileError("test-only accessor");
    return &fake.shcsr_word;
}

// =========================================================================
// Pure-Zig MPU entry points (C-ABI archive exports isolated in compat_exports.zig)
// =========================================================================

pub fn configure(cfg: ?*const Config) u16 {
    return @backingInt(activeDriver().configure(cfg));
}

pub fn enable() u16 {
    return @backingInt(activeDriver().enable());
}

pub fn disable() u16 {
    return @backingInt(activeDriver().disable());
}

pub fn setRegion(region: u8, region_cfg: ?*const Region) u16 {
    return @backingInt(activeDriver().setRegion(region, region_cfg));
}

pub fn bootMap(out_count: ?*u8) ?[*]const Region {
    const count = out_count orelse return null;
    count.* = implementation.boot_region_count;
    return &implementation.boot_regions;
}

/// Install the canonical 5-region boot map and enable the MPU.
///
/// Freestanding builds perform literal volatile MMIO reads/writes with zero
/// `.data` / `.bss` writes and no logging, so reset code can call it before
/// `.data` initialization.
pub fn applyBootMap() u16 {
    if (comptime builtin.os.tag == .freestanding) {
        const mpu: *volatile Regs = @ptrFromInt(core_base_addr);
        const implemented = implementation.dregionOf(mpu.TYPE);
        if (implemented < implementation.boot_region_count) {
            return @backingInt(MpuError.invalid_arg);
        }
        mpu.CTRL = 0;
        mpu.MAIR0 = implementation.boot_mair0;
        mpu.MAIR1 = implementation.boot_mair1;
        for (implementation.boot_region_count..implemented) |i| {
            mpu.RNR = @intCast(i);
            mpu.RLAR = 0;
        }
        for (0..implementation.boot_region_count) |j| {
            mpu.RNR = @intCast(j);
            mpu.RBAR = implementation.buildRbar(&implementation.boot_regions[j]);
            mpu.RLAR = implementation.buildRlar(&implementation.boot_regions[j]);
        }
        dsb();
        mpu.CTRL = implementation.ctrl_enable | implementation.ctrl_privdefena;
        @as(*volatile u32, @ptrFromInt(shcsr_addr)).* |= shcsr_memfaultena;
        dsb();
        isb();
        return @backingInt(MpuError.ok);
    }
    return @backingInt(activeDriver().applyBootMap());
}

pub fn isEnabled() u8 {
    return if (activeDriver().isEnabled()) 1 else 0;
}

pub const ra8_mpu_configure = configure;
pub const ra8_mpu_enable = enable;
pub const ra8_mpu_disable = disable;
pub const ra8_mpu_set_region = setRegion;
pub const ra8_mpu_boot_map = bootMap;
pub const ra8_mpu_apply_boot_map = applyBootMap;
pub const ra8_mpu_is_enabled = isEnabled;

comptime {
    if (!builtin.is_test) {
        _ = compat.Export(@This());
    }
}

test "Driver injects SparseBank via MmioBus without global state" {
    var bank = mmio.SparseBank(32){};
    bank.set(core_base_addr + off_type, 8 << 8);
    const drv: Driver = .{ .bus = bank.bus() };

    try std.testing.expectEqual(@as(u8, 8), drv.dregionCount());
    try std.testing.expectEqual(MpuError.ok, drv.applyBootMap());
    try std.testing.expect(drv.isEnabled());
    try std.testing.expectEqual(implementation.boot_mair0, bank.get(core_base_addr + off_mair0));
    try std.testing.expectEqual(implementation.boot_mair1, bank.get(core_base_addr + off_mair1));

    try std.testing.expectEqual(MpuError.ok, drv.disable());
    try std.testing.expect(!drv.isEnabled());
    try std.testing.expectEqual(MpuError.ok, drv.enable());
    try std.testing.expect(drv.isEnabled());
}

test "ra8_mpu_configure, enable, disable, and set_region drive register block" {
    const mpu = testRegs();
    mpu.* = .{};
    mpu.TYPE = 8 << 8;
    testShcsr().* = 0;

    try std.testing.expectEqual(@backingInt(MpuError.null_ptr), ra8_mpu_configure(null));

    const region: Region = .{
        .base = 0x2200_0000,
        .size = 0x10000,
        .priv = 1,
        .unpriv = 0,
        .executable = false,
        .shareable = 0,
        .attr_idx = 1,
    };
    const cfg: Config = .{
        .regions = @ptrCast(&region),
        .region_count = 1,
        .mair0 = 0x00FF_4400,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };
    try std.testing.expectEqual(@backingInt(MpuError.ok), ra8_mpu_configure(&cfg));
    try std.testing.expectEqual(@as(u8, 1), ra8_mpu_is_enabled());
    try std.testing.expect((testShcsr().* & shcsr_memfaultena) != 0);

    try std.testing.expectEqual(@backingInt(MpuError.ok), ra8_mpu_disable());
    try std.testing.expectEqual(@as(u8, 0), ra8_mpu_is_enabled());
    try std.testing.expectEqual(@backingInt(MpuError.ok), ra8_mpu_enable());
    try std.testing.expectEqual(@as(u8, 1), ra8_mpu_is_enabled());

    try std.testing.expectEqual(@backingInt(MpuError.null_ptr), ra8_mpu_set_region(0, null));
    try std.testing.expectEqual(@backingInt(MpuError.invalid_arg), ra8_mpu_set_region(8, &region));
    try std.testing.expectEqual(@backingInt(MpuError.ok), ra8_mpu_set_region(0, &region));
}

test "ra8_mpu_apply_boot_map installs 5 regions and checks DREGION capacity" {
    const mpu = testRegs();
    mpu.* = .{};
    mpu.TYPE = 4 << 8;
    try std.testing.expectEqual(@backingInt(MpuError.invalid_arg), ra8_mpu_apply_boot_map());

    mpu.TYPE = 8 << 8;
    try std.testing.expectEqual(@backingInt(MpuError.ok), ra8_mpu_apply_boot_map());
    try std.testing.expectEqual(implementation.boot_mair0, mpu.MAIR0);
    try std.testing.expectEqual(implementation.boot_mair1, mpu.MAIR1);
    try std.testing.expectEqual(@as(u8, 1), ra8_mpu_is_enabled());

    var count: u8 = 0;
    try std.testing.expect(ra8_mpu_boot_map(&count) != null);
    try std.testing.expectEqual(implementation.boot_region_count, count);
    try std.testing.expect(ra8_mpu_boot_map(null) == null);
}
