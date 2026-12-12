//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI acceptance tests for the `ra8_translate_marian_*` exports in
//! `src/marian_abi.zig`, matching the host C contract tests.

const std = @import("std");
const err_mod = @import("err");
const marian_abi = @import("marian_abi");

const tmnt_magic: u32 = 0x544E_4D54;
const tmnt_version: u16 = 1;
const tslt_magic: u32 = 0x544C_5354;
const flag_scale_embed: u16 = 0x02;
const flag_decoder_ssru: u16 = 0x08;
const flag_zero_bos: u16 = 0x10;
const open_meta_only: u8 = 0x00;
const open_verify_payload: u8 = 0x01;
const dtype_none: u8 = 0;
const dtype_f32: u8 = 1;
const dtype_i8: u8 = 2;
const nmt_ja_en: u8 = 1;
const nmt_ko_en: u8 = 2;
const batch_flag_use_shortlist: u16 = 0x01;
const batch_flag_beam_search: u16 = 0x02;
const header_bytes: usize = 84;
const tensor_desc_bytes: usize = 24;

fn wrU16(buf: []u8, off: usize, v: u16) void {
    std.mem.writeInt(u16, buf[off..][0..2], v, .little);
}

fn wrU32(buf: []u8, off: usize, v: u32) void {
    std.mem.writeInt(u32, buf[off..][0..4], v, .little);
}

fn wrF32(buf: []u8, off: usize, v: f32) void {
    wrU32(buf, off, @bitCast(v));
}

const TensorSpec = struct {
    dtype: u8 = dtype_none,
    rows: u32 = 0,
    cols: u32 = 0,
    scale: f32 = 1.0,
    zp: i8 = 0,
    fill_i8: i8 = 0,
    fill_f32: f32 = 0.0,
};

fn buildTestTmnt(out: []u8, force_tok: usize) usize {
    const k_vocab: u32 = 8;
    const k_d: u32 = 4;
    const k_ffn: u32 = 8;
    const k_max_seq: u32 = 8;
    const k_slots: usize = 8 + 16 + 26;
    const k_weights_at: usize = (header_bytes + k_slots * tensor_desc_bytes + 3) & ~@as(usize, 3);

    var specs: [k_slots]TensorSpec = [_]TensorSpec{.{}} ** k_slots;
    specs[0] = .{ .dtype = dtype_i8, .rows = k_vocab, .cols = k_d, .scale = 0.05, .fill_i8 = 20 };
    specs[2] = .{ .dtype = dtype_i8, .rows = k_vocab, .cols = k_d, .scale = 0.05, .fill_i8 = 1 };
    specs[3] = .{ .dtype = dtype_f32, .rows = k_vocab, .cols = 1, .scale = 1.0, .fill_f32 = -5.0 };

    for (0..4) |p| {
        specs[8 + p * 2] = .{ .dtype = dtype_i8, .rows = k_d, .cols = k_d, .scale = 0.02, .fill_i8 = 6 };
    }
    specs[16] = .{ .dtype = dtype_f32, .rows = k_d, .cols = 1, .scale = 1.0, .fill_f32 = 1.0 };
    specs[17] = .{ .dtype = dtype_f32, .rows = k_d, .cols = 1, .scale = 1.0, .fill_f32 = 0.0 };
    specs[18] = .{ .dtype = dtype_i8, .rows = k_ffn, .cols = k_d, .scale = 0.02, .fill_i8 = 5 };
    specs[20] = .{ .dtype = dtype_i8, .rows = k_d, .cols = k_ffn, .scale = 0.02, .fill_i8 = 4 };
    specs[22] = specs[16];
    specs[23] = specs[17];

    for (0..2) |blk| {
        const b = 24 + blk * 10;
        for (0..4) |p| {
            specs[b + p * 2] = .{ .dtype = dtype_i8, .rows = k_d, .cols = k_d, .scale = 0.02, .fill_i8 = 7 };
        }
        specs[b + 8] = specs[16];
        specs[b + 9] = specs[17];
    }
    specs[44] = specs[18];
    specs[46] = specs[20];
    specs[48] = specs[16];
    specs[49] = specs[17];

    @memset(out, 0);
    var cursor: usize = k_weights_at;
    for (0..k_slots) |s| {
        const doff = header_bytes + s * tensor_desc_bytes;
        if (specs[s].dtype == dtype_none) {
            wrF32(out, doff + 16, 1.0);
            continue;
        }
        cursor = (cursor + 3) & ~@as(usize, 3);
        const elems = @as(usize, specs[s].rows) * @as(usize, specs[s].cols);
        const bytes: u32 = @intCast(elems * @as(usize, if (specs[s].dtype == dtype_i8) 1 else 4));
        if (specs[s].dtype == dtype_i8) {
            for (0..elems) |k| {
                const v: i8 = specs[s].fill_i8 + @as(i8, @intCast((k * 5) % 13)) - 6;
                out[cursor + k] = @bitCast(v);
            }
        } else {
            for (0..elems) |k| {
                const fv: f32 = if (s == 3 and k == force_tok) 20.0 else specs[s].fill_f32;
                wrF32(out, cursor + k * 4, fv);
            }
        }
        wrU32(out, doff + 0, @intCast(cursor));
        wrU32(out, doff + 4, bytes);
        wrU32(out, doff + 8, specs[s].rows);
        wrU32(out, doff + 12, specs[s].cols);
        wrF32(out, doff + 16, specs[s].scale);
        out[doff + 20] = specs[s].dtype;
        out[doff + 21] = @bitCast(specs[s].zp);
        cursor += bytes;
    }

    const total_bytes = (cursor + 3) & ~@as(usize, 3);
    const dir_end = header_bytes + k_slots * tensor_desc_bytes;
    const weights_bytes = total_bytes - k_weights_at;
    wrU32(out, 0, tmnt_magic);
    wrU16(out, 4, tmnt_version);
    wrU16(out, 6, flag_scale_embed);
    wrU32(out, 8, @intCast(total_bytes));
    out[20] = nmt_ja_en;
    out[21] = 2;
    out[22] = 1;
    out[23] = 1;
    wrU16(out, 24, @intCast(k_d));
    wrU16(out, 26, @intCast(k_ffn));
    wrU16(out, 28, @intCast(k_max_seq));
    wrU32(out, 32, k_vocab);
    wrU32(out, 36, 0);
    wrU32(out, 40, 1);
    wrU32(out, 44, 2);
    wrU32(out, 48, 3);
    wrF32(out, 52, 1e-5);
    wrU32(out, 72, k_slots);
    wrU32(out, 76, @intCast(k_weights_at));
    wrU32(out, 80, @intCast(weights_bytes));
    wrU32(out, 16, std.hash.Crc32.hash(out[k_weights_at..total_bytes]));
    wrU32(out, 12, std.hash.Crc32.hash(out[0..dir_end]));
    return total_bytes;
}

