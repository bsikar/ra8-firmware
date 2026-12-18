// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_npu.c`.

const std = @import("std");
const c = @import("special_host_test_compat");

const k_t_id_unset: u32 = 0xFFFFFFFF;
const k_test_npu_cmd_bytes: u32 = 256;
const k_test_npu_arena_bytes: u32 = 64;
const k_test_npu_region_count: u8 = 3;
const k_test_npu_too_many_regions: u8 = 9;
const k_test_npu_addr_hi_shift: u6 = 32;
const k_test_npu_cfg_u55_256: u32 = 0x00003008;
const k_test_npu_prot_sample: u32 = 0x00000002;
const k_test_npu_qread_sample: u32 = 0x00000128;
const k_test_npu_addr_lo_mask: u64 = (@as(u64, 1) << k_test_npu_addr_hi_shift) - 1;

const k_test_exec_bytes: u32 = 64;
const k_test_exec_addk: u32 = 0x11;
const k_test_exec_seed_mul: u32 = 7;
const k_test_exec_seed_add: u32 = 3;
const k_test_exec_byte_mask: u32 = 0xFF;

var s_cmd_stream: [k_test_npu_cmd_bytes]u8 = @splat(0);
var s_weights: [k_test_npu_arena_bytes]u8 = @splat(0);
var s_scratch: [k_test_npu_arena_bytes]u8 = @splat(0);
var s_io_arena: [k_test_npu_arena_bytes]u8 = @splat(0);

var s_exec_cmd: [c.k_ra8_npu_fake_word_num]u32 = @splat(0);
var s_exec_weights: [k_test_exec_bytes]u8 = @splat(0);
var s_exec_input: [k_test_exec_bytes]u8 = @splat(0);
var s_exec_output: [k_test_exec_bytes]u8 = @splat(0);

const NpuExecCmd = struct {
    op: u32 = 0,
    src: u32 = 0,
    dst: u32 = 0,
    count: u32 = 0,
    konst: u32 = 0,
};

fn npuFillJob(job: *c.ra8_npu_job_t) void {
    job.* = std.mem.zeroes(c.ra8_npu_job_t);
    job.cmd_stream = &s_cmd_stream;
    job.cmd_stream_bytes = k_test_npu_cmd_bytes;
    job.region_count = k_test_npu_region_count;
    job.region_base[c.k_ra8_npu_region_0] = @intFromPtr(&s_weights);
    job.region_base[c.k_ra8_npu_region_1] = @intFromPtr(&s_scratch);
    job.region_base[c.k_ra8_npu_region_2] = @intFromPtr(&s_io_arena);
}

fn npuPrep() !void {
    _ = c.ra8_npu_deinit();
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_init());
}

fn npuAssertRegion(idx: c.ra8_npu_region_idx_t, base: u64) !void {
    const lo_off: u32 = @as(u32, c.k_ra8_npu_off_basep0_lo) +
        (@as(u32, @intCast(idx)) * @as(u32, c.k_ra8_npu_basep_stride_bytes));
    const hi_off: u32 = lo_off + @as(u32, c.k_ra8_npu_reg_hi_offset);
    try std.testing.expectEqual(@as(u32, @truncate(base & k_test_npu_addr_lo_mask)), c.ra8_npu_reg(lo_off).*);
    try std.testing.expectEqual(@as(u32, @truncate(base >> k_test_npu_addr_hi_shift)), c.ra8_npu_reg(hi_off).*);
}

fn npuExecRegion(idx: u32) [*]u8 {
    const lo_off: u32 = @as(u32, c.k_ra8_npu_off_basep0_lo) +
        (idx * @as(u32, c.k_ra8_npu_basep_stride_bytes));
    const hi_off: u32 = lo_off + @as(u32, c.k_ra8_npu_reg_hi_offset);
    const base: u64 = @as(u64, c.ra8_npu_reg(lo_off).*) |
        (@as(u64, c.ra8_npu_reg(hi_off).*) << k_test_npu_addr_hi_shift);
    return @ptrFromInt(@as(usize, @intCast(base)));
}

fn npuExecDecode(out: *NpuExecCmd) bool {
    const qbase: u64 = @as(u64, c.ra8_npu_reg(c.k_ra8_npu_off_qbase_lo).*) |
        (@as(u64, c.ra8_npu_reg(c.k_ra8_npu_off_qbase_hi).*) << k_test_npu_addr_hi_shift);
    const qsize: u32 = c.ra8_npu_reg(c.k_ra8_npu_off_qsize).*;
    if (qsize < @as(u32, c.k_ra8_npu_fake_header_bytes)) {
        return false;
    }
    const w: [*]const u32 = @ptrFromInt(@as(usize, @intCast(qbase)));
    if ((w[c.k_ra8_npu_fake_word_op] & @as(u32, c.k_ra8_npu_fake_magic_mask)) !=
        @as(u32, c.k_ra8_npu_fake_magic))
    {
        return false;
    }
    out.op = w[c.k_ra8_npu_fake_word_op] & @as(u32, c.k_ra8_npu_fake_op_mask);
    out.src = w[c.k_ra8_npu_fake_word_src];
    out.dst = w[c.k_ra8_npu_fake_word_dst];
    out.count = w[c.k_ra8_npu_fake_word_count];
    out.konst = w[c.k_ra8_npu_fake_word_const];
    if (out.src >= @as(u32, c.k_ra8_npu_region_count)) return false;
    if (out.dst >= @as(u32, c.k_ra8_npu_region_count)) return false;
    if (out.count == 0) return false;
    if (out.count > @as(u32, c.k_ra8_npu_fake_max_bytes)) return false;
    return true;
}

