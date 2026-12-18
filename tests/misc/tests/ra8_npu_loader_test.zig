// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_npu_loader.c`.

const std = @import("std");
const c = @import("special_host_test_compat");

const k_t_bad_magic: u32 = 0xDEADBEEF;
const k_t_bad_version: u32 = 99;
const k_t_bad_region_count: u32 = 9;
const k_t_size_overshoot: u32 = 1000;
const k_t_arena_too_small: u32 = 50;

const k_lt_arena_bytes: u32 = 256;
const k_lt_scratch_bytes: u32 = 512;
const k_lt_addr_hi_shift: u6 = 32;
const k_lt_addk: u32 = 17;
const k_lt_out_bytes: u32 = 64;
const k_lt_byte_mask: u32 = 0xFF;
const k_lt_word_bytes: u32 = 4;
const k_lt_pad_size: u32 = 50;
const k_lt_pad_expect: u32 = 114;
const k_lt_huge_size: u32 = 0xFFFFFFF0;
const k_lt_alias_bytes: u32 = 32;

var s_arena: [k_lt_arena_bytes]u8 = @splat(0);
var s_scratch: [k_lt_scratch_bytes]u8 = @splat(0);
var s_xip_flash: [4096]u8 = @splat(0);
var s_shared_arena: [512]u8 align(16) = @splat(0);

const LtRegion = struct {
    role: u32 = 0,
    baked: bool = false,
    size: u32 = 0,
    alias: bool = false,
    target: u32 = 0,
};

fn ltPrep() !void {
    _ = c.ra8_npu_deinit();
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_init());
}

fn ltArena(bytes: u32) c.ra8_npu_arena_t {
    return .{ .base = &s_arena, .bytes = bytes };
}

fn ltPutWord(buf: [*]u8, off: u32, val: u32) void {
    for (0..k_lt_word_bytes) |i| {
        const shift: u5 = @intCast(i * 8);
        buf[off + i] = @truncate((val >> shift) & k_lt_byte_mask);
    }
}

fn ltFnv(buf: [*]const u8, start: u32, end: u32) u32 {
    var digest: u32 = @as(u32, c.k_ra8_npu_blob_fnv_offset);
    var i: u32 = start;
    while (i < end) : (i += 1) {
        digest = (digest ^ @as(u32, buf[i])) *% @as(u32, c.k_ra8_npu_blob_fnv_prime);
    }
    return digest;
}