fn attachTestShortlist(buf: []u8, base_len: usize, force_tok: u32) usize {
    const k_vocab: usize = 8;
    const k_slots: usize = 8 + 16 + 26;
    const k_weights_at: usize = (header_bytes + k_slots * tensor_desc_bytes + 3) & ~@as(usize, 3);
    const k_dir_end: usize = header_bytes + k_slots * tensor_desc_bytes;
    const sl_off = base_len;
    const sl_bytes: usize = 16 + (k_vocab + 1) * 4 + 4;
    std.debug.assert(sl_off + sl_bytes <= buf.len);

    wrU32(buf, sl_off + 0, tslt_magic);
    wrU16(buf, sl_off + 4, 1);
    wrU16(buf, sl_off + 6, 3);
    wrU32(buf, sl_off + 8, k_vocab);
    wrU32(buf, sl_off + 12, 1);
    for (0..=k_vocab) |r| {
        wrU32(buf, sl_off + 16 + r * 4, if (r <= 4) 0 else 1);
    }
    wrU32(buf, sl_off + 16 + (k_vocab + 1) * 4, force_tok);

    const new_len = sl_off + sl_bytes;
    wrU32(buf, 8, @intCast(new_len));
    wrU32(buf, 64, @intCast(sl_off));
    wrU32(buf, 68, @intCast(sl_bytes));
    wrU32(buf, 16, std.hash.Crc32.hash(buf[k_weights_at..new_len]));
    wrU32(buf, 12, 0);
    wrU32(buf, 12, std.hash.Crc32.hash(buf[0..k_dir_end]));
    return new_len;
}

