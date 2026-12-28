// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_npu_loader`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const npu = @import("npu_test_helpers.zig");

const t_bad_magic: u32 = 0xDEADBEEF;
const t_bad_version: u32 = 99;
const t_bad_region_count: u32 = 9;
const t_size_overshoot: u32 = 1000;
const t_arena_too_small: u32 = 50;

const lt_arena_bytes: u32 = 256;
const lt_scratch_bytes: u32 = 512;
const lt_addr_hi_shift: u6 = 32;
const lt_addk: u32 = 17;
const lt_out_bytes: u32 = 64;
const lt_byte_mask: u32 = 0xFF;
const lt_word_bytes: u32 = 4;
const lt_pad_size: u32 = 50;
const lt_pad_expect: u32 = 114;
const lt_huge_size: u32 = 0xFFFFFFF0;
const lt_alias_bytes: u32 = 32;

var state_arena: [lt_arena_bytes]u8 = @splat(0);
var scratch: [lt_scratch_bytes]u8 = @splat(0);
var xip_flash: [4096]u8 = @splat(0);
var shared_arena: [512]u8 align(16) = @splat(0);

const LtRegion = struct {
    role: u32 = 0,
    baked: bool = false,
    size: u32 = 0,
    alias: bool = false,
    target: u32 = 0,
};

fn ltPrep() !void {
    _ = hal.abi.ra8_npu_deinit();
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_init());
}

fn ltArena(bytes: u32) npu.Ra8NpuArena {
    return .{ .base = &state_arena, .bytes = bytes };
}

fn ltPutWord(buf: [*]u8, off: u32, val: u32) void {
    for (0..lt_word_bytes) |i| {
        const shift: u5 = @intCast(i * 8);
        buf[off + i] = @truncate((val >> shift) & lt_byte_mask);
    }
}

fn ltFnv(buf: [*]const u8, start: u32, end: u32) u32 {
    var digest: u32 = @as(u32, npu.ra8_npu_blob_fnv_offset);
    var i: u32 = start;
    while (i < end) : (i += 1) {
        digest = (digest ^ @as(u32, buf[i])) *% @as(u32, npu.ra8_npu_blob_fnv_prime);
    }
    return digest;
}

fn ltBuild(buf: [*]u8, regs: []const LtRegion) u32 {
    const hdr: u32 = @as(u32, npu.ra8_npu_blob_header_bytes);
    const rdb: u32 = @as(u32, npu.ra8_npu_blob_region_desc_bytes);
    const cmd_n: u32 = @as(u32, npu.ra8_npu_fake_word_num);
    const cmd_b: u32 = cmd_n * lt_word_bytes;
    const nreg: u32 = @intCast(regs.len);
    const coff: u32 = hdr + (nreg * rdb);
    var cursor: u32 = coff + cmd_b;

    ltPutWord(
        buf,
        coff + (@as(u32, npu.ra8_npu_fake_word_op) * lt_word_bytes),
        @as(u32, npu.ra8_npu_fake_magic) | @as(u32, npu.ra8_npu_fake_op_addk),
    );
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_src) * lt_word_bytes), 0);
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_dst) * lt_word_bytes), 0);
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_count) * lt_word_bytes), 1);
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_const) * lt_word_bytes), 0);

    for (regs, 0..) |reg, r_idx| {
        const r: u32 = @intCast(r_idx);
        const desc: u32 = hdr + (r * rdb);
        var flags: u32 = if (reg.baked) @as(u32, npu.ra8_npu_blob_rflag_baked) else 0;
        var doff: u32 = if (reg.baked) cursor else 0;
        if (reg.alias) {
            flags |= @as(u32, npu.ra8_npu_blob_rflag_alias);
            doff = reg.target;
        }
        ltPutWord(buf, desc + (@as(u32, npu.ra8_npu_blob_rdesc_role) * lt_word_bytes), reg.role);
        ltPutWord(buf, desc + (@as(u32, npu.ra8_npu_blob_rdesc_flags) * lt_word_bytes), flags);
        ltPutWord(buf, desc + (@as(u32, npu.ra8_npu_blob_rdesc_size) * lt_word_bytes), reg.size);
        ltPutWord(buf, desc + (@as(u32, npu.ra8_npu_blob_rdesc_data_offset) * lt_word_bytes), doff);
        if (reg.baked) {
            for (0..reg.size) |k| {
                buf[cursor + @as(u32, @intCast(k))] = @truncate((k +% 1) & lt_byte_mask);
            }
            cursor += reg.size;
        }
    }

    const total: u32 = cursor;
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_magic) * lt_word_bytes, @as(u32, npu.ra8_npu_blob_magic));
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_version) * lt_word_bytes, @as(u32, npu.ra8_npu_blob_version));
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_total_bytes) * lt_word_bytes, total);
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_region_count) * lt_word_bytes, nreg);
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_cmd_offset) * lt_word_bytes, coff);
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_cmd_bytes) * lt_word_bytes, cmd_b);
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_accel) * lt_word_bytes, @as(u32, npu.ra8_npu_blob_accel_ethos_u55_256));
    ltPutWord(buf, @as(u32, npu.ra8_npu_blob_word_checksum) * lt_word_bytes, ltFnv(buf, hdr, total));
    return total;
}

