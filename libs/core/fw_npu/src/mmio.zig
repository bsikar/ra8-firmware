//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Arm Ethos-U55 APB MMIO register definitions and job dispatcher matching
//! `ra8_npu_regs` (RA8P1 base `0x4014_0000`, 4 KiB window).
//! Supports direct volatile hardware MMIO on RA8P1 and deterministic mock MMIO
//! recording/execution for host unit and parity tests.

const std = @import("std");

pub const ra8p1_base_addr: usize = 0x4014_0000;
pub const window_bytes: usize = 0x1000;
pub const elc_event_npu_irq: u16 = 0x067;
pub const max_regions: usize = 8;

// Confirmed Ethos-U55 APB register byte offsets.
pub const off_id: usize = 0x0000;
pub const off_status: usize = 0x0004;
pub const off_cmd: usize = 0x0008;
pub const off_reset: usize = 0x000C;
pub const off_qbase_lo: usize = 0x0010;
pub const off_qbase_hi: usize = 0x0014;
pub const off_qread: usize = 0x0018;
pub const off_qconfig: usize = 0x001C;
pub const off_qsize: usize = 0x0020;
pub const off_prot: usize = 0x0024;
pub const off_config: usize = 0x0028;
pub const off_regioncfg: usize = 0x003C;
pub const off_basep0_lo: usize = 0x0080;

pub const reg_hi_offset: usize = 0x0004;
pub const basep_stride: usize = 0x0008;

// NPU_CMD bit masks.
pub const cmd_run_bit: u32 = 1 << 0;
pub const cmd_clear_irq_bit: u32 = 1 << 1;
pub const cmd_clock_q_bit: u32 = 1 << 2;
pub const cmd_power_q_bit: u32 = 1 << 3;

// NPU_STATUS bit masks.
pub const status_state_bit: u32 = 1 << 0;
pub const status_irq_raised_bit: u32 = 1 << 1;
pub const status_bus_error_bit: u32 = 1 << 2;
pub const status_reset_bit: u32 = 1 << 3;
pub const status_cmd_parse_bit: u32 = 1 << 4;
pub const status_cmd_end_bit: u32 = 1 << 5;
pub const status_pmu_irq_bit: u32 = 1 << 6;
pub const status_wd_fault_bit: u32 = 1 << 7;
pub const status_ecc_fault_bit: u32 = 1 << 8;
pub const status_fault_mask: u32 = status_bus_error_bit |
    status_cmd_parse_bit |
    status_wd_fault_bit |
    status_ecc_fault_bit;

pub const default_reset_polls: u32 = 100_000;
pub const default_job_polls: u32 = 2_000_000;

pub const Error = error{
    NotInitialized,
    InvalidStream,
    TooManyRegions,
    UnalignedStream,
    ResetTimeout,
    JobTimeout,
    BusError,
    CmdParseError,
    WeightDecoderFault,
    EccFault,
    HardwareFault,
};

pub const Status = struct {
    raw: u32,
    running: bool,
    irq_raised: bool,
    cmd_end: bool,
    resetting: bool,
    fault: bool,

    pub fn decode(raw: u32) Status {
        return .{
            .raw = raw,
            .running = (raw & status_state_bit) != 0,
            .irq_raised = (raw & status_irq_raised_bit) != 0,
            .cmd_end = (raw & status_cmd_end_bit) != 0,
            .resetting = (raw & status_reset_bit) != 0,
            .fault = (raw & status_fault_mask) != 0,
        };
    }

    pub fn faultError(self: Status) ?Error {
        if ((self.raw & status_bus_error_bit) != 0) return error.BusError;
        if ((self.raw & status_cmd_parse_bit) != 0) return error.CmdParseError;
        if ((self.raw & status_wd_fault_bit) != 0) return error.WeightDecoderFault;
        if ((self.raw & status_ecc_fault_bit) != 0) return error.EccFault;
        if (self.fault) return error.HardwareFault;
        return null;
    }
};

pub const Job = struct {
    cmd_stream_addr: u64,
    cmd_stream_bytes: u32,
    region_count: u8,
    region_base: [max_regions]u64 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
    qconfig: u32 = 0,
    regioncfg: u32 = 0,
};

/// Direct hardware volatile MMIO accessor for Renesas RA8P1 (`0x4014_0000`).
pub const VolatileBus = struct {
    base: usize = ra8p1_base_addr,

    pub fn read32(self: VolatileBus, offset: usize) u32 {
        const ptr: *const volatile u32 = @ptrFromInt(self.base + offset);
        return ptr.*;
    }

    pub fn write32(self: VolatileBus, offset: usize, value: u32) void {
        const ptr: *volatile u32 = @ptrFromInt(self.base + offset);
        ptr.* = value;
    }
};