fn buildSsruTmnt(out: []u8, first_k: u16, force_tok: usize) usize {
    const k_vocab: u32 = 10;
    const k_d: u32 = 4;
    const k_ffn: u32 = 8;
    const k_max_seq: u32 = 8;
    const k_slots: usize = 8 + 16 + 21;
    const k_weights_at: usize = (header_bytes + k_slots * tensor_desc_bytes + 3) & ~@as(usize, 3);

    var specs: [k_slots]TensorSpec = [_]TensorSpec{.{}} ** k_slots;
    specs[0] = .{ .dtype = dtype_i8, .rows = k_vocab, .cols = k_d, .scale = 0.05, .fill_i8 = 20 };
    specs[2] = .{ .dtype = dtype_i8, .rows = k_vocab, .cols = k_d, .scale = 0.05, .fill_i8 = 1 };
    specs[3] = .{ .dtype = dtype_f32, .rows = k_vocab, .cols = 1, .scale = 1.0, .fill_f32 = -5.0 };

    for (0..4) |p| {
        specs[8 + p * 2] = .{ .dtype = dtype_i8, .rows = k_d, .cols = k_d, .scale = 0.02, .fill_i8 = 6 };
    }
    specs[16] = .{ .dtype = dtype_f32, .rows = k_d, .cols = 1, .scale = 1.0, .fill_f32 = 1.0 };
    specs[17] = .{ .dtype = dtype_f32, .rows = k_d, .cols = 1, .scale = 1.0, .fill_f32 = 0.0 };
    specs[18] = .{ .dtype = dtype_i8, .rows = k_ffn, .cols = k_d, .scale = 0.02, .fill_i8 = 5 };
    specs[20] = .{ .dtype = dtype_i8, .rows = k_d, .cols = k_ffn, .scale = 0.02, .fill_i8 = 4 };
    specs[22] = specs[16];
    specs[23] = specs[17];

    // SSRU decoder block (slots 24..28) + cross attention (29..38) + ffn (39..44).
    specs[24] = .{ .dtype = dtype_i8, .rows = k_d * 2, .cols = k_d, .scale = 0.02, .fill_i8 = 7 };
    specs[26] = .{ .dtype = dtype_i8, .rows = k_d, .cols = k_d, .scale = 0.02, .fill_i8 = 7 };
    specs[27] = specs[16];
    specs[28] = specs[17];
    for (0..4) |p| {
        specs[29 + p * 2] = .{ .dtype = dtype_i8, .rows = k_d, .cols = k_d, .scale = 0.02, .fill_i8 = 7 };
    }
    specs[37] = specs[16];
    specs[38] = specs[17];
    specs[39] = specs[18];
    specs[41] = specs[20];
    specs[43] = specs[16];
    specs[44] = specs[17];

    @memset(out, 0);
    var cursor: usize = k_weights_at;
    for (0..k_slots) |s| {
        const doff = header_bytes + s * tensor_desc_bytes;
        if (specs[s].dtype == dtype_none) {
            wrF32(out, doff + 16, 1.0);
            continue;
        }
        cursor = (cursor + 3) & ~@as(usize, 3);
        const elems = @as(usize, specs[s].rows) * @as(usize, specs[s].cols);
        const bytes: u32 = @intCast(elems * @as(usize, if (specs[s].dtype == dtype_i8) 1 else 4));
        if (specs[s].dtype == dtype_i8) {
            for (0..elems) |k| {
                const v: i8 = specs[s].fill_i8 + @as(i8, @intCast((k * 5) % 13)) - 6;
                out[cursor + k] = @bitCast(v);
            }
        } else {
            for (0..elems) |k| {
                const fv: f32 = if (s == 3 and k == force_tok) 20.0 else specs[s].fill_f32;
                wrF32(out, cursor + k * 4, fv);
            }
        }
        wrU32(out, doff + 0, @intCast(cursor));
        wrU32(out, doff + 4, bytes);
        wrU32(out, doff + 8, specs[s].rows);
        wrU32(out, doff + 12, specs[s].cols);
        wrF32(out, doff + 16, specs[s].scale);
        out[doff + 20] = specs[s].dtype;
        out[doff + 21] = @bitCast(specs[s].zp);
        cursor += bytes;
    }

    const weights_end = (cursor + 3) & ~@as(usize, 3);
    const sl_bytes: usize = 16 + (k_vocab + 1) * 4;
    wrU32(out, weights_end + 0, tslt_magic);
    wrU16(out, weights_end + 4, 1);
    wrU16(out, weights_end + 6, first_k);
    wrU32(out, weights_end + 8, k_vocab);

    const total_bytes = weights_end + sl_bytes;
    const dir_end = header_bytes + k_slots * tensor_desc_bytes;
    wrU32(out, 0, tmnt_magic);
    wrU16(out, 4, tmnt_version);
    wrU16(out, 6, flag_scale_embed | flag_decoder_ssru | flag_zero_bos);
    wrU32(out, 8, @intCast(total_bytes));
    out[20] = nmt_ko_en;
    out[21] = 2;
    out[22] = 1;
    out[23] = 1;
    wrU16(out, 24, @intCast(k_d));
    wrU16(out, 26, @intCast(k_ffn));
    wrU16(out, 28, @intCast(k_max_seq));
    wrU32(out, 32, k_vocab);
    wrU32(out, 36, 1);
    wrF32(out, 52, 1e-6);
    wrU32(out, 64, @intCast(weights_end));
    wrU32(out, 68, @intCast(sl_bytes));
    wrU32(out, 72, k_slots);
    wrU32(out, 76, @intCast(k_weights_at));
    wrU32(out, 80, @intCast(weights_end - k_weights_at));
    wrU32(out, 16, std.hash.Crc32.hash(out[k_weights_at..total_bytes]));
    wrU32(out, 12, std.hash.Crc32.hash(out[0..dir_end]));
    return total_bytes;
}