fn ltBuild(buf: [*]u8, regs: []const LtRegion) u32 {
    const hdr: u32 = @as(u32, c.k_ra8_npu_blob_header_bytes);
    const rdb: u32 = @as(u32, c.k_ra8_npu_blob_region_desc_bytes);
    const cmd_n: u32 = @as(u32, c.k_ra8_npu_fake_word_num);
    const cmd_b: u32 = cmd_n * k_lt_word_bytes;
    const nreg: u32 = @intCast(regs.len);
    const coff: u32 = hdr + (nreg * rdb);
    var cursor: u32 = coff + cmd_b;

    ltPutWord(
        buf,
        coff + (@as(u32, c.k_ra8_npu_fake_word_op) * k_lt_word_bytes),
        @as(u32, c.k_ra8_npu_fake_magic) | @as(u32, c.k_ra8_npu_fake_op_addk),
    );
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_src) * k_lt_word_bytes), 0);
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_dst) * k_lt_word_bytes), 0);
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_count) * k_lt_word_bytes), 1);
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_const) * k_lt_word_bytes), 0);

    for (regs, 0..) |reg, r_idx| {
        const r: u32 = @intCast(r_idx);
        const desc: u32 = hdr + (r * rdb);
        var flags: u32 = if (reg.baked) @as(u32, c.k_ra8_npu_blob_rflag_baked) else 0;
        var doff: u32 = if (reg.baked) cursor else 0;
        if (reg.alias) {
            flags |= @as(u32, c.k_ra8_npu_blob_rflag_alias);
            doff = reg.target;
        }
        ltPutWord(buf, desc + (@as(u32, c.k_ra8_npu_blob_rdesc_role) * k_lt_word_bytes), reg.role);
        ltPutWord(buf, desc + (@as(u32, c.k_ra8_npu_blob_rdesc_flags) * k_lt_word_bytes), flags);
        ltPutWord(buf, desc + (@as(u32, c.k_ra8_npu_blob_rdesc_size) * k_lt_word_bytes), reg.size);
        ltPutWord(buf, desc + (@as(u32, c.k_ra8_npu_blob_rdesc_data_offset) * k_lt_word_bytes), doff);
        if (reg.baked) {
            for (0..reg.size) |k| {
                buf[cursor + @as(u32, @intCast(k))] = @truncate((k +% 1) & k_lt_byte_mask);
            }
            cursor += reg.size;
        }
    }

    const total: u32 = cursor;
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_magic) * k_lt_word_bytes, @as(u32, c.k_ra8_npu_blob_magic));
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_version) * k_lt_word_bytes, @as(u32, c.k_ra8_npu_blob_version));
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_total_bytes) * k_lt_word_bytes, total);
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_region_count) * k_lt_word_bytes, nreg);
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_cmd_offset) * k_lt_word_bytes, coff);
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_cmd_bytes) * k_lt_word_bytes, cmd_b);
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_accel) * k_lt_word_bytes, @as(u32, c.k_ra8_npu_blob_accel_ethos_u55_256));
    ltPutWord(buf, @as(u32, c.k_ra8_npu_blob_word_checksum) * k_lt_word_bytes, ltFnv(buf, hdr, total));
    return total;
}

fn ltPatchChecksum(buf: [*]u8, total: u32) void {
    ltPutWord(
        buf,
        @as(u32, c.k_ra8_npu_blob_word_checksum) * k_lt_word_bytes,
        ltFnv(buf, @as(u32, c.k_ra8_npu_blob_header_bytes), total),
    );
}

fn ltRegionPtr(idx: u32) [*]u8 {
    const lo_off: u32 = @as(u32, c.k_ra8_npu_off_basep0_lo) +
        (idx * @as(u32, c.k_ra8_npu_basep_stride_bytes));
    const hi_off: u32 = lo_off + @as(u32, c.k_ra8_npu_reg_hi_offset);
    const base: u64 = @as(u64, c.ra8_npu_reg(lo_off).*) |
        (@as(u64, c.ra8_npu_reg(hi_off).*) << k_lt_addr_hi_shift);
    return @ptrFromInt(@as(usize, @intCast(base)));
}

fn ltExec() void {
    const qbase: u64 = @as(u64, c.ra8_npu_reg(c.k_ra8_npu_off_qbase_lo).*) |
        (@as(u64, c.ra8_npu_reg(c.k_ra8_npu_off_qbase_hi).*) << k_lt_addr_hi_shift);
    const w: [*]const u32 = @ptrFromInt(@as(usize, @intCast(qbase)));
    if ((w[c.k_ra8_npu_fake_word_op] & @as(u32, c.k_ra8_npu_fake_magic_mask)) !=
        @as(u32, c.k_ra8_npu_fake_magic))
    {
        c.ra8_npu_reg(c.k_ra8_npu_off_status).* = @as(u32, 1) << c.k_ra8_npu_status_cmd_parse_bit;
        return;
    }
    const src = w[c.k_ra8_npu_fake_word_src];
    const dst = w[c.k_ra8_npu_fake_word_dst];
    const count = w[c.k_ra8_npu_fake_word_count];
    const konst = w[c.k_ra8_npu_fake_word_const];
    const s = ltRegionPtr(src);
    const d = ltRegionPtr(dst);
    for (0..count) |i| {
        d[i] = @truncate((@as(u32, s[i]) + konst) & @as(u32, c.k_ra8_npu_fake_byte_mask));
    }
    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = (@as(u32, 1) << c.k_ra8_npu_status_cmd_end_bit) |
        (@as(u32, 1) << c.k_ra8_npu_status_irq_raised_bit);
}