fn npuExecMock() void {
    var cmd: NpuExecCmd = .{};
    if (!npuExecDecode(&cmd)) {
        c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_cmd_parse_bit;
        return;
    }
    const s = npuExecRegion(cmd.src);
    const d = npuExecRegion(cmd.dst);
    for (0..cmd.count) |i| {
        d[i] = if (cmd.op == @as(u32, c.k_ra8_npu_fake_op_addk))
            @truncate((@as(u32, s[i]) + cmd.konst) & k_test_exec_byte_mask)
        else
            s[i];
    }
    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = (@as(u32, 1) << c.k_ra8_npu_status_cmd_end_bit) |
        (@as(u32, 1) << c.k_ra8_npu_status_irq_raised_bit);
}

fn npuExecBuildStream() void {
    s_exec_cmd[c.k_ra8_npu_fake_word_op] = @as(u32, c.k_ra8_npu_fake_magic) |
        @as(u32, c.k_ra8_npu_fake_op_addk);
    s_exec_cmd[c.k_ra8_npu_fake_word_src] = @as(u32, c.k_ra8_npu_region_1);
    s_exec_cmd[c.k_ra8_npu_fake_word_dst] = @as(u32, c.k_ra8_npu_region_2);
    s_exec_cmd[c.k_ra8_npu_fake_word_count] = k_test_exec_bytes;
    s_exec_cmd[c.k_ra8_npu_fake_word_const] = k_test_exec_addk;
}

fn npuExecSeed() void {
    for (0..k_test_exec_bytes) |i| {
        const iu: u32 = @intCast(i);
        s_exec_input[i] = @truncate(((iu * k_test_exec_seed_mul) + k_test_exec_seed_add) & k_test_exec_byte_mask);
        s_exec_output[i] = 0;
    }
}

fn npuExecFillJob(job: *c.ra8_npu_job_t) void {
    job.* = std.mem.zeroes(c.ra8_npu_job_t);
    job.cmd_stream = &s_exec_cmd;
    job.cmd_stream_bytes = @sizeOf(@TypeOf(s_exec_cmd));
    job.region_count = k_test_npu_region_count;
    job.region_base[c.k_ra8_npu_region_0] = @intFromPtr(&s_exec_weights);
    job.region_base[c.k_ra8_npu_region_1] = @intFromPtr(&s_exec_input);
    job.region_base[c.k_ra8_npu_region_2] = @intFromPtr(&s_exec_output);
}

test "npu rejects ops before init" {
    c.ra8_fake_mmap_reset();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    var id: u32 = 0;
    var done = false;

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_run());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_read_id(&id));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_read_config(&id));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_read_prot(&id));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_read_qread(&id));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_poll(&done));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_irq_arm());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_wait_irq());
}

test "npu init ungates + id/config/prot/qread readable" {
    try npuPrep();

    var id: u32 = k_t_id_unset;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_read_id(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_read_config(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_read_prot(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_read_qread(null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_read_id(&id));
    try std.testing.expectEqual(@as(u32, 0), id);

    var cfg: u32 = k_t_id_unset;
    var prot: u32 = k_t_id_unset;
    var qread: u32 = k_t_id_unset;
    c.ra8_npu_reg(c.k_ra8_npu_off_config).* = k_test_npu_cfg_u55_256;
    c.ra8_npu_reg(c.k_ra8_npu_off_prot).* = k_test_npu_prot_sample;
    c.ra8_npu_reg(c.k_ra8_npu_off_qread).* = k_test_npu_qread_sample;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_read_config(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_read_prot(&prot));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_read_qread(&qread));
    try std.testing.expectEqual(k_test_npu_cfg_u55_256, cfg);
    try std.testing.expectEqual(k_test_npu_prot_sample, prot);
    try std.testing.expectEqual(k_test_npu_qread_sample, qread);
}

test "npu init/deinit propagate MSTP read-back timeout" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_deinit());
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRA));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_npu_init());
    var id: u32 = k_t_id_unset;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_read_id(&id));

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRA));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_npu_deinit());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_read_id(&id));

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_deinit());
}