fn ltPatchChecksum(buf: [*]u8, total: u32) void {
    ltPutWord(
        buf,
        @as(u32, npu.ra8_npu_blob_word_checksum) * lt_word_bytes,
        ltFnv(buf, @as(u32, npu.ra8_npu_blob_header_bytes), total),
    );
}

fn ltRegionPtr(idx: u32) [*]u8 {
    const lo_off: u32 = @as(u32, npu.ra8_npu_off_basep0_lo) +
        (idx * @as(u32, npu.ra8_npu_basep_stride_bytes));
    const hi_off: u32 = lo_off + @as(u32, npu.ra8_npu_reg_hi_offset);
    const base: u64 = @as(u64, npu.ra8_npu_reg(lo_off).*) |
        (@as(u64, npu.ra8_npu_reg(hi_off).*) << lt_addr_hi_shift);
    return @ptrFromInt(@as(usize, @intCast(base)));
}

fn ltExec() void {
    const qbase: u64 = @as(u64, npu.ra8_npu_reg(npu.ra8_npu_off_qbase_lo).*) |
        (@as(u64, npu.ra8_npu_reg(npu.ra8_npu_off_qbase_hi).*) << lt_addr_hi_shift);
    const w: [*]const u32 = @ptrFromInt(@as(usize, @intCast(qbase)));
    if ((w[npu.ra8_npu_fake_word_op] & @as(u32, npu.ra8_npu_fake_magic_mask)) !=
        @as(u32, npu.ra8_npu_fake_magic))
    {
        npu.ra8_npu_reg(npu.ra8_npu_off_status).* = @as(u32, 1) << npu.ra8_npu_status_cmd_parse_bit;
        return;
    }
    const src = w[npu.ra8_npu_fake_word_src];
    const dst = w[npu.ra8_npu_fake_word_dst];
    const count = w[npu.ra8_npu_fake_word_count];
    const konst = w[npu.ra8_npu_fake_word_const];
    const s = ltRegionPtr(src);
    const d = ltRegionPtr(dst);
    for (0..count) |i| {
        d[i] = @truncate((@as(u32, s[i]) + konst) & @as(u32, npu.ra8_npu_fake_byte_mask));
    }
    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = (@as(u32, 1) << npu.ra8_npu_status_cmd_end_bit) |
        (@as(u32, 1) << npu.ra8_npu_status_irq_raised_bit);
}