test "C ABI marian_open enforces null guards, bad flags, and payload CRC check" {
    var buf: [4096]u8 = @splat(0);
    const len = buildTestTmnt(&buf, 5);

    var hdr: marian_abi.MarianHeader = std.mem.zeroes(marian_abi.MarianHeader);
    hdr.vocab_size = 777;
    try std.testing.expectEqual(err_mod.k_ra8_err_null_ptr, marian_abi.ra8_translate_marian_open(null, len, open_meta_only, &hdr));
    try std.testing.expectEqual(err_mod.k_ra8_err_null_ptr, marian_abi.ra8_translate_marian_open(&buf, len, open_meta_only, null));
    try std.testing.expectEqual(err_mod.k_ra8_err_invalid_arg, marian_abi.ra8_translate_marian_open(&buf, len, 0x80, &hdr));
    try std.testing.expectEqual(@as(u32, 777), hdr.vocab_size);

    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_open(&buf, len, open_verify_payload, &hdr));
    try std.testing.expectEqual(@as(u32, 8), hdr.vocab_size);
    try std.testing.expectEqual(@as(u32, 2), hdr.eos_id);
    try std.testing.expectEqual(nmt_ja_en, hdr.nmt_model);

    buf[len - 3] ^= 0x11;
    hdr.vocab_size = 999;
    try std.testing.expectEqual(err_mod.k_ra8_err_crc_mismatch, marian_abi.ra8_translate_marian_open(&buf, len, open_verify_payload, &hdr));
    try std.testing.expectEqual(@as(u32, 999), hdr.vocab_size);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_open(&buf, len, open_meta_only, &hdr));
}

test "C ABI marian step_logits and greedy_decode match and preserve sentinel on error" {
    var buf: [4096]u8 = @splat(0);
    const len = buildTestTmnt(&buf, 5);

    var work_bytes: usize = 0;
    try std.testing.expectEqual(err_mod.k_ra8_err_null_ptr, marian_abi.ra8_translate_marian_work_bytes(&buf, len, 4, 4, null));
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_work_bytes(&buf, len, 4, 4, &work_bytes));
    try std.testing.expect(work_bytes > 0 and work_bytes <= 8192);

    var work: [8192]u8 = @splat(0);
    const src = [_]u32{ 4, 5, 6 };
    const prefix = [_]u32{1};
    var logits: [8]f32 = @splat(0);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_step_logits(&buf, len, &src, src.len, &prefix, prefix.len, &work, work_bytes, &logits, logits.len));
    var best0: usize = 0;
    for (1..8) |i| {
        if (logits[i] > logits[best0]) best0 = i;
    }
    try std.testing.expectEqual(@as(usize, 5), best0);

    var out_ids = [_]u32{ 99, 99, 99, 99 };
    var stats: marian_abi.MarianStats = std.mem.zeroes(marian_abi.MarianStats);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_greedy_decode(&buf, len, &src, src.len, 3, &work, work_bytes, &out_ids, out_ids.len, &stats));
    try std.testing.expectEqual(@as(u32, 3), stats.generated_tokens);
    try std.testing.expectEqual(@as(u8, 0), stats.stopped_on_eos);
    try std.testing.expectEqual(@as(u32, 5), out_ids[0]);

    var eos_buf: [4096]u8 = @splat(0);
    const eos_len = buildTestTmnt(&eos_buf, 2);
    var eos_out: [4]u32 = @splat(0);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_greedy_decode(&eos_buf, eos_len, &src, src.len, 4, &work, work_bytes, &eos_out, eos_out.len, &stats));
    try std.testing.expectEqual(@as(u32, 2), eos_out[0]);
    try std.testing.expectEqual(@as(u32, 1), stats.generated_tokens);
    try std.testing.expectEqual(@as(u8, 1), stats.stopped_on_eos);

    const bad_src = [_]u32{ 1, 25 };
    out_ids[0] = 1234;
    stats.generated_tokens = 88;
    try std.testing.expectEqual(err_mod.k_ra8_err_range_check_failed, marian_abi.ra8_translate_marian_greedy_decode(&buf, len, &bad_src, bad_src.len, 4, &work, work_bytes, &out_ids, out_ids.len, &stats));
    try std.testing.expectEqual(@as(u32, 1234), out_ids[0]);
    try std.testing.expectEqual(@as(u32, 88), stats.generated_tokens);
}