fn ltGoldenRfield(r: u32, field: c.ra8_npu_blob_rdesc_t) u32 {
    const desc: u32 = @as(u32, c.k_ra8_npu_blob_header_bytes) +
        (r * @as(u32, c.k_ra8_npu_blob_region_desc_bytes));
    return c.ra8_npu_blob_read_word(
        c.ra8_npu_model_addk_fake_blob(),
        desc + (@as(u32, @intCast(field)) * k_lt_word_bytes),
    );
}

fn ltCheckCmdStream(job: *const c.ra8_npu_job_t) !void {
    const cs: [*]const u8 = @ptrCast(job.cmd_stream);
    const exp_op: u32 = @as(u32, c.k_ra8_npu_fake_magic) | @as(u32, c.k_ra8_npu_fake_op_addk);
    const exp_src: u32 = @as(u32, c.k_ra8_npu_region_1);
    const exp_dst: u32 = @as(u32, c.k_ra8_npu_region_2);
    const exp_cnt: u32 = k_lt_out_bytes;
    const exp_k: u32 = k_lt_addk;
    try std.testing.expectEqual(exp_op, c.ra8_npu_blob_read_word(cs, @as(u32, c.k_ra8_npu_fake_word_op) * k_lt_word_bytes));
    try std.testing.expectEqual(exp_src, c.ra8_npu_blob_read_word(cs, @as(u32, c.k_ra8_npu_fake_word_src) * k_lt_word_bytes));
    try std.testing.expectEqual(exp_dst, c.ra8_npu_blob_read_word(cs, @as(u32, c.k_ra8_npu_fake_word_dst) * k_lt_word_bytes));
    try std.testing.expectEqual(exp_cnt, c.ra8_npu_blob_read_word(cs, @as(u32, c.k_ra8_npu_fake_word_count) * k_lt_word_bytes));
    try std.testing.expectEqual(exp_k, c.ra8_npu_blob_read_word(cs, @as(u32, c.k_ra8_npu_fake_word_const) * k_lt_word_bytes));
}

fn ltCheckOutput(blob: [*]const u8, i_off: u32) !void {
    const input = blob + i_off;
    for (0..k_lt_out_bytes) |i| {
        const expected: u8 = @truncate((@as(u32, input[i]) + k_lt_addk) & k_lt_byte_mask);
        try std.testing.expectEqual(expected, s_arena[i]);
    }
}

fn ltBuildAddkModel(
    buf: [*]u8,
    regs: []const LtRegion,
    src_reg: u32,
    dst_reg: u32,
    count: u32,
    konst: u32,
) u32 {
    const total = ltBuild(buf, regs);
    const nreg: u32 = @intCast(regs.len);
    const coff: u32 = @as(u32, c.k_ra8_npu_blob_header_bytes) +
        (nreg * @as(u32, c.k_ra8_npu_blob_region_desc_bytes));
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_src) * k_lt_word_bytes), src_reg);
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_dst) * k_lt_word_bytes), dst_reg);
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_count) * k_lt_word_bytes), count);
    ltPutWord(buf, coff + (@as(u32, c.k_ra8_npu_fake_word_const) * k_lt_word_bytes), konst);
    ltPatchChecksum(buf, total);
    return total;
}