fn ltGoldenRfield(r: u32, field: npu.Ra8NpuBlobRdesc) u32 {
    const desc: u32 = @as(u32, npu.ra8_npu_blob_header_bytes) +
        (r * @as(u32, npu.ra8_npu_blob_region_desc_bytes));
    return npu.ra8_npu_blob_read_word(
        npu.ra8_npu_model_addk_fake_blob(),
        desc + (@as(u32, @intCast(field)) * lt_word_bytes),
    );
}

fn ltCheckCmdStream(job: *const npu.Ra8NpuJob) !void {
    const cs: [*]const u8 = @ptrCast(job.cmd_stream);
    const exp_op: u32 = @as(u32, npu.ra8_npu_fake_magic) | @as(u32, npu.ra8_npu_fake_op_addk);
    const exp_src: u32 = @as(u32, npu.ra8_npu_region_1);
    const exp_dst: u32 = @as(u32, npu.ra8_npu_region_2);
    const exp_cnt: u32 = lt_out_bytes;
    const exp_k: u32 = lt_addk;
    try std.testing.expectEqual(exp_op, npu.ra8_npu_blob_read_word(cs, @as(u32, npu.ra8_npu_fake_word_op) * lt_word_bytes));
    try std.testing.expectEqual(exp_src, npu.ra8_npu_blob_read_word(cs, @as(u32, npu.ra8_npu_fake_word_src) * lt_word_bytes));
    try std.testing.expectEqual(exp_dst, npu.ra8_npu_blob_read_word(cs, @as(u32, npu.ra8_npu_fake_word_dst) * lt_word_bytes));
    try std.testing.expectEqual(exp_cnt, npu.ra8_npu_blob_read_word(cs, @as(u32, npu.ra8_npu_fake_word_count) * lt_word_bytes));
    try std.testing.expectEqual(exp_k, npu.ra8_npu_blob_read_word(cs, @as(u32, npu.ra8_npu_fake_word_const) * lt_word_bytes));
}

fn ltCheckOutput(blob: [*]const u8, i_off: u32) !void {
    const input = blob + i_off;
    for (0..lt_out_bytes) |i| {
        const expected: u8 = @truncate((@as(u32, input[i]) + lt_addk) & lt_byte_mask);
        try std.testing.expectEqual(expected, state_arena[i]);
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
    const coff: u32 = @as(u32, npu.ra8_npu_blob_header_bytes) +
        (nreg * @as(u32, npu.ra8_npu_blob_region_desc_bytes));
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_src) * lt_word_bytes), src_reg);
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_dst) * lt_word_bytes), dst_reg);
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_count) * lt_word_bytes), count);
    ltPutWord(buf, coff + (@as(u32, npu.ra8_npu_fake_word_const) * lt_word_bytes), konst);
    ltPatchChecksum(buf, total);
    return total;
}

fn ltRunAndVerifyModel(
    table: *const npu.Ra8NpuModelTable,
    idx: u32,
    arena: *const npu.Ra8NpuArena,
    out_reg: u32,
    out_bytes: u32,
    konst: u32,
) !void {
    const blob: [*]const u8 = @ptrCast(table.models.?[idx].blob);
    const coff = npu.ra8_npu_blob_read_word(blob, @as(u32, npu.ra8_npu_blob_word_cmd_offset) * lt_word_bytes);
    const w_off = npu.ra8_npu_blob_read_word(
        blob,
        @as(u32, npu.ra8_npu_blob_header_bytes) +
            (@as(u32, npu.ra8_npu_blob_rdesc_data_offset) * lt_word_bytes),
    );
    const i_off = npu.ra8_npu_blob_read_word(
        blob,
        @as(u32, npu.ra8_npu_blob_header_bytes) + @as(u32, npu.ra8_npu_blob_region_desc_bytes) +
            (@as(u32, npu.ra8_npu_blob_rdesc_data_offset) * lt_word_bytes),
    );
    var job: npu.Ra8NpuJob = .{};
    npu.ra8_npu_reg(npu.ra8_npu_off_status).* = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_table_load(table, idx, arena, &job));
    try std.testing.expectEqual(@intFromPtr(blob + coff), @intFromPtr(job.cmd_stream));
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + w_off)), job.region_base[0]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + i_off)), job.region_base[1]);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());
    ltExec();
    var done = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_poll(&done));
    try std.testing.expect(done);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_clear_irq());

    const in_ptr = blob + i_off;
    const out_ptr: [*]const u8 = @ptrFromInt(@as(usize, @intCast(job.region_base[out_reg])));
    try std.testing.expect(@intFromPtr(out_ptr) >= @intFromPtr(arena.base));
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(out_ptr) & (@as(usize, npu.ra8_npu_blob_arena_align) - 1));
    for (0..out_bytes) |i| {
        const expected: u8 = @truncate((@as(u32, in_ptr[i]) + konst) & lt_byte_mask);
        try std.testing.expectEqual(expected, out_ptr[i]);
    }
}