test "C ABI marian_batch_decode shortlist reduces bytes and matches greedy decode" {
    var buf: [4096]u8 = @splat(0);
    const base_len = buildTestTmnt(&buf, 5);
    const len_sl = attachTestShortlist(&buf, base_len, 5);

    const src_pool = [_]u32{ 4, 6, 7, 4, 5, 6, 7 };
    const cfg_full: marian_abi.MarianBatchCfg = .{ .max_src_len = 3, .max_tgt_len = 3, .flags = 0, .batch_size = 2, .beam_width = 1, .reserved = .{ 0, 0, 0, 0 } };
    const cfg_sl: marian_abi.MarianBatchCfg = .{ .max_src_len = 3, .max_tgt_len = 3, .flags = batch_flag_use_shortlist, .batch_size = 2, .beam_width = 1, .reserved = .{ 0, 0, 0, 0 } };

    var wb_full: usize = 0;
    var wb_sl: usize = 0;
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_batch_work_bytes(&buf, len_sl, &cfg_full, &wb_full));
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_batch_work_bytes(&buf, len_sl, &cfg_sl, &wb_sl));

    var work: [32768]u8 = @splat(0);
    try std.testing.expect(wb_full <= work.len and wb_sl <= work.len);

    var jobs_full = [_]marian_abi.MarianBatchJob{
        .{ .src_off = 0, .src_len = 3, .tgt_off = 0, .tgt_cap = 2, .out_len = 0, .stopped_on_eos = 0, .completed = 0, .reserved = .{ 0, 0 } },
        .{ .src_off = 3, .src_len = 2, .tgt_off = 3, .tgt_cap = 3, .out_len = 0, .stopped_on_eos = 0, .completed = 0, .reserved = .{ 0, 0 } },
        .{ .src_off = 5, .src_len = 2, .tgt_off = 6, .tgt_cap = 3, .out_len = 0, .stopped_on_eos = 0, .completed = 0, .reserved = .{ 0, 0 } },
    };
    var jobs_sl = jobs_full;
    var tgt_full: [9]u32 = @splat(0);
    var tgt_sl: [9]u32 = @splat(0);
    var steps_full: [9]u64 = @splat(0);
    var steps_sl: [9]u64 = @splat(0);
    var st_full: marian_abi.MarianBatchStats = std.mem.zeroes(marian_abi.MarianBatchStats);
    var st_sl: marian_abi.MarianBatchStats = std.mem.zeroes(marian_abi.MarianBatchStats);

    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_batch_decode(&buf, len_sl, &cfg_full, &src_pool, src_pool.len, &jobs_full, jobs_full.len, &work, wb_full, &tgt_full, tgt_full.len, &steps_full, steps_full.len, &st_full));
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_batch_decode(&buf, len_sl, &cfg_sl, &src_pool, src_pool.len, &jobs_sl, jobs_sl.len, &work, wb_sl, &tgt_sl, tgt_sl.len, &steps_sl, steps_sl.len, &st_sl));

    try std.testing.expectEqual(@as(u32, 3), st_sl.completed_jobs);
    try std.testing.expect(st_sl.decoder_steps >= 3);
    try std.testing.expect(steps_sl[0] > 0 and steps_sl[0] < steps_full[0]);
    try std.testing.expect(st_sl.total_weight_bytes_read < st_full.total_weight_bytes_read);

    var ref_out: [3]u32 = @splat(0);
    var ref_st: marian_abi.MarianStats = std.mem.zeroes(marian_abi.MarianStats);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_greedy_decode(&buf, len_sl, src_pool[3..].ptr, 2, 3, &work, work.len, &ref_out, ref_out.len, &ref_st));
    try std.testing.expectEqual(ref_st.generated_tokens, jobs_full[1].out_len);
    try std.testing.expectEqual(jobs_full[1].out_len, jobs_sl[1].out_len);
    for (0..ref_st.generated_tokens) |i| {
        try std.testing.expectEqual(ref_out[i], tgt_full[3 + i]);
        try std.testing.expectEqual(ref_out[i], tgt_sl[3 + i]);
    }
}

