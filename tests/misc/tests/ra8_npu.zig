// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_npu`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const npu = @import("npu_test_helpers.zig");

const t_id_unset: u32 = 0xFFFFFFFF;
const test_npu_cmd_bytes: u32 = 256;
const test_npu_arena_bytes: u32 = 64;
const test_npu_region_count: u8 = 3;
const test_npu_too_many_regions: u8 = 9;
const test_npu_addr_hi_shift: u6 = 32;
const test_npu_cfg_u55_256: u32 = 0x00003008;
const test_npu_prot_sample: u32 = 0x00000002;
const test_npu_qread_sample: u32 = 0x00000128;
const test_npu_addr_lo_mask: u64 = (@as(u64, 1) << test_npu_addr_hi_shift) - 1;

const test_exec_bytes: u32 = 64;
const test_exec_addk: u32 = 0x11;
const test_exec_seed_mul: u32 = 7;
const test_exec_seed_add: u32 = 3;
const test_exec_byte_mask: u32 = 0xFF;

var state_cmd_stream: [test_npu_cmd_bytes]u8 = @splat(0);
var weights: [test_npu_arena_bytes]u8 = @splat(0);
var scratch: [test_npu_arena_bytes]u8 = @splat(0);
var io_arena: [test_npu_arena_bytes]u8 = @splat(0);

var exec_cmd: [npu.ra8_npu_fake_word_num]u32 = @splat(0);
var exec_weights: [test_exec_bytes]u8 = @splat(0);
var exec_input: [test_exec_bytes]u8 = @splat(0);
var exec_output: [test_exec_bytes]u8 = @splat(0);

const NpuExecCmd = struct {
    op: u32 = 0,
    src: u32 = 0,
    dst: u32 = 0,
    count: u32 = 0,
    konst: u32 = 0,
};

fn npuFillJob(job: *npu.Ra8NpuJob) void {
    job.* = .{};
    job.cmd_stream = &state_cmd_stream;
    job.cmd_stream_bytes = test_npu_cmd_bytes;
    job.region_count = test_npu_region_count;
    job.region_base[npu.ra8_npu_region_0] = @intFromPtr(&weights);
    job.region_base[npu.ra8_npu_region_1] = @intFromPtr(&scratch);
    job.region_base[npu.ra8_npu_region_2] = @intFromPtr(&io_arena);
}

fn npuPrep() !void {
    _ = hal.abi.ra8_npu_deinit();
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_init());
}

fn npuAssertRegion(idx: npu.Ra8NpuRegionIdx, base: u64) !void {
    const lo_off: u32 = @as(u32, npu.ra8_npu_off_basep0_lo) +
        (@as(u32, @intCast(idx)) * @as(u32, npu.ra8_npu_basep_stride_bytes));
    const hi_off: u32 = lo_off + @as(u32, npu.ra8_npu_reg_hi_offset);
    try std.testing.expectEqual(@as(u32, @truncate(base & test_npu_addr_lo_mask)), npu.ra8_npu_reg(lo_off).*);
    try std.testing.expectEqual(@as(u32, @truncate(base >> test_npu_addr_hi_shift)), npu.ra8_npu_reg(hi_off).*);
}

fn npuExecRegion(idx: u32) [*]u8 {
    const lo_off: u32 = @as(u32, npu.ra8_npu_off_basep0_lo) +
        (idx * @as(u32, npu.ra8_npu_basep_stride_bytes));
    const hi_off: u32 = lo_off + @as(u32, npu.ra8_npu_reg_hi_offset);
    const base: u64 = @as(u64, npu.ra8_npu_reg(lo_off).*) |
        (@as(u64, npu.ra8_npu_reg(hi_off).*) << test_npu_addr_hi_shift);
    return @ptrFromInt(@as(usize, @intCast(base)));
}

fn npuExecDecode(out: *NpuExecCmd) bool {
    const qbase: u64 = @as(u64, npu.ra8_npu_reg(npu.ra8_npu_off_qbase_lo).*) |
        (@as(u64, npu.ra8_npu_reg(npu.ra8_npu_off_qbase_hi).*) << test_npu_addr_hi_shift);
    const qsize: u32 = npu.ra8_npu_reg(npu.ra8_npu_off_qsize).*;
    if (qsize < @as(u32, npu.ra8_npu_fake_header_bytes)) {
        return false;
    }
    const w: [*]const u32 = @ptrFromInt(@as(usize, @intCast(qbase)));
    if ((w[npu.ra8_npu_fake_word_op] & @as(u32, npu.ra8_npu_fake_magic_mask)) !=
        @as(u32, npu.ra8_npu_fake_magic))
    {
        return false;
    }
    out.op = w[npu.ra8_npu_fake_word_op] & @as(u32, npu.ra8_npu_fake_op_mask);
    out.src = w[npu.ra8_npu_fake_word_src];
    out.dst = w[npu.ra8_npu_fake_word_dst];
    out.count = w[npu.ra8_npu_fake_word_count];
    out.konst = w[npu.ra8_npu_fake_word_const];
    if (out.src >= @as(u32, npu.ra8_npu_region_count)) return false;
    if (out.dst >= @as(u32, npu.ra8_npu_region_count)) return false;
    if (out.count == 0) return false;
    if (out.count > @as(u32, npu.ra8_npu_fake_max_bytes)) return false;
    return true;
}

