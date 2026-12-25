//! Tests for the clean-room RAR5 decompressor, ported from
//! `apps/shared_libs/fw_comic/tests/src/test_rar5.c`.

const std = @import("std");
const c = @import("fw_comic");
const rar5_fix = @import("rar5_enc_fixture.zig").forC(c);

const t_len_code_bits: u32 = 5;
const t_long_run_bits: u32 = 7;
const t_lit_code_bits: u32 = 9;
const t_code_copy_long: u32 = 17;
const t_code_zero_short: u32 = 18;
const t_code_zero_long: u32 = 19;
const t_run_138: u32 = 127;
const t_run_133: u32 = 122;
const t_run_24: u32 = 13;
const t_run_10: u32 = 7;
const t_sym_len_slot0: u32 = 262;

const t_tbl_bd_entries: usize = 20;
const t_tbl_dd_entries: usize = 64;
const t_tbl_rd_entries: usize = 44;

const t_x86_op_call: u8 = 0xE8;
const t_x86_op_jmp: u8 = 0xE9;
const t_x86_insn_len: u32 = 5;
const t_arm_op_bl: u8 = 0xEB;
const t_arm_off_mask: u32 = 0xFFFFFF;
const t_byte_mask: u32 = 0xFF;

const t_src_len: usize = 600;
const t_src_stride: usize = 7;
const t_lit_prefix: usize = 300;
const t_reuse_dist: u32 = 257;
const t_notab_flags: u8 = 0x40;
const t_hdr_csum_seed: u8 = 0x5A;

test "rar5: all-literal round-trip" {
    var source: [t_src_len]u8 = @splat(0);
    for (0..source.len) |i| {
        source[i] = @truncate((i * t_src_stride) + (i >> 2) + 3);
    }
    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_all_literal(&source[0], source.len, &packed_buf[0], packed_buf.len);
    try rar5_fix.decode_and_check(&packed_buf[0], pklen, &source[0], source.len);
}

test "rar5: LZ match / repeat legs" {
    var body_buffer: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var expected: [rar5_fix.k_out_cap]u8 = @splat(0);
    var body: rar5_fix.bitw_t = .{ .buf = &body_buffer[0], .cap = body_buffer.len };
    var elen: usize = 0;
    rar5_fix.enc_tables(&body);
    for (0..t_lit_prefix) |i| {
        rar5_fix.enc_lit(&body, &expected[0], &elen, @truncate(i + 1));
    }
    rar5_fix.enc_match(&body, &expected[0], &elen, 2, 3);
    rar5_fix.enc_match_lenx(&body, &expected[0], &elen, 1, 1);
    rar5_fix.enc_match_distx(&body, &expected[0], &elen, 0, 1);
    rar5_fix.enc_match_lowdist(&body, &expected[0], &elen, 0, t_len_code_bits);
    rar5_fix.enc_match_hilow(&body, &expected[0], &elen, 0, 1, 2);
    rar5_fix.enc_match_big(&body, &expected[0], &elen, 0);
    rar5_fix.enc_repdist(&body, &expected[0], &elen, 1, t_reuse_dist);
    rar5_fix.enc_replast(&body, &expected[0], &elen, 3, t_reuse_dist);

    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_finish(&body, &packed_buf[0]);
    try rar5_fix.decode_and_check(&packed_buf[0], pklen, &expected[0], elen);
}

fn internalOracleDelta(d: []u8, len: u32, chan: u32) void {
    var scratch: [rar5_fix.k_out_cap]u8 = @splat(0);
    @memcpy(scratch[0..len], d[0..len]);
    var dpos: usize = 0;
    for (0..chan) |ch| {
        var prev: u8 = 0;
        var i: usize = ch;
        while (i < len) : (i += chan) {
            prev -%= scratch[dpos];
            dpos += 1;
            d[i] = prev;
        }
    }
}