test "npu submit programs queue + regions" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));

    const cs: u64 = @intFromPtr(&s_cmd_stream);
    try std.testing.expectEqual(@as(u32, @truncate(cs & k_test_npu_addr_lo_mask)), c.ra8_npu_reg(c.k_ra8_npu_off_qbase_lo).*);
    try std.testing.expectEqual(@as(u32, @truncate(cs >> k_test_npu_addr_hi_shift)), c.ra8_npu_reg(c.k_ra8_npu_off_qbase_hi).*);
    try std.testing.expectEqual(k_test_npu_cmd_bytes, c.ra8_npu_reg(c.k_ra8_npu_off_qsize).*);

    try npuAssertRegion(c.k_ra8_npu_region_0, @intFromPtr(&s_weights));
    try npuAssertRegion(c.k_ra8_npu_region_1, @intFromPtr(&s_scratch));
    try npuAssertRegion(c.k_ra8_npu_region_2, @intFromPtr(&s_io_arena));
}

test "npu submit rejects bad args" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_submit(null));

    var no_stream = job;
    no_stream.cmd_stream = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_submit(&no_stream));

    var empty = job;
    empty.cmd_stream_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_npu_submit(&empty));

    var too_many = job;
    too_many.region_count = k_test_npu_too_many_regions;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_submit(&too_many));
}

test "npu run needs submit then kicks" {
    try npuPrep();

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_npu_run());

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    try std.testing.expectEqual(@as(u32, 1) << c.k_ra8_npu_cmd_run_bit, c.ra8_npu_reg(c.k_ra8_npu_off_cmd).*);
}

test "npu poll + status decode" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    var done = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_poll(&done));
    try std.testing.expect(!done);

    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_cmd_end_bit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_poll(&done));
    try std.testing.expect(done);

    var st: c.ra8_npu_status_t = std.mem.zeroes(c.ra8_npu_status_t);
    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = (@as(u32, 1) << c.k_ra8_npu_status_state_bit) |
        (@as(u32, 1) << c.k_ra8_npu_status_cmd_end_bit);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_read_status(&st));
    try std.testing.expect(st.running);
    try std.testing.expect(st.cmd_end);
    try std.testing.expect(!st.fault);

    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_bus_error_bit;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_npu_poll(&done));
}

test "npu wait paths + clear irq" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_cmd_end_bit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_wait());

    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_ecc_fault_bit;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_npu_wait());

    c.ra8_npu_reg(c.k_ra8_npu_off_cmd).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_clear_irq());
    try std.testing.expectEqual(@as(u32, 1) << c.k_ra8_npu_cmd_clear_irq_bit, c.ra8_npu_reg(c.k_ra8_npu_off_cmd).*);
}

test "npu wait times out" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_npu_wait());
}

test "npu reset + deinit" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_reset());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_npu_run());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_deinit());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_npu_reset());
}

test "npu reset propagates a stuck STATUS.reset timeout" {
    try npuPrep();
    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_reset_bit;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_npu_reset());
}

test "npu irq arm/wait gating" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_npu_irq_arm());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_npu_wait_irq());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_irq_arm());
}

test "npu irq-driven completion" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_irq_arm());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = 0;
    c.ra8_npu_irq_handler(null);
    try std.testing.expectEqual(@as(u32, 1) << c.k_ra8_npu_cmd_clear_irq_bit, c.ra8_npu_reg(c.k_ra8_npu_off_cmd).*);

    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_cmd_end_bit;
    c.ra8_npu_irq_handler(null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_wait_irq());
}

test "npu irq fault + timeout paths" {
    try npuPrep();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_irq_arm());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_bus_error_bit;
    c.ra8_npu_irq_handler(null);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_npu_wait_irq());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_irq_arm());
    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_npu_wait_irq());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_deinit());
    c.ra8_npu_irq_handler(null);
}

test "npu exec add-const job end-to-end" {
    try npuPrep();
    npuExecBuildStream();
    npuExecSeed();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuExecFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    npuExecMock();

    var done = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_poll(&done));
    try std.testing.expect(done);

    var st: c.ra8_npu_status_t = std.mem.zeroes(c.ra8_npu_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_read_status(&st));
    try std.testing.expect(st.cmd_end);
    try std.testing.expect(!st.fault);

    for (0..k_test_exec_bytes) |i| {
        const expected: u8 = @truncate((@as(u32, s_exec_input[i]) + k_test_exec_addk) & k_test_exec_byte_mask);
        try std.testing.expectEqual(expected, s_exec_output[i]);
    }
}

test "npu exec rejects non-fake stream" {
    try npuPrep();

    for (0..c.k_ra8_npu_fake_word_num) |i| {
        s_exec_cmd[i] = 0;
    }
    npuExecSeed();

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    npuExecFillJob(&job);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());

    npuExecMock();

    var done = true;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_npu_poll(&done));

    for (0..k_test_exec_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), s_exec_output[i]);
    }
}