test "C ABI marian_batch_decode beam search and SSRU zero_bos work and guard errors" {
    var buf: [4096]u8 = @splat(0);
    const base_len = buildTestTmnt(&buf, 2);
    const len_sl = attachTestShortlist(&buf, base_len, 5);

    const src_pool = [_]u32{ 4, 6, 4, 7 };
    const cfg_beam: marian_abi.MarianBatchCfg = .{ .max_src_len = 2, .max_tgt_len = 3, .flags = batch_flag_beam_search | batch_flag_use_shortlist, .batch_size = 2, .beam_width = 2, .reserved = .{ 0, 0, 0, 0 } };
    var wb: usize = 0;
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_batch_work_bytes(&buf, len_sl, &cfg_beam, &wb));
    var work: [65536]u8 = @splat(0);
    try std.testing.expect(wb <= work.len);

    var jobs = [_]marian_abi.MarianBatchJob{
        .{ .src_off = 0, .src_len = 2, .tgt_off = 0, .tgt_cap = 3, .out_len = 0, .stopped_on_eos = 0, .completed = 0, .reserved = .{ 0, 0 } },
        .{ .src_off = 2, .src_len = 2, .tgt_off = 3, .tgt_cap = 3, .out_len = 0, .stopped_on_eos = 0, .completed = 0, .reserved = .{ 0, 0 } },
    };
    var tgt: [6]u32 = @splat(0);
    var stats: marian_abi.MarianBatchStats = std.mem.zeroes(marian_abi.MarianBatchStats);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_batch_decode(&buf, len_sl, &cfg_beam, &src_pool, src_pool.len, &jobs, jobs.len, &work, wb, &tgt, tgt.len, null, 0, &stats));
    try std.testing.expectEqual(@as(u32, 2), stats.completed_jobs);
    try std.testing.expectEqual(@as(u8, 1), jobs[0].stopped_on_eos);
    try std.testing.expectEqual(@as(u32, 2), tgt[0]);

    tgt[0] = 7777;
    stats.completed_jobs = 99;
    try std.testing.expectEqual(err_mod.k_ra8_err_null_ptr, marian_abi.ra8_translate_marian_batch_decode(null, len_sl, &cfg_beam, &src_pool, src_pool.len, &jobs, jobs.len, &work, wb, &tgt, tgt.len, null, 0, &stats));
    try std.testing.expectEqual(@as(u32, 7777), tgt[0]);
    try std.testing.expectEqual(@as(u32, 99), stats.completed_jobs);

    var bad_beam = cfg_beam;
    bad_beam.beam_width = 6;
    try std.testing.expectEqual(err_mod.k_ra8_err_range_check_failed, marian_abi.ra8_translate_marian_batch_work_bytes(&buf, len_sl, &bad_beam, &wb));

    var sbuf: [4096]u8 = @splat(0);
    const slen = buildSsruTmnt(&sbuf, 6, 8);
    var hdr: marian_abi.MarianHeader = std.mem.zeroes(marian_abi.MarianHeader);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_open(&sbuf, slen, open_verify_payload, &hdr));
    try std.testing.expectEqual(flag_scale_embed | flag_decoder_ssru | flag_zero_bos, hdr.model_flags);

    var swb: usize = 0;
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_work_bytes(&sbuf, slen, 3, 3, &swb));
    const ssrc = [_]u32{ 4, 7, 0 };
    var sout: [3]u32 = @splat(0);
    var sstats: marian_abi.MarianStats = std.mem.zeroes(marian_abi.MarianStats);
    try std.testing.expectEqual(err_mod.k_ra8_ok, marian_abi.ra8_translate_marian_greedy_decode(&sbuf, slen, &ssrc, ssrc.len, 3, &work, swb, &sout, sout.len, &sstats));
    try std.testing.expectEqual(@as(u32, 3), sstats.generated_tokens);
    try std.testing.expectEqual(@as(u32, 6), sout[0]);
}
