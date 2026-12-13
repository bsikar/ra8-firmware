//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ethos-U55 APB MMIO register dispatch, polling, IRQ clear, and fault tests.

const std = @import("std");
const npu = @import("ra8_zig_npu");

const mmio = npu.mmio;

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
