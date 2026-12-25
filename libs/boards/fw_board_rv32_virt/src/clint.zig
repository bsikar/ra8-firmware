//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! QEMU `virt` RISC-V CLINT (Core-Local Interruptor) timer and software
//! interrupt driver for RV32IMC (`0x0200_0000`, 10 MHz timebase) (RA8FW-1830).

const std = @import("std");
const builtin = @import("builtin");

pub const is_riscv32_target: bool =
    builtin.target.cpu.arch == .riscv32 and builtin.target.os.tag == .freestanding;

pub const regs = struct {
    pub const base: usize = 0x0200_0000;
    pub const msip_hart0: usize = base + 0x0000;
    pub const mtimecmp_lo_hart0: usize = base + 0x4000;
    pub const mtimecmp_hi_hart0: usize = base + 0x4004;
    pub const mtime_lo: usize = base + 0xBFF8;
    pub const mtime_hi: usize = base + 0xBFFC;
};

pub const default_timebase_hz: u64 = 10_000_000;

pub const TimerError = error{
    InvalidFrequency,
};

pub fn ticksPerInterval(timebase_hz: u64, tick_hz: u64) TimerError!u64 {
    if (timebase_hz == 0 or tick_hz == 0 or tick_hz > timebase_hz) {
        return TimerError.InvalidFrequency;
    }
    return timebase_hz / tick_hz;
}

pub fn readSplit64(ctx: anytype, readLo: fn (@TypeOf(ctx)) u32, readHi: fn (@TypeOf(ctx)) u32) u64 {
    while (true) {
        const hi1 = readHi(ctx);
        const lo = readLo(ctx);
        const hi2 = readHi(ctx);
        if (hi1 == hi2) {
            return (@as(u64, hi1) << 32) | @as(u64, lo);
        }
    }
}

pub fn writeSplit64(
    ctx: anytype,
    val: u64,
    writeLo: fn (@TypeOf(ctx), u32) void,
    writeHi: fn (@TypeOf(ctx), u32) void,
) void {
    writeHi(ctx, 0xFFFF_FFFF);
    writeLo(ctx, @truncate(val));
    writeHi(ctx, @truncate(val >> 32));
}

pub const Controller = struct {
    timebase_hz: u64 = default_timebase_hz,
    shadow_mtime: u64 = 0,
    shadow_mtimecmp: u64 = std.math.maxInt(u64),
    shadow_msip: u32 = 0,
    hardware_mmio: bool = is_riscv32_target,

    pub fn init(timebase_hz: u64, hardware_mmio: bool) Controller {
        return .{
            .timebase_hz = timebase_hz,
            .hardware_mmio = hardware_mmio and is_riscv32_target,
        };
    }

    pub fn readMtime(self: *const Controller) u64 {
        if (!self.hardware_mmio) return self.shadow_mtime;
        const Hw = struct {
            fn lo(_: u8) u32 {
                return @as(*volatile u32, @ptrFromInt(regs.mtime_lo)).*;
            }
            fn hi(_: u8) u32 {
                return @as(*volatile u32, @ptrFromInt(regs.mtime_hi)).*;
            }
        };
        return readSplit64(@as(u8, 0), Hw.lo, Hw.hi);
    }

    pub fn writeMtimecmp(self: *Controller, target: u64) void {
        self.shadow_mtimecmp = target;
        if (!self.hardware_mmio) return;
        const Hw = struct {
            fn lo(_: u8, v: u32) void {
                @as(*volatile u32, @ptrFromInt(regs.mtimecmp_lo_hart0)).* = v;
            }
            fn hi(_: u8, v: u32) void {
                @as(*volatile u32, @ptrFromInt(regs.mtimecmp_hi_hart0)).* = v;
            }
        };
        writeSplit64(@as(u8, 0), target, Hw.lo, Hw.hi);
    }

    pub fn scheduleNextTick(self: *Controller, delta_ticks: u64) u64 {
        const next = self.readMtime() +% delta_ticks;
        self.writeMtimecmp(next);
        return next;
    }

    pub fn setSoftIrq(self: *Controller, asserted: bool) void {
        const val: u32 = if (asserted) 1 else 0;
        self.shadow_msip = val;
        if (self.hardware_mmio) {
            @as(*volatile u32, @ptrFromInt(regs.msip_hart0)).* = val;
        }
    }

    fn advanceMock(self: *Controller, delta_ticks: u64) bool {
        self.shadow_mtime +%= delta_ticks;
        return self.shadow_mtime >= self.shadow_mtimecmp;
    }
};

test "readSplit64 retries across 32-bit hi rollover without tearing" {
    const Mock = struct {
        step: usize = 0,
        fn readHi(self: *@This()) u32 {
            const vals = [_]u32{ 0x0000_0001, 0x0000_0002, 0x0000_0002, 0x0000_0002 };
            const v = vals[self.step];
            self.step += 1;
            return v;
        }
        fn readLo(self: *@This()) u32 {
            return if (self.step == 1) 0xFFFF_FFFF else 0x0000_0005;
        }
    };
    var mock = Mock{};
    const got = readSplit64(&mock, Mock.readLo, Mock.readHi);
    try std.testing.expectEqual(@as(u64, 0x0000_0002_0000_0005), got);
}

test "writeSplit64 sets hi=0xFFFFFFFF before lo then final hi" {
    const Log = struct {
        writes: [3]struct { is_hi: bool, val: u32 } = undefined,
        count: usize = 0,
        fn writeLo(self: *@This(), v: u32) void {
            self.writes[self.count] = .{ .is_hi = false, .val = v };
            self.count += 1;
        }
        fn writeHi(self: *@This(), v: u32) void {
            self.writes[self.count] = .{ .is_hi = true, .val = v };
            self.count += 1;
        }
    };
    var log = Log{};
    writeSplit64(&log, 0x0000_0003_1234_5678, Log.writeLo, Log.writeHi);
    try std.testing.expectEqual(@as(usize, 3), log.count);
    try std.testing.expect(log.writes[0].is_hi and log.writes[0].val == 0xFFFF_FFFF);
    try std.testing.expect(!log.writes[1].is_hi and log.writes[1].val == 0x1234_5678);
    try std.testing.expect(log.writes[2].is_hi and log.writes[2].val == 0x0000_0003);
}

test "CLINT Controller schedules 100 Hz tick and detects expiry" {
    const delta = try ticksPerInterval(default_timebase_hz, 100);
    try std.testing.expectEqual(@as(u64, 100_000), delta);

    var clint = Controller.init(default_timebase_hz, false);
    const target = clint.scheduleNextTick(delta);
    try std.testing.expectEqual(delta, target);
    try std.testing.expect(!clint.advanceMock(delta - 1));
    try std.testing.expect(clint.advanceMock(1));

    clint.setSoftIrq(true);
    try std.testing.expectEqual(@as(u32, 1), clint.shadow_msip);
}

test "ticksPerInterval rejects zero and above-timebase frequencies" {
    try std.testing.expectError(error.InvalidFrequency, ticksPerInterval(default_timebase_hz, 0));
    try std.testing.expectError(error.InvalidFrequency, ticksPerInterval(100, 1000));
    try std.testing.expectEqual(@as(u64, 1), try ticksPerInterval(1000, 1000));
}