test "loader maps the golden blob into a runnable job" {
    try ltPrep();

    const blob: [*]const u8 = @ptrCast(npu.ra8_npu_model_addk_fake_blob());
    const bytes = npu.ra8_npu_model_addk_fake_bytes();
    var arena = ltArena(@sizeOf(@TypeOf(state_arena)));
    var job: npu.Ra8NpuJob = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_load(blob, bytes, &arena, &job));

    const coff = npu.ra8_npu_blob_read_word(blob, @as(u32, npu.ra8_npu_blob_word_cmd_offset) * lt_word_bytes);
    const cbytes = npu.ra8_npu_blob_read_word(blob, @as(u32, npu.ra8_npu_blob_word_cmd_bytes) * lt_word_bytes);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + coff)), @as(u64, @intFromPtr(job.cmd_stream)));
    try std.testing.expectEqual(cbytes, job.cmd_stream_bytes);

    try ltCheckCmdStream(&job);

    try std.testing.expectEqual(@as(u8, 3), job.region_count);
    const w_off = ltGoldenRfield(0, npu.ra8_npu_blob_rdesc_data_offset);
    const i_off = ltGoldenRfield(1, npu.ra8_npu_blob_rdesc_data_offset);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + w_off)), job.region_base[npu.ra8_npu_region_0]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(blob + i_off)), job.region_base[npu.ra8_npu_region_1]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(&state_arena)), job.region_base[npu.ra8_npu_region_2]);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_submit(&job));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_run());
    ltExec();
    var done = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_poll(&done));
    try std.testing.expect(done);

    try ltCheckOutput(blob, i_off);
}

test "loader rejects null arguments" {
    const blob = npu.ra8_npu_model_addk_fake_blob();
    const bytes = npu.ra8_npu_model_addk_fake_bytes();
    var arena = ltArena(@sizeOf(@TypeOf(state_arena)));
    var job: npu.Ra8NpuJob = .{};
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_load(null, bytes, &arena, &job));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_load(blob, bytes, null, &job));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_load(blob, bytes, &arena, null));
}

test "loader rejects malformed containers" {
    var arena = ltArena(@sizeOf(@TypeOf(state_arena)));
    var job: npu.Ra8NpuJob = .{};
    const regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const total = ltBuild(&scratch, &regs);

    try std.testing.expectEqual(err.invalid_size, hal.abi.ra8_npu_load(&scratch, 4, &arena, &job));

    ltPutWord(&scratch, @as(u32, npu.ra8_npu_blob_word_magic) * lt_word_bytes, t_bad_magic);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));

    _ = ltBuild(&scratch, &regs);
    ltPutWord(&scratch, @as(u32, npu.ra8_npu_blob_word_version) * lt_word_bytes, t_bad_version);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));

    _ = ltBuild(&scratch, &regs);
    ltPutWord(&scratch, @as(u32, npu.ra8_npu_blob_word_total_bytes) * lt_word_bytes, total + t_size_overshoot);
    try std.testing.expectEqual(err.out_of_range, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));

    _ = ltBuild(&scratch, &regs);
    ltPutWord(&scratch, @as(u32, npu.ra8_npu_blob_word_region_count) * lt_word_bytes, t_bad_region_count);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));

    _ = ltBuild(&scratch, &regs);
    ltPutWord(&scratch, @as(u32, npu.ra8_npu_blob_word_cmd_bytes) * lt_word_bytes, 0);
    try std.testing.expectEqual(err.invalid_size, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));

    _ = ltBuild(&scratch, &regs);
    ltPutWord(&scratch, @as(u32, npu.ra8_npu_blob_word_cmd_offset) * lt_word_bytes, total);
    try std.testing.expectEqual(err.out_of_range, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));

    _ = ltBuild(&scratch, &regs);
    ltPutWord(
        &scratch,
        @as(u32, npu.ra8_npu_blob_word_region_count) * lt_word_bytes,
        @as(u32, npu.ra8_npu_region_count),
    );
    try std.testing.expectEqual(err.out_of_range, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));
}

