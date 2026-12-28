//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Arm Ethos-U55 NPU command/queue driver foundation (RA8P1).
//! Pure: APB MMIO, MSTP, WFI, and logging come through `hw` / `ops`.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const invalid_size: u16 = 0x105;
pub const not_initialized: u16 = 0x10F;
pub const hw_timeout: u16 = 0x203;
pub const hw_error: u16 = 0x204;
pub const null_ptr: u16 = 0x504;

pub const base_addr: usize = 0x4014_0000;
pub const mstp_id: u16 = (0 << 8) | 16;

pub const off_id: usize = 0x0000;
pub const off_status: usize = 0x0004;
pub const off_cmd: usize = 0x0008;
pub const off_reset: usize = 0x000C;
pub const off_qbase_lo: usize = 0x0010;
pub const off_qbase_hi: usize = 0x0014;
pub const off_qread: usize = 0x0018;
pub const off_qsize: usize = 0x0020;
pub const off_prot: usize = 0x0024;
pub const off_config: usize = 0x0028;
pub const off_basep0_lo: usize = 0x0080;

pub const region_count: u8 = 8;
pub const reg_hi_offset: usize = 0x0004;
pub const basep_stride: usize = 0x0008;

pub const reset_poll_iters: u32 = 100_000;
pub const job_poll_iters: u32 = 2_000_000;

pub const cmd_run_bit: u32 = 1 << 0;
pub const cmd_clear_irq_bit: u32 = 1 << 1;

pub const status_state_bit: u32 = 1 << 0;
pub const status_irq_raised_bit: u32 = 1 << 1;
pub const status_bus_error_bit: u32 = 1 << 2;
pub const status_reset_bit: u32 = 1 << 3;
pub const status_cmd_parse_bit: u32 = 1 << 4;
pub const status_cmd_end_bit: u32 = 1 << 5;
pub const status_wd_fault_bit: u32 = 1 << 7;
pub const status_ecc_fault_bit: u32 = 1 << 8;
pub const status_fault_mask: u32 = status_bus_error_bit | status_cmd_parse_bit | status_wd_fault_bit | status_ecc_fault_bit;

pub const IrqState = enum(u8) {
    idle = 0,
    armed = 1,
    done = 2,
    fault = 3,
};

pub const NpuJob = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [region_count]u64 = @splat(0),
};

pub const NpuStatus = extern struct {
    raw: u32 = 0,
    running: bool = false,
    irq_raised: bool = false,
    cmd_end: bool = false,
    fault: bool = false,
};

pub const State = struct {
    initialized: bool = false,
    job_submitted: bool = false,
    irq_state: IrqState = .idle,
};

fn applyReset(hw: anytype) u16 {
    hw.write32(off_reset, 0);
    var i: u32 = 0;
    while (i < reset_poll_iters) : (i += 1) {
        if ((hw.read32(off_status) & status_reset_bit) == 0) return ok;
    }
    return hw_timeout;
}

fn writeRegion(hw: anytype, idx: usize, base: u64) void {
    const lo_off = off_basep0_lo + idx * basep_stride;
    hw.write32(lo_off, @truncate(base));
    hw.write32(lo_off + reg_hi_offset, @truncate(base >> 32));
}

pub fn init(hw: anytype, ops: anytype, st: *State) u16 {
    const mst = ops.mstpEnable(mstp_id);
    if (mst != ok) {
        ops.errCode("npu_init: mstp enable", mst);
        return mst;
    }
    const rst = applyReset(hw);
    if (rst != ok) {
        ops.errCode("npu_init: reset", rst);
        return rst;
    }
    st.initialized = true;
    st.job_submitted = false;
    st.irq_state = .idle;
    ops.info("npu_init");
    return ok;
}

pub fn deinit(ops: anytype, st: *State) u16 {
    if (!st.initialized) {
        ops.err("npu_deinit: not initialized");
        return not_initialized;
    }
    const dis = ops.mstpDisable(mstp_id);
    if (dis != ok) {
        ops.errCode("npu_deinit: mstp disable", dis);
        return dis;
    }
    st.initialized = false;
    st.job_submitted = false;
    st.irq_state = .idle;
    return ok;
}

pub fn reset(hw: anytype, ops: anytype, st: *State) u16 {
    if (!st.initialized) {
        ops.err("npu_reset: not initialized");
        return not_initialized;
    }
    const rst = applyReset(hw);
    if (rst != ok) {
        ops.errCode("npu_reset", rst);
        return rst;
    }
    st.job_submitted = false;
    st.irq_state = .idle;
    return ok;
}

pub fn readReg(hw: anytype, ops: anytype, st: *const State, off: usize, out_opt: ?*u32, msg: [:0]const u8, err_msg: [:0]const u8) u16 {
    const out = out_opt orelse {
        ops.err(msg);
        return null_ptr;
    };
    if (!st.initialized) {
        ops.err(err_msg);
        return not_initialized;
    }
    out.* = hw.read32(off);
    return ok;
}

pub fn submit(hw: anytype, ops: anytype, st: *State, job_opt: ?*const NpuJob) u16 {
    const job = job_opt orelse {
        ops.err("job must not be nullptr");
        return null_ptr;
    };
    const stream = job.cmd_stream orelse {
        ops.err("job->cmd_stream must not be nullptr");
        return null_ptr;
    };
    if (!st.initialized) {
        ops.err("npu_submit: not initialized");
        return not_initialized;
    }
    if (job.cmd_stream_bytes == 0) {
        ops.err("npu_submit: empty command stream");
        return invalid_size;
    }
    if (job.region_count > region_count) {
        ops.err("npu_submit: too many regions");
        return invalid_arg;
    }
    const qbase: u64 = @intFromPtr(stream);
    hw.write32(off_qbase_lo, @truncate(qbase));
    hw.write32(off_qbase_hi, @truncate(qbase >> 32));
    hw.write32(off_qsize, job.cmd_stream_bytes);
    for (0..job.region_count) |r| {
        writeRegion(hw, r, job.region_base[r]);
    }
    st.job_submitted = true;
    return ok;
}