/// Recorded MMIO write entry for host verification.
pub const WriteLogEntry = struct {
    offset: u16,
    value: u32,
};

/// Deterministic host mock of the Ethos-U55 APB register window.
pub const MockBus = struct {
    pub const log_capacity: usize = 128;

    npu_id: u32 = 0x1006_0000,
    npu_config: u32 = 0x0000_0008, // 256 MACs (log2(256)=8)
    npu_prot: u32 = 0x0000_0000,
    status: u32 = 0,
    cmd: u32 = 0,
    qbase_lo: u32 = 0,
    qbase_hi: u32 = 0,
    qread: u32 = 0,
    qconfig: u32 = 0,
    qsize: u32 = 0,
    regioncfg: u32 = 0,
    basep_lo: [max_regions]u32 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
    basep_hi: [max_regions]u32 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },

    /// Number of status polls that report `reset` busy after a write to RESET.
    reset_busy_polls: u32 = 0,
    /// Number of status polls that report `running` after CMD.run before completing.
    run_busy_polls: u32 = 1,
    /// Fault bits injected upon job completion (0 = clean completion).
    inject_fault_bits: u32 = 0,
    /// Optional callback invoked when `NPU_CMD.run` transitions the mock NPU.
    on_run: ?*const fn (bus: *MockBus) void = null,
    /// Context pointer available to `on_run`.
    user_ctx: ?*anyopaque = null,

    reset_count: u32 = 0,
    run_count: u32 = 0,
    irq_clear_count: u32 = 0,
    writes: [log_capacity]WriteLogEntry = undefined,
    write_len: usize = 0,

    pub fn qbase64(self: *const MockBus) u64 {
        return @as(u64, self.qbase_lo) | (@as(u64, self.qbase_hi) << 32);
    }

    pub fn basep64(self: *const MockBus, idx: usize) u64 {
        return @as(u64, self.basep_lo[idx]) | (@as(u64, self.basep_hi[idx]) << 32);
    }

    pub fn read32(self: *MockBus, offset: usize) u32 {
        return switch (offset) {
            off_id => self.npu_id,
            off_status => blk: {
                if ((self.status & status_reset_bit) != 0) {
                    if (self.reset_busy_polls > 0) {
                        self.reset_busy_polls -= 1;
                    } else {
                        self.status &= ~status_reset_bit;
                    }
                } else if ((self.status & status_state_bit) != 0) {
                    if (self.run_busy_polls > 0) {
                        self.run_busy_polls -= 1;
                    } else {
                        self.status &= ~status_state_bit;
                        self.status |= status_irq_raised_bit | status_cmd_end_bit | self.inject_fault_bits;
                        self.qread = self.qsize;
                    }
                }
                break :blk self.status;
            },
            off_cmd => self.cmd,
            off_qbase_lo => self.qbase_lo,
            off_qbase_hi => self.qbase_hi,
            off_qread => self.qread,
            off_qconfig => self.qconfig,
            off_qsize => self.qsize,
            off_prot => self.npu_prot,
            off_config => self.npu_config,
            off_regioncfg => self.regioncfg,
            else => blk: {
                if (offset >= off_basep0_lo and offset < off_basep0_lo + max_regions * basep_stride) {
                    const rel = offset - off_basep0_lo;
                    const idx = rel / basep_stride;
                    break :blk if ((rel % basep_stride) == 0) self.basep_lo[idx] else self.basep_hi[idx];
                }
                break :blk 0;
            },
        };
    }

    pub fn write32(self: *MockBus, offset: usize, value: u32) void {
        if (self.write_len < log_capacity) {
            self.writes[self.write_len] = .{ .offset = @intCast(offset), .value = value };
            self.write_len += 1;
        }
        switch (offset) {
            off_reset => {
                self.reset_count += 1;
                self.status = if (self.reset_busy_polls > 0) status_reset_bit else 0;
                self.qread = 0;
            },
            off_cmd => {
                self.cmd = value;
                if ((value & cmd_clear_irq_bit) != 0) {
                    self.irq_clear_count += 1;
                    self.status &= ~status_irq_raised_bit;
                }
                if ((value & cmd_run_bit) != 0) {
                    self.run_count += 1;
                    self.qread = 0;
                    self.status = status_state_bit;
                    if (self.on_run) |cb| cb(self);
                }
            },
            off_qbase_lo => self.qbase_lo = value,
            off_qbase_hi => self.qbase_hi = value,
            off_qconfig => self.qconfig = value,
            off_qsize => self.qsize = value,
            off_regioncfg => self.regioncfg = value,
            else => {
                if (offset >= off_basep0_lo and offset < off_basep0_lo + max_regions * basep_stride) {
                    const rel = offset - off_basep0_lo;
                    const idx = rel / basep_stride;
                    if ((rel % basep_stride) == 0) {
                        self.basep_lo[idx] = value;
                    } else {
                        self.basep_hi[idx] = value;
                    }
                }
            },
        }
    }
};