test "loader rejects a corrupted payload" {
    var arena = ltArena(@sizeOf(@TypeOf(state_arena)));
    var job: npu.Ra8NpuJob = .{};
    const regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const total = ltBuild(&scratch, &regs);
    scratch[total - 1] ^= @as(u8, lt_byte_mask);
    try std.testing.expectEqual(err.checksum_mismatch, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));
}

test "loader rejects a baked region outside the blob" {
    var arena = ltArena(@sizeOf(@TypeOf(state_arena)));
    var job: npu.Ra8NpuJob = .{};
    const regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const total = ltBuild(&scratch, &regs);
    ltPutWord(
        &scratch,
        @as(u32, npu.ra8_npu_blob_header_bytes) +
            (@as(u32, npu.ra8_npu_blob_rdesc_data_offset) * lt_word_bytes),
        total,
    );
    ltPatchChecksum(&scratch, total);
    try std.testing.expectEqual(err.out_of_range, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));
}

test "loader rejects when runtime regions do not fit" {
    var job: npu.Ra8NpuJob = .{};

    const one = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = 64 },
    };
    const t1 = ltBuild(&scratch, &one);
    var empty = ltArena(0);
    try std.testing.expectEqual(err.no_mem, hal.abi.ra8_npu_load(&scratch, t1, &empty, &job));

    const two = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .baked = false, .size = 50 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = 50 },
    };
    const t2 = ltBuild(&scratch, &two);
    var small = ltArena(t_arena_too_small);
    try std.testing.expectEqual(err.no_mem, hal.abi.ra8_npu_load(&scratch, t2, &small, &job));
}

test "loader resolves an alias region onto its target's base" {
    var arena = ltArena(@sizeOf(@TypeOf(state_arena)));
    var job: npu.Ra8NpuJob = .{};

    const regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .size = lt_alias_bytes },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .size = lt_alias_bytes, .alias = true, .target = 0 },
    };
    const total = ltBuild(&scratch, &regs);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_load(&scratch, total, &arena, &job));

    try std.testing.expectEqual(job.region_base[npu.ra8_npu_region_0], job.region_base[npu.ra8_npu_region_1]);
    try std.testing.expectEqual(@as(u64, @intFromPtr(&state_arena)), job.region_base[npu.ra8_npu_region_0]);
}

test "arena query skips alias regions, as the load does (RA8FW-429)" {
    var job: npu.Ra8NpuJob = .{};

    const regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .size = lt_alias_bytes },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .size = lt_alias_bytes, .alias = true, .target = 0 },
    };
    const total = ltBuild(&scratch, &regs);
    var needed: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_arena_bytes(&scratch, total, &needed));
    try std.testing.expectEqual(lt_alias_bytes, needed);

    var exact = ltArena(needed);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_load(&scratch, total, &exact, &job));
}