fn ltRunAndVerifyModel(
    table: *const c.ra8_npu_model_table_t,
    idx: u32,
    arena: *const c.ra8_npu_arena_t,
    out_reg: u32,
    out_bytes: u32,
    konst: u32,
) !void {
    const blob: [*]const u8 = @ptrCast(table.models[idx].blob);
    const coff = c.ra8_npu_blob_read_word(blob, @as(u32, c.k_ra8_npu_blob_word_cmd_offset) * k_lt_word_bytes);
    const w_off = c.ra8_npu_blob_read_word(
        blob,
        @as(u32, c.k_ra8_npu_blob_header_bytes) +
            (@as(u32, c.k_ra8_npu_blob_rdesc_data_offset) * k_lt_word_bytes),
    );
    const i_off = c.ra8_npu_blob_read_word(
        blob,
        @as(u32, c.k_ra8_npu_blob_header_bytes) + @as(u32, c.k_ra8_npu_blob_region_desc_bytes) +
            (@as(u32, c.k_ra8_npu_blob_rdesc_data_offset) * k_lt_word_bytes),
    );
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    c.ra8_npu_reg(c.k_ra8_npu_off_status).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_table_load(table, idx, arena, &job));
    try std.testing.expectEqual(@intFromPtr(blob + coff), @intFromPtr(job.cmd_stream));
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + w_off)), job.region_base[0]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + i_off)), job.region_base[1]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());
    ltExec();
    var done = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_poll(&done));
    try std.testing.expect(done);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_clear_irq());

    const in_ptr = blob + i_off;
    const out_ptr: [*]const u8 = @ptrFromInt(@as(usize, @intCast(job.region_base[out_reg])));
    try std.testing.expect(@intFromPtr(out_ptr) >= @intFromPtr(arena.base));
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(out_ptr) & (@as(usize, c.k_ra8_npu_blob_arena_align) - 1));
    for (0..out_bytes) |i| {
        const expected: u8 = @truncate((@as(u32, in_ptr[i]) + konst) & k_lt_byte_mask);
        try std.testing.expectEqual(expected, out_ptr[i]);
    }
}

test "loader maps the golden blob into a runnable job" {
    try ltPrep();

    const blob: [*]const u8 = @ptrCast(c.ra8_npu_model_addk_fake_blob());
    const bytes = c.ra8_npu_model_addk_fake_bytes();
    var arena = ltArena(@sizeOf(@TypeOf(s_arena)));
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_load(blob, bytes, &arena, &job));

    const coff = c.ra8_npu_blob_read_word(blob, @as(u32, c.k_ra8_npu_blob_word_cmd_offset) * k_lt_word_bytes);
    const cbytes = c.ra8_npu_blob_read_word(blob, @as(u32, c.k_ra8_npu_blob_word_cmd_bytes) * k_lt_word_bytes);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + coff)), @as(u64, @intFromPtr(job.cmd_stream)));
    try std.testing.expectEqual(cbytes, job.cmd_stream_bytes);

    try ltCheckCmdStream(&job);

    try std.testing.expectEqual(@as(u8, 3), job.region_count);
    const w_off = ltGoldenRfield(0, c.k_ra8_npu_blob_rdesc_data_offset);
    const i_off = ltGoldenRfield(1, c.k_ra8_npu_blob_rdesc_data_offset);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + w_off)), job.region_base[c.k_ra8_npu_region_0]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + i_off)), job.region_base[c.k_ra8_npu_region_1]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(&s_arena)), job.region_base[c.k_ra8_npu_region_2]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_submit(&job));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_run());
    ltExec();
    var done = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_poll(&done));
    try std.testing.expect(done);

    try ltCheckOutput(blob, i_off);
}

test "loader rejects null arguments" {
    const blob = c.ra8_npu_model_addk_fake_blob();
    const bytes = c.ra8_npu_model_addk_fake_bytes();
    var arena = ltArena(@sizeOf(@TypeOf(s_arena)));
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_load(null, bytes, &arena, &job));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_load(blob, bytes, null, &job));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_load(blob, bytes, &arena, null));
}

