//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const n = @import("npu");

const Hw = struct {
    regs: [0x100]u32 = @splat(0),

    pub fn read32(self: *Hw, off: usize) u32 {
        return self.regs[off / 4];
    }
    pub fn write32(self: *Hw, off: usize, val: u32) void {
        self.regs[off / 4] = val;
    }
};

const Ops = struct {
    mstp_err: u16 = 0,
    mstp_id: u16 = 0,
    wfi_count: u32 = 0,

    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        self.mstp_id = id;
        return self.mstp_err;
    }
    pub fn mstpDisable(self: *Ops, id: u16) u16 {
        self.mstp_id = id;
        return self.mstp_err;
    }
    pub fn info(_: *Ops, _: [*:0]const u8) void {}
    pub fn err(_: *Ops, _: [*:0]const u8) void {}
    pub fn errCode(_: *Ops, _: [*:0]const u8, _: u16) void {}
    pub fn wfi(self: *Ops) void {
        self.wfi_count += 1;
    }
};

test "npu init, submit, run, poll, wait, and deinit" {
    var hw = Hw{};
    var ops = Ops{};
    var st = n.State{};

    try std.testing.expectEqual(n.not_initialized, n.run(&hw, &ops, &st));
    try std.testing.expectEqual(n.ok, n.init(&hw, &ops, &st));
    try std.testing.expectEqual(n.mstp_id, ops.mstp_id);

    var stream: [16]u8 align(16) = @splat(0);
    var job = n.NpuJob{
        .cmd_stream = &stream,
        .cmd_stream_bytes = 16,
        .region_count = 2,
        .region_base = .{ 0x2000_1000, 0x2000_2000, 0, 0, 0, 0, 0, 0 },
    };
    try std.testing.expectEqual(n.invalid_state, n.run(&hw, &ops, &st));
    try std.testing.expectEqual(n.ok, n.submit(&hw, &ops, &st, &job));
    try std.testing.expectEqual(@as(u32, 16), hw.read32(n.off_qsize));
    try std.testing.expectEqual(@as(u32, 0x2000_2000), hw.read32(n.off_basep0_lo + n.basep_stride));
    try std.testing.expectEqual(n.ok, n.run(&hw, &ops, &st));
    try std.testing.expectEqual(n.cmd_run_bit, hw.read32(n.off_cmd));

    hw.write32(n.off_status, n.status_cmd_end_bit);
    try std.testing.expectEqual(n.ok, n.wait(&hw, &ops, &st));

    hw.write32(n.off_status, n.status_bus_error_bit);
    var done = false;
    try std.testing.expectEqual(n.hw_error, n.poll(&hw, &ops, &st, &done));
    try std.testing.expectEqual(n.ok, n.deinit(&ops, &st));
}

test "npu irq arm, handler, and waitIrq" {
    var hw = Hw{};
    var ops = Ops{};
    var st = n.State{};
    try std.testing.expectEqual(n.ok, n.init(&hw, &ops, &st));
    var stream: [8]u8 = @splat(0);
    const job = n.NpuJob{ .cmd_stream = &stream, .cmd_stream_bytes = 8, .region_count = 0 };
    try std.testing.expectEqual(n.ok, n.submit(&hw, &ops, &st, &job));
    try std.testing.expectEqual(n.ok, n.irqArm(&ops, &st));
    hw.write32(n.off_status, n.status_cmd_end_bit);
    n.irqHandler(&hw, &ops, &st);
    try std.testing.expectEqual(n.cmd_clear_irq_bit, hw.read32(n.off_cmd));
    try std.testing.expectEqual(n.ok, n.waitIrq(&ops, &st));
}