test "arena query reports exactly what the golden model needs" {
    try ltPrep();
    var needed: u32 = 0;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_npu_arena_bytes(npu.ra8_npu_model_addk_fake_blob(), npu.ra8_npu_model_addk_fake_bytes(), &needed),
    );
    try std.testing.expectEqual(lt_out_bytes, needed);
    try std.testing.expect(needed <= @sizeOf(@TypeOf(state_arena)));

    var job: npu.Ra8NpuJob = .{};
    var exact = ltArena(needed);
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_npu_load(npu.ra8_npu_model_addk_fake_blob(), npu.ra8_npu_model_addk_fake_bytes(), &exact, &job),
    );

    var short_by_one = ltArena(needed - 1);
    try std.testing.expectEqual(
        err.no_mem,
        hal.abi.ra8_npu_load(npu.ra8_npu_model_addk_fake_blob(), npu.ra8_npu_model_addk_fake_bytes(), &short_by_one, &job),
    );
}

test "loader rejects malformed alias regions" {
    var job: npu.Ra8NpuJob = .{};

    const baked_alias = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .size = lt_alias_bytes },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = true, .size = lt_alias_bytes, .alias = true, .target = 0 },
    };
    const t1 = ltBuild(&scratch, &baked_alias);
    var a1 = ltArena(@sizeOf(@TypeOf(state_arena)));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_load(&scratch, t1, &a1, &job));

    const self_alias = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .size = lt_alias_bytes, .alias = true, .target = 0 },
    };
    const t2 = ltBuild(&scratch, &self_alias);
    var a2 = ltArena(@sizeOf(@TypeOf(state_arena)));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_load(&scratch, t2, &a2, &job));

    const size_mismatch = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .size = lt_alias_bytes },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .size = lt_alias_bytes / 2, .alias = true, .target = 0 },
    };
    const t3 = ltBuild(&scratch, &size_mismatch);
    var a3 = ltArena(@sizeOf(@TypeOf(state_arena)));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_load(&scratch, t3, &a3, &job));
}

test "arena query skips baked regions and counts alignment padding" {
    var needed: u32 = 1;

    const baked_only = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_weights), .baked = true, .size = 32 },
    };
    const t1 = ltBuild(&scratch, &baked_only);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_arena_bytes(&scratch, t1, &needed));
    try std.testing.expectEqual(@as(u32, 0), needed);

    var job: npu.Ra8NpuJob = .{};
    const none: npu.Ra8NpuArena = .{ .base = null, .bytes = 0 };
    try ltPrep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_load(&scratch, t1, &none, &job));

    const padded = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .baked = false, .size = lt_pad_size },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = lt_pad_size },
    };
    const t2 = ltBuild(&scratch, &padded);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_arena_bytes(&scratch, t2, &needed));
    try std.testing.expectEqual(lt_pad_expect, needed);

    var fits = ltArena(needed);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_load(&scratch, t2, &fits, &job));
    var one_short = ltArena(needed - 1);
    try std.testing.expectEqual(err.no_mem, hal.abi.ra8_npu_load(&scratch, t2, &one_short, &job));
}

test "arena query refuses null arguments, bad containers, and overflow" {
    var needed: u32 = 0;

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_arena_bytes(null, 64, &needed));
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_npu_arena_bytes(npu.ra8_npu_model_addk_fake_blob(), npu.ra8_npu_model_addk_fake_bytes(), null),
    );

    const regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = 64 },
    };
    const total = ltBuild(&scratch, &regs);
    ltPutWord(&scratch, @as(u32, npu.ra8_npu_blob_word_magic) * lt_word_bytes, t_bad_magic);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_arena_bytes(&scratch, total, &needed));

    const huge = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .baked = false, .size = lt_huge_size },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = lt_huge_size },
    };
    const t2 = ltBuild(&scratch, &huge);
    try std.testing.expectEqual(err.invalid_size, hal.abi.ra8_npu_arena_bytes(&scratch, t2, &needed));

    var job: npu.Ra8NpuJob = .{};
    var arena = ltArena(@sizeOf(@TypeOf(state_arena)));
    try std.testing.expectEqual(err.invalid_size, hal.abi.ra8_npu_load(&scratch, t2, &arena, &job));
}