test "loader rejects malformed containers" {
    var arena = ltArena(@sizeOf(@TypeOf(s_arena)));
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    const regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const total = ltBuild(&s_scratch, &regs);

    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_npu_load(&s_scratch, 4, &arena, &job));

    ltPutWord(&s_scratch, @as(u32, c.k_ra8_npu_blob_word_magic) * k_lt_word_bytes, k_t_bad_magic);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_load(&s_scratch, total, &arena, &job));

    _ = ltBuild(&s_scratch, &regs);
    ltPutWord(&s_scratch, @as(u32, c.k_ra8_npu_blob_word_version) * k_lt_word_bytes, k_t_bad_version);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_load(&s_scratch, total, &arena, &job));

    _ = ltBuild(&s_scratch, &regs);
    ltPutWord(&s_scratch, @as(u32, c.k_ra8_npu_blob_word_total_bytes) * k_lt_word_bytes, total + k_t_size_overshoot);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_npu_load(&s_scratch, total, &arena, &job));

    _ = ltBuild(&s_scratch, &regs);
    ltPutWord(&s_scratch, @as(u32, c.k_ra8_npu_blob_word_region_count) * k_lt_word_bytes, k_t_bad_region_count);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_load(&s_scratch, total, &arena, &job));

    _ = ltBuild(&s_scratch, &regs);
    ltPutWord(&s_scratch, @as(u32, c.k_ra8_npu_blob_word_cmd_bytes) * k_lt_word_bytes, 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_npu_load(&s_scratch, total, &arena, &job));

    _ = ltBuild(&s_scratch, &regs);
    ltPutWord(&s_scratch, @as(u32, c.k_ra8_npu_blob_word_cmd_offset) * k_lt_word_bytes, total);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_npu_load(&s_scratch, total, &arena, &job));

    _ = ltBuild(&s_scratch, &regs);
    ltPutWord(
        &s_scratch,
        @as(u32, c.k_ra8_npu_blob_word_region_count) * k_lt_word_bytes,
        @as(u32, c.k_ra8_npu_region_count),
    );
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_npu_load(&s_scratch, total, &arena, &job));
}

test "loader rejects a corrupted payload" {
    var arena = ltArena(@sizeOf(@TypeOf(s_arena)));
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    const regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const total = ltBuild(&s_scratch, &regs);
    s_scratch[total - 1] ^= @as(u8, k_lt_byte_mask);
    try std.testing.expectEqual(c.k_ra8_err_checksum_mismatch, c.ra8_npu_load(&s_scratch, total, &arena, &job));
}

test "loader rejects a baked region outside the blob" {
    var arena = ltArena(@sizeOf(@TypeOf(s_arena)));
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    const regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const total = ltBuild(&s_scratch, &regs);
    ltPutWord(
        &s_scratch,
        @as(u32, c.k_ra8_npu_blob_header_bytes) +
            (@as(u32, c.k_ra8_npu_blob_rdesc_data_offset) * k_lt_word_bytes),
        total,
    );
    ltPatchChecksum(&s_scratch, total);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_npu_load(&s_scratch, total, &arena, &job));
}

test "loader rejects when runtime regions do not fit" {
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);

    const one = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = 64 },
    };
    const t1 = ltBuild(&s_scratch, &one);
    var empty = ltArena(0);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_npu_load(&s_scratch, t1, &empty, &job));

    const two = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .baked = false, .size = 50 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = 50 },
    };
    const t2 = ltBuild(&s_scratch, &two);
    var small = ltArena(k_t_arena_too_small);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_npu_load(&s_scratch, t2, &small, &job));
}

test "loader resolves an alias region onto its target's base" {
    var arena = ltArena(@sizeOf(@TypeOf(s_arena)));
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);

    const regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .size = k_lt_alias_bytes },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .size = k_lt_alias_bytes, .alias = true, .target = 0 },
    };
    const total = ltBuild(&s_scratch, &regs);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_load(&s_scratch, total, &arena, &job));

    try std.testing.expectEqual(job.region_base[c.k_ra8_npu_region_0], job.region_base[c.k_ra8_npu_region_1]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(&s_arena)), job.region_base[c.k_ra8_npu_region_0]);
}