fn npuExecMock() void {
    var cmd: NpuExecCmd = .{};
    if (!npuExecDecode(&cmd)) {
        npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_cmd_parse_bit;
        return;
    }
    const s = npuExecRegion(cmd.src);
    const d = npuExecRegion(cmd.dst);
    for (0..cmd.count) |i| {
        d[i] = if (cmd.op == @as(u32, npu.ra8_npu_fake_op_addk))
            @truncate((@as(u32, s[i]) + cmd.konst) & test_exec_byte_mask)
        else
            s[i];
    }
    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = (@as(u32, 1) << npu.ra8_npu_status_cmd_end_bit) |
        (@as(u32, 1) << npu.ra8_npu_status_irq_raised_bit);
}

fn npuExecBuildStream() void {
    exec_cmd[npu.ra8_npu_fake_word_op] = @as(u32, npu.ra8_npu_fake_magic) |
        @as(u32, npu.ra8_npu_fake_op_addk);
    exec_cmd[npu.ra8_npu_fake_word_src] = @as(u32, npu.ra8_npu_region_1);
    exec_cmd[npu.ra8_npu_fake_word_dst] = @as(u32, npu.ra8_npu_region_2);
    exec_cmd[npu.ra8_npu_fake_word_count] = test_exec_bytes;
    exec_cmd[npu.ra8_npu_fake_word_const] = test_exec_addk;
}

fn npuExecSeed() void {
    for (0..test_exec_bytes) |i| {
        const iu: u32 = @intCast(i);
        exec_input[i] = @truncate(((iu * test_exec_seed_mul) + test_exec_seed_add) & test_exec_byte_mask);
        exec_output[i] = 0;
    }
}

fn npuExecFillJob(job: *npu.Ra8NpuJob) void {
    job.* = .{};
    job.cmd_stream = &exec_cmd;
    job.cmd_stream_bytes = @sizeOf(@TypeOf(exec_cmd));
    job.region_count = test_npu_region_count;
    job.region_base[npu.ra8_npu_region_0] = @intFromPtr(&exec_weights);
    job.region_base[npu.ra8_npu_region_1] = @intFromPtr(&exec_input);
    job.region_base[npu.ra8_npu_region_2] = @intFromPtr(&exec_output);
}

test "npu rejects ops before init" {
    mocks.ra8_fake_mmap_reset();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    var id: u32 = 0;
    var done = false;

    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_run());
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_read_id(&id));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_read_config(&id));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_read_prot(&id));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_read_qread(&id));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_poll(&done));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_irq_arm());
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_wait_irq());
}

test "npu init ungates + id/config/prot/qread readable" {
    try npuPrep();

    var id: u32 = t_id_unset;
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_read_id(null));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_read_config(null));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_read_prot(null));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_read_qread(null));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_read_id(&id));
    try std.testing.expectEqual(@as(u32, 0), id);

    var cfg: u32 = t_id_unset;
    var prot: u32 = t_id_unset;
    var qread: u32 = t_id_unset;
    npu.ra8_npu_reg(npu.ra8_npu_off_config).* = test_npu_cfg_u55_256;
    npu.ra8_npu_reg(npu.ra8_npu_off_prot).* = test_npu_prot_sample;
    npu.ra8_npu_reg(npu.ra8_npu_off_qread).* = test_npu_qread_sample;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_read_config(&cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_read_prot(&prot));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_read_qread(&qread));
    try std.testing.expectEqual(test_npu_cfg_u55_256, cfg);
    try std.testing.expectEqual(test_npu_prot_sample, prot);
    try std.testing.expectEqual(test_npu_qread_sample, qread);
}

test "npu init/deinit propagate MSTP read-back timeout" {
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_deinit());
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());

    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(&npu.ra8_mstp().*.MSTPCRA));
    try std.testing.expectEqual(err.hw_timeout, hal.abi.ra8_npu_init());
    var id: u32 = t_id_unset;
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_read_id(&id));

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_init());
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(&npu.ra8_mstp().*.MSTPCRA));
    try std.testing.expectEqual(err.hw_timeout, hal.abi.ra8_npu_deinit());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_read_id(&id));

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_deinit());
}

test "npu submit programs queue + regions" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));

    const cs: u64 = @intFromPtr(&state_cmd_stream);
    try std.testing.expectEqual(@as(u32, @truncate(cs & test_npu_addr_lo_mask)), npu.ra8_npu_reg(npu.ra8_npu_off_qbase_lo).*);
    try std.testing.expectEqual(@as(u32, @truncate(cs >> test_npu_addr_hi_shift)), npu.ra8_npu_reg(npu.ra8_npu_off_qbase_hi).*);
    try std.testing.expectEqual(test_npu_cmd_bytes, npu.ra8_npu_reg(npu.ra8_npu_off_qsize).*);

    try npuAssertRegion(npu.ra8_npu_region_0, @intFromPtr(&weights));
    try npuAssertRegion(npu.ra8_npu_region_1, @intFromPtr(&scratch));
    try npuAssertRegion(npu.ra8_npu_region_2, @intFromPtr(&io_arena));
}