test "flash XIP model binding validates OSPI CS0/CS1 windows and blobs" {
    const regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_weights), .baked = true, .size = 16 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_input), .baked = true, .size = 24 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = 24 },
    };
    const len = ltBuildAddkModel(@ptrCast(&xip_flash[64]), &regs, 1, 2, 24, 3);
    const cs0: npu.Ra8NpuFlashWindow = .{
        .mapped_base = &xip_flash,
        .xip_base = npu.ra8_mem_ospi_cs0_base,
        .window_bytes = @sizeOf(@TypeOf(xip_flash)),
    };
    const cs1: npu.Ra8NpuFlashWindow = .{
        .mapped_base = &xip_flash,
        .xip_base = npu.ra8_mem_ospi_cs1_base,
        .window_bytes = @sizeOf(@TypeOf(xip_flash)),
    };
    var e: npu.Ra8NpuModelEntry = .{};

    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_model_from_flash(&cs0, 64, len, &e));
    try std.testing.expectEqual(@intFromPtr(&xip_flash[64]), @intFromPtr(e.blob));
    try std.testing.expectEqual(@as(u32, npu.ra8_mem_ospi_cs0_base) + 64, e.xip_addr);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_model_from_flash(&cs1, 64, len, &e));
    try std.testing.expectEqual(@as(u32, npu.ra8_mem_ospi_cs1_base) + 64, e.xip_addr);

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_model_from_flash(null, 64, len, &e));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_model_from_flash(&cs0, 64, len, null));
    const no_map: npu.Ra8NpuFlashWindow = .{
        .mapped_base = null,
        .xip_base = npu.ra8_mem_ospi_cs0_base,
        .window_bytes = 256,
    };
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_model_from_flash(&no_map, 0, len, &e));
    const bad_base: npu.Ra8NpuFlashWindow = .{
        .mapped_base = &xip_flash,
        .xip_base = @as(u32, npu.ra8_mem_mram_base),
        .window_bytes = 256,
    };
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_model_from_flash(&bad_base, 64, len, &e));
    const zero_win: npu.Ra8NpuFlashWindow = .{
        .mapped_base = &xip_flash,
        .xip_base = npu.ra8_mem_ospi_cs0_base,
        .window_bytes = 0,
    };
    try std.testing.expectEqual(err.invalid_size, hal.abi.ra8_npu_model_from_flash(&zero_win, 0, len, &e));
    const huge_win: npu.Ra8NpuFlashWindow = .{
        .mapped_base = &xip_flash,
        .xip_base = npu.ra8_mem_ospi_cs0_base,
        .window_bytes = @as(u32, npu.ra8_npu_xip_ospi_cs_size) + 1,
    };
    try std.testing.expectEqual(err.out_of_range, hal.abi.ra8_npu_model_from_flash(&huge_win, 64, len, &e));
    try std.testing.expectEqual(
        err.out_of_range,
        hal.abi.ra8_npu_model_from_flash(&cs0, @sizeOf(@TypeOf(xip_flash)) - 16, len, &e),
    );

    xip_flash[64 + len - 1] ^= 0x5A;
    try std.testing.expectEqual(err.checksum_mismatch, hal.abi.ra8_npu_model_from_flash(&cs0, 64, len, &e));
}