test "arena query skips alias regions, as the load does (RA8FW-429)" {
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);

    const regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .size = k_lt_alias_bytes },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .size = k_lt_alias_bytes, .alias = true, .target = 0 },
    };
    const total = ltBuild(&s_scratch, &regs);
    var needed: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_arena_bytes(&s_scratch, total, &needed));
    try std.testing.expectEqual(k_lt_alias_bytes, needed);

    var exact = ltArena(needed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_load(&s_scratch, total, &exact, &job));
}

test "arena query reports exactly what the golden model needs" {
    try ltPrep();
    var needed: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_npu_arena_bytes(c.ra8_npu_model_addk_fake_blob(), c.ra8_npu_model_addk_fake_bytes(), &needed),
    );
    try std.testing.expectEqual(k_lt_out_bytes, needed);
    try std.testing.expect(needed <= @sizeOf(@TypeOf(s_arena)));

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    var exact = ltArena(needed);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_npu_load(c.ra8_npu_model_addk_fake_blob(), c.ra8_npu_model_addk_fake_bytes(), &exact, &job),
    );

    var short_by_one = ltArena(needed - 1);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_npu_load(c.ra8_npu_model_addk_fake_blob(), c.ra8_npu_model_addk_fake_bytes(), &short_by_one, &job),
    );
}

test "loader rejects malformed alias regions" {
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);

    const baked_alias = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .size = k_lt_alias_bytes },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = true, .size = k_lt_alias_bytes, .alias = true, .target = 0 },
    };
    const t1 = ltBuild(&s_scratch, &baked_alias);
    var a1 = ltArena(@sizeOf(@TypeOf(s_arena)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_load(&s_scratch, t1, &a1, &job));

    const self_alias = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .size = k_lt_alias_bytes, .alias = true, .target = 0 },
    };
    const t2 = ltBuild(&s_scratch, &self_alias);
    var a2 = ltArena(@sizeOf(@TypeOf(s_arena)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_load(&s_scratch, t2, &a2, &job));

    const size_mismatch = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .size = k_lt_alias_bytes },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .size = k_lt_alias_bytes / 2, .alias = true, .target = 0 },
    };
    const t3 = ltBuild(&s_scratch, &size_mismatch);
    var a3 = ltArena(@sizeOf(@TypeOf(s_arena)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_load(&s_scratch, t3, &a3, &job));
}

test "arena query skips baked regions and counts alignment padding" {
    var needed: u32 = 1;

    const baked_only = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const t1 = ltBuild(&s_scratch, &baked_only);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_arena_bytes(&s_scratch, t1, &needed));
    try std.testing.expectEqual(@as(u32, 0), needed);

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    const none: c.ra8_npu_arena_t = .{ .base = null, .bytes = 0 };
    try ltPrep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_load(&s_scratch, t1, &none, &job));

    const padded = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .baked = false, .size = k_lt_pad_size },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = k_lt_pad_size },
    };
    const t2 = ltBuild(&s_scratch, &padded);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_arena_bytes(&s_scratch, t2, &needed));
    try std.testing.expectEqual(k_lt_pad_expect, needed);

    var fits = ltArena(needed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_load(&s_scratch, t2, &fits, &job));
    var one_short = ltArena(needed - 1);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_npu_load(&s_scratch, t2, &one_short, &job));
}

test "arena query refuses null arguments, bad containers, and overflow" {
    var needed: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_arena_bytes(null, 64, &needed));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_arena_bytes(c.ra8_npu_model_addk_fake_blob(), c.ra8_npu_model_addk_fake_bytes(), null),
    );

    const regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = 64 },
    };
    const total = ltBuild(&s_scratch, &regs);
    ltPutWord(&s_scratch, @as(u32, c.k_ra8_npu_blob_word_magic) * k_lt_word_bytes, k_t_bad_magic);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_arena_bytes(&s_scratch, total, &needed));

    const huge = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .baked = false, .size = k_lt_huge_size },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = k_lt_huge_size },
    };
    const t2 = ltBuild(&s_scratch, &huge);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_npu_arena_bytes(&s_scratch, t2, &needed));

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    var arena = ltArena(@sizeOf(@TypeOf(s_arena)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_npu_load(&s_scratch, t2, &arena, &job));
}