/// Generic Ethos-U55 MMIO driver parameterized on `Bus` (`VolatileBus` or `*MockBus`).
pub fn Driver(comptime Bus: type) type {
    return struct {
        bus: Bus,
        initialized: bool = false,
        job_submitted: bool = false,

        const Self = @This();

        pub fn init(bus: Bus) Self {
            return .{ .bus = bus };
        }

        pub fn reset(self: *Self, max_polls: u32) Error!void {
            self.bus.write32(off_reset, 0);
            var polls: u32 = 0;
            while (polls < max_polls) : (polls += 1) {
                const st = Status.decode(self.bus.read32(off_status));
                if (!st.resetting) {
                    self.initialized = true;
                    self.job_submitted = false;
                    return;
                }
            }
            return error.ResetTimeout;
        }

        pub fn readId(self: *Self) Error!u32 {
            if (!self.initialized) return error.NotInitialized;
            return self.bus.read32(off_id);
        }

        pub fn readStatus(self: *Self) Error!Status {
            if (!self.initialized) return error.NotInitialized;
            return Status.decode(self.bus.read32(off_status));
        }

        pub fn readQRead(self: *Self) Error!u32 {
            if (!self.initialized) return error.NotInitialized;
            return self.bus.read32(off_qread);
        }

        pub fn clearIrq(self: *Self) Error!void {
            if (!self.initialized) return error.NotInitialized;
            self.bus.write32(off_cmd, cmd_clear_irq_bit);
        }

        /// Program QBASE/QSIZE/QCONFIG/REGIONCFG and BASEP0..7 for a job.
        pub fn submit(self: *Self, job: Job) Error!void {
            if (!self.initialized) return error.NotInitialized;
            if (job.cmd_stream_addr == 0 or job.cmd_stream_bytes == 0) {
                return error.InvalidStream;
            }
            if ((job.cmd_stream_bytes & 3) != 0) return error.UnalignedStream;
            if (job.region_count > max_regions) return error.TooManyRegions;

            self.bus.write32(off_qconfig, job.qconfig);
            self.bus.write32(off_regioncfg, job.regioncfg);
            self.bus.write32(off_qbase_lo, @truncate(job.cmd_stream_addr));
            self.bus.write32(off_qbase_hi, @truncate(job.cmd_stream_addr >> 32));
            self.bus.write32(off_qsize, job.cmd_stream_bytes);

            var i: usize = 0;
            while (i < job.region_count) : (i += 1) {
                const lo_off = off_basep0_lo + i * basep_stride;
                const addr = job.region_base[i];
                self.bus.write32(lo_off, @truncate(addr));
                self.bus.write32(lo_off + reg_hi_offset, @truncate(addr >> 32));
            }
            self.job_submitted = true;
        }

        /// Kick the submitted job (`NPU_CMD.run | clock_q | power_q`) and poll
        /// `NPU_STATUS` until completion, fault, or timeout.
        pub fn runAndWait(self: *Self, max_polls: u32) Error!Status {
            if (!self.initialized or !self.job_submitted) return error.NotInitialized;
            self.bus.write32(off_cmd, cmd_run_bit | cmd_clock_q_bit | cmd_power_q_bit);

            var polls: u32 = 0;
            while (polls < max_polls) : (polls += 1) {
                const st = Status.decode(self.bus.read32(off_status));
                if (!st.running) {
                    if (st.irq_raised) {
                        self.bus.write32(off_cmd, cmd_clear_irq_bit);
                    }
                    self.job_submitted = false;
                    if (st.faultError()) |err| return err;
                    return st;
                }
            }
            return error.JobTimeout;
        }

        pub fn dispatch(self: *Self, job: Job, max_polls: u32) Error!Status {
            try self.submit(job);
            return try self.runAndWait(max_polls);
        }
    };
}