test "two external flash models alternate over one shared scratch arena" {
    const det_regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_weights), .baked = true, .size = 16 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_input), .baked = true, .size = 24 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .baked = false, .size = 32 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = 24 },
    };
    const rec_regs = [_]LtRegion{
        .{ .role = @as(u32, npu.ra8_npu_blob_role_weights), .baked = true, .size = 32 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_input), .baked = true, .size = 40 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_scratch), .baked = false, .size = 50 },
        .{ .role = @as(u32, npu.ra8_npu_blob_role_output), .baked = false, .size = 40 },
    };
    const det_off: u32 = 0;
    const rec_off: u32 = 1024;
    const det_len = ltBuildAddkModel(@ptrCast(&xip_flash[det_off]), &det_regs, 1, 3, 24, 5);
    const rec_len = ltBuildAddkModel(@ptrCast(&xip_flash[rec_off]), &rec_regs, 1, 3, 40, 11);

    const cs0: npu.Ra8NpuFlashWindow = .{
        .mapped_base = &xip_flash,
        .xip_base = npu.ra8_mem_ospi_cs0_base,
        .window_bytes = @sizeOf(@TypeOf(xip_flash)),
    };
    var entries: [2]npu.Ra8NpuModelEntry = @splat(.{});
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_model_from_flash(&cs0, det_off, det_len, &entries[0]));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_model_from_flash(&cs0, rec_off, rec_len, &entries[1]));

    const table: npu.Ra8NpuModelTable = .{ .models = &entries, .count = 2 };
    var det_need: u32 = 0;
    var rec_need: u32 = 0;
    var shared_bytes: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_arena_bytes(entries[0].blob, entries[0].blob_bytes, &det_need));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_arena_bytes(entries[1].blob, entries[1].blob_bytes, &rec_need));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_npu_shared_arena_bytes(&table, &shared_bytes));
    try std.testing.expect(rec_need > det_need);
    try std.testing.expectEqual(rec_need, shared_bytes);

    const shared: npu.Ra8NpuArena = .{ .base = &shared_arena, .bytes = shared_bytes };
    try ltPrep();
    try ltRunAndVerifyModel(&table, 0, &shared, 3, 24, 5);
    try ltRunAndVerifyModel(&table, 1, &shared, 3, 40, 11);
    try ltRunAndVerifyModel(&table, 0, &shared, 3, 24, 5);
    try ltRunAndVerifyModel(&table, 1, &shared, 3, 40, 11);

    var job: npu.Ra8NpuJob = .{};
    const too_short: npu.Ra8NpuArena = .{ .base = &shared_arena, .bytes = shared_bytes - 1 };
    const unaligned: npu.Ra8NpuArena = .{ .base = @ptrCast(&shared_arena[1]), .bytes = shared_bytes };
    try std.testing.expectEqual(err.no_mem, hal.abi.ra8_npu_table_load(&table, 1, &too_short, &job));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_table_load(&table, 0, &unaligned, &job));
    try std.testing.expectEqual(err.out_of_range, hal.abi.ra8_npu_table_load(&table, 2, &shared, &job));
}

test "multi-model table planner and loader guard invalid tables" {
    var canary: u32 = 0xCAFEBABE;
    var bad_list = [2]npu.Ra8NpuModelEntry{
        .{
            .blob = npu.ra8_npu_model_addk_fake_blob(),
            .blob_bytes = npu.ra8_npu_model_addk_fake_bytes(),
            .xip_addr = 0,
        },
        .{
            .blob = &scratch,
            .blob_bytes = 8,
            .xip_addr = 0,
        },
    };
    const empty_tbl: npu.Ra8NpuModelTable = .{ .models = &bad_list, .count = 0 };
    const over_tbl: npu.Ra8NpuModelTable = .{ .models = &bad_list, .count = @as(u32, npu.ra8_npu_max_models) + 1 };
    const corrupt_tb: npu.Ra8NpuModelTable = .{ .models = &bad_list, .count = 2 };
    var job: npu.Ra8NpuJob = .{};
    const arena: npu.Ra8NpuArena = .{ .base = &shared_arena, .bytes = @sizeOf(@TypeOf(shared_arena)) };

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_shared_arena_bytes(null, &canary));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_shared_arena_bytes(&empty_tbl, &canary));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_npu_shared_arena_bytes(&over_tbl, &canary));
    try std.testing.expectEqual(err.invalid_size, hal.abi.ra8_npu_shared_arena_bytes(&corrupt_tb, &canary));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), canary);
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_npu_table_load(null, 0, &arena, &job));
}