test "flash XIP model binding validates OSPI CS0/CS1 windows and blobs" {
    const regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_weights), .baked = true, .size = 16 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_input), .baked = true, .size = 24 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = 24 },
    };
    const len = ltBuildAddkModel(@ptrCast(&s_xip_flash[64]), &regs, 1, 2, 24, 3);
    const cs0: c.ra8_npu_flash_window_t = .{
        .mapped_base = &s_xip_flash,
        .xip_base = c.k_ra8_mem_ospi_cs0_base,
        .window_bytes = @sizeOf(@TypeOf(s_xip_flash)),
    };
    const cs1: c.ra8_npu_flash_window_t = .{
        .mapped_base = &s_xip_flash,
        .xip_base = c.k_ra8_mem_ospi_cs1_base,
        .window_bytes = @sizeOf(@TypeOf(s_xip_flash)),
    };
    var e: c.ra8_npu_model_entry_t = std.mem.zeroes(c.ra8_npu_model_entry_t);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_model_from_flash(&cs0, 64, len, &e));
    try std.testing.expectEqual(@intFromPtr(&s_xip_flash[64]), @intFromPtr(e.blob));
    try std.testing.expectEqual(@as(u32, c.k_ra8_mem_ospi_cs0_base) + 64, e.xip_addr);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_model_from_flash(&cs1, 64, len, &e));
    try std.testing.expectEqual(@as(u32, c.k_ra8_mem_ospi_cs1_base) + 64, e.xip_addr);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_model_from_flash(null, 64, len, &e));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_model_from_flash(&cs0, 64, len, null));
    const no_map: c.ra8_npu_flash_window_t = .{
        .mapped_base = null,
        .xip_base = c.k_ra8_mem_ospi_cs0_base,
        .window_bytes = 256,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_model_from_flash(&no_map, 0, len, &e));
    const bad_base: c.ra8_npu_flash_window_t = .{
        .mapped_base = &s_xip_flash,
        .xip_base = @as(u32, c.k_ra8_mem_mram_base),
        .window_bytes = 256,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_model_from_flash(&bad_base, 64, len, &e));
    const zero_win: c.ra8_npu_flash_window_t = .{
        .mapped_base = &s_xip_flash,
        .xip_base = c.k_ra8_mem_ospi_cs0_base,
        .window_bytes = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_npu_model_from_flash(&zero_win, 0, len, &e));
    const huge_win: c.ra8_npu_flash_window_t = .{
        .mapped_base = &s_xip_flash,
        .xip_base = c.k_ra8_mem_ospi_cs0_base,
        .window_bytes = @as(u32, c.k_ra8_npu_xip_ospi_cs_size) + 1,
    };
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_npu_model_from_flash(&huge_win, 64, len, &e));
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_npu_model_from_flash(&cs0, @sizeOf(@TypeOf(s_xip_flash)) - 16, len, &e),
    );

    s_xip_flash[64 + len - 1] ^= 0x5A;
    try std.testing.expectEqual(c.k_ra8_err_checksum_mismatch, c.ra8_npu_model_from_flash(&cs0, 64, len, &e));
}