pub fn run(hw: anytype, ops: anytype, st: *const State) u16 {
    if (!st.initialized) {
        ops.err("npu_run: not initialized");
        return not_initialized;
    }
    if (!st.job_submitted) {
        ops.err("npu_run: no job submitted");
        return invalid_state;
    }
    hw.write32(off_cmd, cmd_run_bit);
    return ok;
}

pub fn readStatus(hw: anytype, ops: anytype, st: *const State, out_opt: ?*NpuStatus) u16 {
    const out = out_opt orelse {
        ops.err("out must not be nullptr");
        return null_ptr;
    };
    if (!st.initialized) {
        ops.err("npu_read_status: not initialized");
        return not_initialized;
    }
    const raw = hw.read32(off_status);
    out.* = .{
        .raw = raw,
        .running = (raw & status_state_bit) != 0,
        .irq_raised = (raw & status_irq_raised_bit) != 0,
        .cmd_end = (raw & status_cmd_end_bit) != 0,
        .fault = (raw & status_fault_mask) != 0,
    };
    return ok;
}

pub fn poll(hw: anytype, ops: anytype, st: *const State, out_done_opt: ?*bool) u16 {
    const out_done = out_done_opt orelse {
        ops.err("out_done must not be nullptr");
        return null_ptr;
    };
    if (!st.initialized) {
        ops.err("npu_poll: not initialized");
        return not_initialized;
    }
    const raw = hw.read32(off_status);
    if ((raw & status_fault_mask) != 0) {
        ops.err("npu_poll: fault latched");
        return hw_error;
    }
    out_done.* = (raw & status_cmd_end_bit) != 0;
    return ok;
}

pub fn wait(hw: anytype, ops: anytype, st: *const State) u16 {
    if (!st.initialized) {
        ops.err("npu_wait: not initialized");
        return not_initialized;
    }
    var i: u32 = 0;
    while (i < job_poll_iters) : (i += 1) {
        var done = false;
        const err = poll(hw, ops, st, &done);
        if (err != ok) {
            ops.errCode("npu_wait: poll", err);
            return err;
        }
        if (done) return ok;
    }
    return hw_timeout;
}

pub fn clearIrq(hw: anytype, ops: anytype, st: *const State) u16 {
    if (!st.initialized) {
        ops.err("npu_clear_irq: not initialized");
        return not_initialized;
    }
    hw.write32(off_cmd, cmd_clear_irq_bit);
    return ok;
}

pub fn irqArm(ops: anytype, st: *State) u16 {
    if (!st.initialized) {
        ops.err("npu_irq_arm: not initialized");
        return not_initialized;
    }
    if (!st.job_submitted) {
        ops.err("npu_irq_arm: no job submitted");
        return invalid_state;
    }
    @atomicStore(IrqState, &st.irq_state, .armed, .release);
    return ok;
}

pub fn irqHandler(hw: anytype, ops: anytype, st: *State) void {
    var status = NpuStatus{};
    if (readStatus(hw, ops, st, &status) == ok) {
        if (status.fault) {
            @atomicStore(IrqState, &st.irq_state, .fault, .release);
        } else if (status.cmd_end) {
            @atomicStore(IrqState, &st.irq_state, .done, .release);
        }
    }
    _ = clearIrq(hw, ops, st);
}

pub fn waitIrq(ops: anytype, st: *const State) u16 {
    if (!st.initialized) {
        ops.err("npu_wait_irq: not initialized");
        return not_initialized;
    }
    if (@atomicLoad(IrqState, &st.irq_state, .acquire) == .idle) {
        ops.err("npu_wait_irq: not armed");
        return invalid_state;
    }
    const builtin = @import("builtin");
    const on_arm = comptime (builtin.os.tag == .freestanding and builtin.cpu.arch.isArm());
    var i: u32 = 0;
    while (i < job_poll_iters) : (i += 1) {
        const saved: u32 = if (on_arm) blk: {
            const p = asm volatile ("mrs %[r], primask"
                : [r] "=r" (-> u32),
            );
            asm volatile ("cpsid i" ::: .{ .memory = true });
            break :blk p;
        } else 0;
        const cur = @atomicLoad(IrqState, &st.irq_state, .acquire);
        if (cur == .done) {
            if (on_arm) asm volatile ("msr primask, %[s]"
                :
                : [s] "r" (saved),
                : .{ .memory = true });
            return ok;
        }
        if (cur == .fault) {
            if (on_arm) asm volatile ("msr primask, %[s]"
                :
                : [s] "r" (saved),
                : .{ .memory = true });
            ops.err("npu_wait_irq: fault latched");
            return hw_error;
        }
        if (on_arm) asm volatile ("dsb sy" ::: .{ .memory = true });
        ops.wfi();
        if (on_arm) asm volatile ("msr primask, %[s]"
            :
            : [s] "r" (saved),
            : .{ .memory = true });
    }
    return hw_timeout;
}

const std = @import("std");
const n = @This();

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
    pub const info = mmio_bus.NoopOps.info;
    pub const err = mmio_bus.NoopOps.err;
    pub fn errCode(_: *Ops, _: [:0]const u8, _: u16) void {}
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