test "npu submit rejects bad args" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_submit(null));

    var no_stream = job;
    no_stream.cmd_stream = null;
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_submit(&no_stream));

    var empty = job;
    empty.cmd_stream_bytes = 0;
    try std.testing.expectEqual(err.invalid_size, hal.abi.ra8_npu_submit(&empty));

    var too_many = job;
    too_many.region_count = test_npu_too_many_regions;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_submit(&too_many));
}

test "npu run needs submit then kicks" {
    try npuPrep();

    try std.testing.expectEqual(err.invalid_state, hal.abi.ra8_npu_run());

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    try std.testing.expectEqual(@as(u32, 1) << npu.ra8_npu_cmd_run_bit, npu.ra8_npu_reg(npu.ra8_npu_off_cmd).*);
}

test "npu poll + status decode" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    var done = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_poll(&done));
    try std.testing.expect(!done);

    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_cmd_end_bit;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_poll(&done));
    try std.testing.expect(done);

    var st: npu.Ra8NpuStatus = .{};
    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = (@as(u32, 1) << npu.ra8_npu_status_state_bit) |
        (@as(u32, 1) << npu.ra8_npu_status_cmd_end_bit);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_read_status(&st));
    try std.testing.expect(st.running);
    try std.testing.expect(st.cmd_end);
    try std.testing.expect(!st.fault);

    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_bus_error_bit;
    try std.testing.expectEqual(err.hw_error, hal.abi.ra8_npu_poll(&done));
}

test "npu wait paths + clear irq" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_cmd_end_bit;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_wait());

    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_ecc_fault_bit;
    try std.testing.expectEqual(err.hw_error, hal.abi.ra8_npu_wait());

    npu.ra8_npu_reg(npu.ra8_npu_off_cmd).* = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_clear_irq());
    try std.testing.expectEqual(@as(u32, 1) << npu.ra8_npu_cmd_clear_irq_bit, npu.ra8_npu_reg(npu.ra8_npu_off_cmd).*);
}

test "npu wait times out" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    try std.testing.expectEqual(err.hw_timeout, hal.abi.ra8_npu_wait());
}

test "npu reset + deinit" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_reset());
    try std.testing.expectEqual(err.invalid_state, hal.abi.ra8_npu_run());

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_deinit());
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_npu_reset());
}

test "npu reset propagates a stuck STATUS.reset timeout" {
    try npuPrep();
    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_reset_bit;
    try std.testing.expectEqual(err.hw_timeout, hal.abi.ra8_npu_reset());
}

test "npu irq arm/wait gating" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);

    try std.testing.expectEqual(err.invalid_state, hal.abi.ra8_npu_irq_arm());
    try std.testing.expectEqual(err.invalid_state, hal.abi.ra8_npu_wait_irq());

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_irq_arm());
}

test "npu irq-driven completion" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_irq_arm());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = 0;
    hal.abi.ra8_npu_irq_handler(null);
    try std.testing.expectEqual(@as(u32, 1) << npu.ra8_npu_cmd_clear_irq_bit, npu.ra8_npu_reg(npu.ra8_npu_off_cmd).*);

    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_cmd_end_bit;
    hal.abi.ra8_npu_irq_handler(null);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_wait_irq());
}

test "npu irq fault + timeout paths" {
    try npuPrep();

    var job: npu.Ra8NpuJob = .{};
    npuFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_irq_arm());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_bus_error_bit;
    hal.abi.ra8_npu_irq_handler(null);
    try std.testing.expectEqual(err.hw_error, hal.abi.ra8_npu_wait_irq());

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_irq_arm());
    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = 0;
    try std.testing.expectEqual(err.hw_timeout, hal.abi.ra8_npu_wait_irq());

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_deinit());
    hal.abi.ra8_npu_irq_handler(null);
}

test "npu exec add-const job end-to-end" {
    try npuPrep();
    npuExecBuildStream();
    npuExecSeed();

    var job: npu.Ra8NpuJob = .{};
    npuExecFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    npuExecMock();

    var done = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_poll(&done));
    try std.testing.expect(done);

    var st: npu.Ra8NpuStatus = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_read_status(&st));
    try std.testing.expect(st.cmd_end);
    try std.testing.expect(!st.fault);

    for (0..test_exec_bytes) |i| {
        const expected: u8 = @truncate((@as(u32, exec_input[i]) + test_exec_addk) & test_exec_byte_mask);
        try std.testing.expectEqual(expected, exec_output[i]);
    }
}

test "npu exec rejects non-fake stream" {
    try npuPrep();

    for (0..npu.ra8_npu_fake_word_num) |i| {
        exec_cmd[i] = 0;
    }
    npuExecSeed();

    var job: npu.Ra8NpuJob = .{};
    npuExecFillJob(&job);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());

    npuExecMock();

    var done = true;
    try std.testing.expectEqual(err.hw_error, hal.abi.ra8_npu_poll(&done));

    for (0..test_exec_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), exec_output[i]);
    }
}