test "two external flash models alternate over one shared scratch arena" {
    const det_regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_weights), .baked = true, .size = 16 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_input), .baked = true, .size = 24 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .baked = false, .size = 32 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = 24 },
    };
    const rec_regs = [_]LtRegion{
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_weights), .baked = true, .size = 32 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_input), .baked = true, .size = 40 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_scratch), .baked = false, .size = 50 },
        .{ .role = @as(u32, c.k_ra8_npu_blob_role_output), .baked = false, .size = 40 },
    };
    const det_off: u32 = 0;
    const rec_off: u32 = 1024;
    const det_len = ltBuildAddkModel(@ptrCast(&s_xip_flash[det_off]), &det_regs, 1, 3, 24, 5);
    const rec_len = ltBuildAddkModel(@ptrCast(&s_xip_flash[rec_off]), &rec_regs, 1, 3, 40, 11);

    const cs0: c.ra8_npu_flash_window_t = .{
        .mapped_base = &s_xip_flash,
        .xip_base = c.k_ra8_mem_ospi_cs0_base,
        .window_bytes = @sizeOf(@TypeOf(s_xip_flash)),
    };
    var entries: [2]c.ra8_npu_model_entry_t = @splat(std.mem.zeroes(c.ra8_npu_model_entry_t));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_model_from_flash(&cs0, det_off, det_len, &entries[0]));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_model_from_flash(&cs0, rec_off, rec_len, &entries[1]));

    const table: c.ra8_npu_model_table_t = .{ .models = &entries, .count = 2 };
    var det_need: u32 = 0;
    var rec_need: u32 = 0;
    var shared_bytes: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_arena_bytes(entries[0].blob, entries[0].blob_bytes, &det_need));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_arena_bytes(entries[1].blob, entries[1].blob_bytes, &rec_need));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_shared_arena_bytes(&table, &shared_bytes));
    try std.testing.expect(rec_need > det_need);
    try std.testing.expectEqual(rec_need, shared_bytes);

    const shared: c.ra8_npu_arena_t = .{ .base = &s_shared_arena, .bytes = shared_bytes };
    try ltPrep();
    try ltRunAndVerifyModel(&table, 0, &shared, 3, 24, 5);
    try ltRunAndVerifyModel(&table, 1, &shared, 3, 40, 11);
    try ltRunAndVerifyModel(&table, 0, &shared, 3, 24, 5);
    try ltRunAndVerifyModel(&table, 1, &shared, 3, 40, 11);

    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    const too_short: c.ra8_npu_arena_t = .{ .base = &s_shared_arena, .bytes = shared_bytes - 1 };
    const unaligned: c.ra8_npu_arena_t = .{ .base = @ptrCast(&s_shared_arena[1]), .bytes = shared_bytes };
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_npu_table_load(&table, 1, &too_short, &job));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_table_load(&table, 0, &unaligned, &job));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_npu_table_load(&table, 2, &shared, &job));
}

test "multi-model table planner and loader guard invalid tables" {
    var canary: u32 = 0xCAFEBABE;
    var bad_list = [2]c.ra8_npu_model_entry_t{
        .{
            .blob = c.ra8_npu_model_addk_fake_blob(),
            .blob_bytes = c.ra8_npu_model_addk_fake_bytes(),
            .xip_addr = 0,
        },
        .{
            .blob = &s_scratch,
            .blob_bytes = 8,
            .xip_addr = 0,
        },
    };
    const empty_tbl: c.ra8_npu_model_table_t = .{ .models = &bad_list, .count = 0 };
    const over_tbl: c.ra8_npu_model_table_t = .{ .models = &bad_list, .count = @as(u32, c.k_ra8_npu_max_models) + 1 };
    const corrupt_tb: c.ra8_npu_model_table_t = .{ .models = &bad_list, .count = 2 };
    var job: c.ra8_npu_job_t = std.mem.zeroes(c.ra8_npu_job_t);
    const arena: c.ra8_npu_arena_t = .{ .base = &s_shared_arena, .bytes = @sizeOf(@TypeOf(s_shared_arena)) };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_shared_arena_bytes(null, &canary));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_shared_arena_bytes(&empty_tbl, &canary));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_npu_shared_arena_bytes(&over_tbl, &canary));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_npu_shared_arena_bytes(&corrupt_tb, &canary));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), canary);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_npu_table_load(null, 0, &arena, &job));
}