fn internalOracleX86(d: []u8, len: u32, filepos: u32, e9: bool) void {
    if (len < t_x86_insn_len) return;
    var i: u32 = 0;
    while (i <= (len - t_x86_insn_len)) {
        const op = d[i];
        if ((op == t_x86_op_call) or (e9 and (op == t_x86_op_jmp))) {
            const off = i + 1;
            var v = std.mem.readInt(u32, d[off..][0..4], .little);
            v -%= filepos +% off;
            std.mem.writeInt(u32, d[off..][0..4], v, .little);
            i += t_x86_insn_len;
        } else {
            i += 1;
        }
    }
}

fn internalOracleArm(d: []u8, len: u32, filepos: u32) void {
    if (len < 4) return;
    var i: u32 = 0;
    while (i <= (len - 4)) : (i += 4) {
        if (d[i + 3] == t_arm_op_bl) {
            var v: u32 = @as(u32, d[i]) | (@as(u32, d[i + 1]) << 8) | (@as(u32, d[i + 2]) << 16);
            v = (v -% ((filepos +% i) >> 2)) & t_arm_off_mask;
            d[i] = @truncate(v & t_byte_mask);
            d[i + 1] = @truncate((v >> 8) & t_byte_mask);
            d[i + 2] = @truncate((v >> 16) & t_byte_mask);
        }
    }
}

fn internalRunFilterCase(ftype: u32, chan: u32, raw: []const u8) !void {
    var body_buffer: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var expected: [rar5_fix.k_out_cap]u8 = @splat(0);
    var body: rar5_fix.bitw_t = .{ .buf = &body_buffer[0], .cap = body_buffer.len };
    var elen: usize = 0;
    const len: u32 = @intCast(raw.len);
    rar5_fix.enc_tables(&body);
    rar5_fix.enc_filter(&body, ftype, 0, len, chan);
    for (raw) |byte| {
        rar5_fix.enc_lit(&body, &expected[0], &elen, byte);
    }
    if (ftype == 0) {
        internalOracleDelta(&expected, len, chan);
    } else if (ftype == 1) {
        internalOracleX86(&expected, len, 0, false);
    } else if (ftype == 2) {
        internalOracleX86(&expected, len, 0, true);
    } else {
        internalOracleArm(&expected, len, 0);
    }
    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_finish(&body, &packed_buf[0]);
    try rar5_fix.decode_and_check(&packed_buf[0], pklen, &expected[0], elen);
}

test "rar5: delta / x86 / arm filters" {
    const raw = [32]u8{
        0xE8, 0x10, 0x20, 0x30, 0x40, 0xE9, 0x01, 0x02,
        0x03, 0x04, 0x11, 0x22, 0x33, 0xEB, 0x55, 0x66,
        0x77, 0x88, 0x99, 0xEB, 0xA0, 0xB0, 0xC0, 0xD0,
        0xE0, 0xF0, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC,
    };
    try internalRunFilterCase(0, 3, &raw);
    try internalRunFilterCase(1, 1, &raw);
    try internalRunFilterCase(2, 1, &raw);
    try internalRunFilterCase(3, 1, &raw);
}

fn internalEncTablesRuns(w: *rar5_fix.bitw_t) void {
    for (0..t_tbl_bd_entries) |_| {
        rar5_fix.bw_put(w, t_len_code_bits, 4);
    }
    rar5_fix.bw_put(w, t_lit_code_bits, t_len_code_bits);
    rar5_fix.bw_put(w, t_code_copy_long, t_len_code_bits);
    rar5_fix.bw_put(w, t_run_138, t_long_run_bits);
    rar5_fix.bw_put(w, t_code_copy_long, t_len_code_bits);
    rar5_fix.bw_put(w, t_run_133, t_long_run_bits);
    rar5_fix.bw_put(w, t_code_zero_short, t_len_code_bits);
    rar5_fix.bw_put(w, t_run_10, 3);
    rar5_fix.bw_put(w, t_code_zero_long, t_len_code_bits);
    rar5_fix.bw_put(w, t_run_24, t_long_run_bits);
    for (0..t_tbl_dd_entries) |_| {
        rar5_fix.bw_put(w, 6, t_len_code_bits);
    }
    for (0..16) |_| {
        rar5_fix.bw_put(w, 4, t_len_code_bits);
    }
    for (0..t_tbl_rd_entries) |_| {
        rar5_fix.bw_put(w, 6, t_len_code_bits);
    }
}