const mmio = @This();
test "mmio Driver reset, submit, runAndWait programs exact Ethos-U55 registers" {
    var bus = mmio.MockBus{
        .reset_busy_polls = 2,
        .run_busy_polls = 3,
    };
    var drv = mmio.Driver(*mmio.MockBus).init(&bus);

    // Must refuse reads/submits before reset/init.
    try std.testing.expectError(error.NotInitialized, drv.readId());

    try drv.reset(10);
    try std.testing.expectEqual(@as(u32, 1), bus.reset_count);
    try std.testing.expectEqual(@as(u32, 0x1006_0000), try drv.readId());

    var job = mmio.Job{
        .cmd_stream_addr = 0x0000_0001_2200_1000,
        .cmd_stream_bytes = 64,
        .region_count = 3,
        .qconfig = 0x2,
        .regioncfg = 0x0000_0015,
    };
    job.region_base[0] = 0x0000_0002_2201_0000;
    job.region_base[1] = 0x0000_0000_2202_0000;
    job.region_base[2] = 0x0000_0000_2203_0000;

    const status = try drv.dispatch(job, 16);
    try std.testing.expect(!status.running);
    try std.testing.expect(status.cmd_end);
    try std.testing.expect(!status.fault);

    try std.testing.expectEqual(@as(u64, 0x0000_0001_2200_1000), bus.qbase64());
    try std.testing.expectEqual(@as(u32, 64), bus.qsize);
    try std.testing.expectEqual(@as(u32, 64), try drv.readQRead());
    try std.testing.expectEqual(@as(u32, 0x2), bus.qconfig);
    try std.testing.expectEqual(@as(u32, 0x0000_0015), bus.regioncfg);
    try std.testing.expectEqual(@as(u64, 0x0000_0002_2201_0000), bus.basep64(0));
    try std.testing.expectEqual(@as(u64, 0x0000_0000_2202_0000), bus.basep64(1));
    try std.testing.expectEqual(@as(u64, 0x0000_0000_2203_0000), bus.basep64(2));
    try std.testing.expectEqual(@as(u32, 1), bus.run_count);
    try std.testing.expectEqual(@as(u32, 1), bus.irq_clear_count);
}

test "mmio Driver surfaces bus, cmd_parse, wd, ecc faults and timeouts" {
    const cases = [_]struct {
        bits: u32,
        expected: mmio.Error,
    }{
        .{ .bits = mmio.status_bus_error_bit, .expected = error.BusError },
        .{ .bits = mmio.status_cmd_parse_bit, .expected = error.CmdParseError },
        .{ .bits = mmio.status_wd_fault_bit, .expected = error.WeightDecoderFault },
        .{ .bits = mmio.status_ecc_fault_bit, .expected = error.EccFault },
    };

    for (cases) |c| {
        var bus = mmio.MockBus{ .inject_fault_bits = c.bits, .run_busy_polls = 0 };
        var drv = mmio.Driver(*mmio.MockBus).init(&bus);
        try drv.reset(4);
        const job = mmio.Job{
            .cmd_stream_addr = 0x2200_0000,
            .cmd_stream_bytes = 16,
            .region_count = 1,
        };
        try std.testing.expectError(c.expected, drv.dispatch(job, 10));
    }

    // Reset timeout
    var slow_reset = mmio.MockBus{ .reset_busy_polls = 20 };
    var drv_reset = mmio.Driver(*mmio.MockBus).init(&slow_reset);
    try std.testing.expectError(error.ResetTimeout, drv_reset.reset(3));

    // Job timeout
    var slow_job = mmio.MockBus{ .run_busy_polls = 20 };
    var drv_job = mmio.Driver(*mmio.MockBus).init(&slow_job);
    try drv_job.reset(4);
    try std.testing.expectError(
        error.JobTimeout,
        drv_job.dispatch(.{ .cmd_stream_addr = 0x2200_0000, .cmd_stream_bytes = 16, .region_count = 0 }, 3),
    );
}

test "mmio Driver rejects unaligned stream, empty stream, and too many regions" {
    var bus = mmio.MockBus{};
    var drv = mmio.Driver(*mmio.MockBus).init(&bus);
    try drv.reset(4);

    try std.testing.expectError(
        error.InvalidStream,
        drv.submit(.{ .cmd_stream_addr = 0, .cmd_stream_bytes = 16, .region_count = 0 }),
    );
    try std.testing.expectError(
        error.InvalidStream,
        drv.submit(.{ .cmd_stream_addr = 0x2200_0000, .cmd_stream_bytes = 0, .region_count = 0 }),
    );
    try std.testing.expectError(
        error.UnalignedStream,
        drv.submit(.{ .cmd_stream_addr = 0x2200_0000, .cmd_stream_bytes = 10, .region_count = 0 }),
    );
    try std.testing.expectError(
        error.TooManyRegions,
        drv.submit(.{ .cmd_stream_addr = 0x2200_0000, .cmd_stream_bytes = 16, .region_count = 9 }),
    );
}