test "rar5: length-table run codes" {
    var body_buffer: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var body: rar5_fix.bitw_t = .{ .buf = &body_buffer[0], .cap = body_buffer.len };
    internalEncTablesRuns(&body);
    const pay = [5]u8{ 0x41, 0x42, 0x43, 0x44, 0x45 };
    for (pay) |b| {
        rar5_fix.bw_put(&body, b, t_lit_code_bits);
    }
    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_finish(&body, &packed_buf[0]);
    try rar5_fix.decode_and_check(&packed_buf[0], pklen, &pay[0], pay.len);
}

test "rar5: BD length-list zero run" {
    var body_buffer: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var body: rar5_fix.bitw_t = .{ .buf = &body_buffer[0], .cap = body_buffer.len };
    rar5_fix.enc_tables_bdzero(&body);
    const pay = [6]u8{ 0x30, 0x31, 0x32, 0x33, 0x34, 0x35 };
    for (pay) |b| {
        rar5_fix.bw_put(&body, b, t_lit_code_bits);
    }
    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_finish(&body, &packed_buf[0]);
    try rar5_fix.decode_and_check(&packed_buf[0], pklen, &pay[0], pay.len);
}

test "rar5: malformed / truncated rejects" {
    const src = [8]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_all_literal(&src[0], src.len, &packed_buf[0], packed_buf.len);

    var bad: [rar5_fix.k_pk_cap]u8 = @splat(0);
    @memcpy(bad[0..pklen], packed_buf[0..pklen]);
    bad[2] ^= @as(u8, @truncate(t_byte_mask));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, rar5_fix.decode_status(&bad[0], pklen, src.len));

    try std.testing.expectEqual(c.k_ra8_err_validation_failed, rar5_fix.decode_status(&packed_buf[0], 3, src.len));

    for (1..pklen + 1) |sz| {
        const r = rar5_fix.decode_status(&packed_buf[0], sz, src.len);
        try std.testing.expect((r == c.k_ra8_ok) or (r == c.k_ra8_err_validation_failed));
    }

    var no_tables: [16]u8 = @splat(0);
    no_tables[0] = t_notab_flags;
    no_tables[1] = 0x02;
    no_tables[2] = t_hdr_csum_seed ^ t_notab_flags ^ 0x02;
    no_tables[3] = 0x00;
    no_tables[4] = 0x00;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, rar5_fix.decode_status(&no_tables[0], 5, src.len));

    var body_buffer: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var body: rar5_fix.bitw_t = .{ .buf = &body_buffer[0], .cap = body_buffer.len };
    rar5_fix.enc_tables(&body);
    rar5_fix.bw_put(&body, t_sym_len_slot0, t_lit_code_bits);
    rar5_fix.bw_put(&body, 3, 6);
    var packed_match: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen2 = rar5_fix.enc_finish(&body, &packed_match[0]);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, rar5_fix.decode_status(&packed_match[0], pklen2, 2));
}

test "adversarial: fw_rar5_decompress rejects pack_size exceeding archive size and priv_rar5_get guards n=0" {
    var rar = std.mem.zeroes(c.Ra8Rar);
    rar.version = c.k_ra8_rar_ver_5;
    rar.size = 64;
    var st = std.mem.zeroes(c.Ra8Rar5State);
    var out: [64]u8 = @splat(0);
    var got: usize = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.fw_rar5_decompress(&rar, 8, std.math.maxInt(u64), &out, out.len, 16, &st, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.fw_rar5_decompress(&rar, 60, 16, &out, out.len, 16, &st, &got),
    );
    st.nbits = 64;
    try std.testing.expectEqual(@as(u32, 0), c.priv_rar5_get(&st, 0));
    try std.testing.expectEqual(@as(u32, 0), c.priv_rar5_get(&st, 33));
}
