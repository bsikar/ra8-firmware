//! MC/DC vector tests for the promoted ra8_rar5 decode helpers, ported from
//! `apps/shared_libs/comic/tests/src/test_rar5_mcdc.c`.

const std = @import("std");
const c = @import("c");
const rar5_fix = @import("rar5_enc_fixture.zig").forC(c);

const rar5_mcdc_fill_ones: u8 = 0xFF;
const t_byte_mask: u8 = 0xFF;
const t_hdr_csum_seed: u8 = 0x5A;

const t_lit_code_bits: u32 = 9;
const t_blk1_b0: u32 = 0x41;
const t_blk1_b1: u32 = 0x42;
const t_blk1_b2: u32 = 0x43;
const t_blk2_b0: u32 = 0x44;
const t_blk2_b1: u32 = 0x45;
const t_blk2_b2: u32 = 0x46;
const t_tbl_len_short: u8 = 5;
const t_tbl_len_long: u8 = 7;
const t_tbl_slot_last: usize = 427;

const t_out_cap: usize = 64;
const t_small_cap: usize = 20;
const t_delta_cap: usize = 700;
const t_delta_len: u32 = 600;

fn internalEncBlock(body: *const rar5_fix.bitw_t, pk: []u8, has_tables: bool, is_last: bool) usize {
    const bsz = rar5_fix.bw_bytes(body);
    const bits = rar5_fix.bw_lastbits(body);
    const bcnt: u32 = if (bsz < 256) 1 else 2;
    const flags: u8 = @truncate(
        (@as(u32, if (has_tables) 0x80 else 0)) |
            (@as(u32, if (is_last) 0x40 else 0)) |
            ((bcnt - 1) << 3) |
            (bits - 1),
    );
    var p: usize = 0;
    pk[p] = flags;
    p += 1;
    pk[p] = @truncate(bsz & t_byte_mask);
    p += 1;
    if (bcnt == 2) {
        pk[p] = @truncate((bsz >> 8) & t_byte_mask);
        p += 1;
    }
    var chk: u8 = t_hdr_csum_seed ^ flags ^ @as(u8, @truncate(bsz & t_byte_mask));
    if (bcnt == 2) {
        chk ^= @as(u8, @truncate((bsz >> 8) & t_byte_mask));
    }
    pk[p] = chk;
    p += 1;
    @memcpy(pk[p..][0..bsz], body.buf[0..bsz]);
    return p + bsz;
}

var s_bind_buf: [16]u8 = @splat(0);
var s_bind_src: rar5_fix.buf_src_t = .{};
var s_bind_rar: c.ra8_rar_t = .{};

fn internalBindBits(bytes: []const u8) void {
    @memcpy(s_bind_buf[0..bytes.len], bytes);
    s_bind_src.data = &s_bind_buf[0];
    s_bind_src.len = bytes.len;
    s_bind_rar.read = rar5_fix.buf_read;
    s_bind_rar.ctx = &s_bind_src;
    s_bind_rar.size = bytes.len;
    s_bind_rar.first_off = 0;
    s_bind_rar.version = c.k_ra8_rar_ver_5;
    rar5_fix.s_state = .{};
    rar5_fix.s_state.rar = &s_bind_rar;
    rar5_fix.s_state.base = 0;
    rar5_fix.s_state.packlen = bytes.len;
}

test "rar5: priv_rar5_copy_match MC/DC" {
    var output: [t_out_cap]u8 = @splat(0);
    for (0..output.len) |i| {
        output[i] = @truncate(i + 1);
    }

    var pos: usize = t_tbl_len_short;
    try std.testing.expect(c.priv_rar5_copy_match(&output[0], &pos, 100, 3, 2));
    try std.testing.expectEqual(@as(usize, 8), pos);

    pos = t_tbl_len_short;
    try std.testing.expect(!c.priv_rar5_copy_match(&output[0], &pos, 100, 3, 0));
    try std.testing.expectEqual(@as(usize, 5), pos);

    pos = t_tbl_len_short;
    try std.testing.expect(!c.priv_rar5_copy_match(&output[0], &pos, 100, 3, 100));
    try std.testing.expectEqual(@as(usize, 5), pos);

    pos = t_tbl_len_short;
    try std.testing.expect(c.priv_rar5_copy_match(&output[0], &pos, 100, 3, 2));
    try std.testing.expectEqual(@as(usize, 8), pos);

    pos = t_tbl_len_short;
    try std.testing.expect(c.priv_rar5_copy_match(&output[0], &pos, 6, 10, 2));
    try std.testing.expectEqual(@as(usize, 6), pos);
}

test "rar5: priv_rar5_filter_delta MC/DC" {
    rar5_fix.s_state = .{};
    var delta: [t_delta_cap]u8 = @splat(0);
    for (0..delta.len) |i| {
        delta[i] = @truncate(i & t_byte_mask);
    }
    c.priv_rar5_filter_delta(&rar5_fix.s_state, &delta[0], 32, 2);
    var changed = false;
    for (0..32) |i| {
        if (delta[i] != @as(u8, @truncate(i & t_byte_mask))) {
            changed = true;
        }
    }
    try std.testing.expect(changed);

    for (0..delta.len) |i| {
        delta[i] = @truncate(i & t_byte_mask);
    }
    c.priv_rar5_filter_delta(&rar5_fix.s_state, &delta[0], t_delta_len, 2);
    try std.testing.expectEqual(@as(u8, 0x57), delta[599]);
    try std.testing.expectEqual(@as(u8, 0x2C), delta[300]);

    c.priv_rar5_filter_delta(&rar5_fix.s_state, &delta[0], 32, 0);
    try std.testing.expectEqual(@as(u8, 0x0A), delta[10]);
}

test "rar5: priv_rar5_fill_zeros MC/DC" {
    var buffer: [t_small_cap]u8 = @splat(rar5_mcdc_fill_ones);
    try std.testing.expectEqual(@as(u32, 3), c.priv_rar5_fill_zeros(&buffer[0], 0, 3, 20));
    try std.testing.expectEqual(@as(u8, 0), buffer[0]);
    try std.testing.expectEqual(@as(u8, 0), buffer[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), buffer[3]);

    try std.testing.expectEqual(@as(u32, 20), c.priv_rar5_fill_zeros(&buffer[0], 18, 5, 20));
    try std.testing.expectEqual(@as(u8, 0), buffer[18]);
    try std.testing.expectEqual(@as(u8, 0), buffer[19]);
}

test "rar5: priv_rar5_apply_run MC/DC" {
    var table: [c.k_ra8_rar5_huff_total]u8 = @splat(0);
    const idle_bits = [1]u8{0};
    var idx: u32 = 0;

    internalBindBits(&idle_bits);
    idx = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        c.priv_rar5_apply_run(&rar5_fix.s_state, &table[0], &idx, 16),
    );

    internalBindBits(&idle_bits);
    table[0] = t_tbl_len_long;
    idx = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_rar5_apply_run(&rar5_fix.s_state, &table[0], &idx, 16));
    try std.testing.expectEqual(@as(u32, 4), idx);
    try std.testing.expectEqual(@as(u8, 7), table[3]);

    internalBindBits(&idle_bits);
    idx = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_rar5_apply_run(&rar5_fix.s_state, &table[0], &idx, 18));
    try std.testing.expectEqual(@as(u32, 3), idx);
    try std.testing.expectEqual(@as(u8, 0), table[0]);

    internalBindBits(&idle_bits);
    table[0] = 6;
    idx = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_rar5_apply_run(&rar5_fix.s_state, &table[0], &idx, 17));
    try std.testing.expectEqual(@as(u32, 12), idx);

    internalBindBits(&idle_bits);
    idx = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_rar5_apply_run(&rar5_fix.s_state, &table[0], &idx, 19));
    try std.testing.expectEqual(@as(u32, 11), idx);

    internalBindBits(&idle_bits);
    table[t_tbl_slot_last] = t_tbl_len_short;
    idx = c.k_ra8_rar5_huff_total - 2;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_rar5_apply_run(&rar5_fix.s_state, &table[0], &idx, 16));
    try std.testing.expectEqual(@as(u32, c.k_ra8_rar5_huff_total), idx);
    try std.testing.expectEqual(@as(u8, 5), table[c.k_ra8_rar5_huff_total - 1]);
}

test "rar5: multi-block + truncated-last stream" {
    var block1_buffer: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var b1: rar5_fix.bitw_t = .{ .buf = &block1_buffer[0], .cap = block1_buffer.len };
    rar5_fix.enc_tables(&b1);
    rar5_fix.bw_put(&b1, t_blk1_b0, t_lit_code_bits);
    rar5_fix.bw_put(&b1, t_blk1_b1, t_lit_code_bits);
    rar5_fix.bw_put(&b1, t_blk1_b2, t_lit_code_bits);

    var block2_buffer: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var b2: rar5_fix.bitw_t = .{ .buf = &block2_buffer[0], .cap = block2_buffer.len };
    rar5_fix.bw_put(&b2, t_blk2_b0, t_lit_code_bits);
    rar5_fix.bw_put(&b2, t_blk2_b1, t_lit_code_bits);
    rar5_fix.bw_put(&b2, t_blk2_b2, t_lit_code_bits);

    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    var p = internalEncBlock(&b1, &packed_buf, true, false);
    p += internalEncBlock(&b2, packed_buf[p..], false, true);
    const exp = [6]u8{ 0x41, 0x42, 0x43, 0x44, 0x45, 0x46 };
    try rar5_fix.decode_and_check(&packed_buf[0], p, &exp[0], exp.len);

    const k_src = [4]u8{ 1, 2, 3, 4 };
    var short_packed: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const spklen = rar5_fix.enc_all_literal(&k_src[0], k_src.len, &short_packed[0], short_packed.len);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        rar5_fix.decode_status(&short_packed[0], spklen, k_src.len + 2),
    );
}

test "rar5: entry-point guards" {
    const k_src = [4]u8{ 9, 8, 7, 6 };
    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_all_literal(&k_src[0], k_src.len, &packed_buf[0], packed_buf.len);

    var src: rar5_fix.buf_src_t = .{ .data = &packed_buf[0], .len = pklen };
    const rar: c.ra8_rar_t = .{
        .read = rar5_fix.buf_read,
        .ctx = &src,
        .size = pklen,
        .version = c.k_ra8_rar_ver_5,
    };
    var output: [rar5_fix.k_out_cap]u8 = @splat(0);
    var got: usize = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rar5_decompress(null, 0, pklen, &output[0], output.len, 4, &rar5_fix.s_state, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rar5_decompress(&rar, 0, pklen, null, output.len, 4, &rar5_fix.s_state, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rar5_decompress(&rar, 0, pklen, &output[0], output.len, 4, null, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rar5_decompress(&rar, 0, pklen, &output[0], output.len, 4, &rar5_fix.s_state, null),
    );

    var r4 = rar;
    r4.version = c.k_ra8_rar_ver_4;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_rar5_decompress(&r4, 0, pklen, &output[0], output.len, 4, &rar5_fix.s_state, &got),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_rar5_decompress(&rar, 0, pklen, &output[0], 2, 4, &rar5_fix.s_state, &got),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        c.ra8_rar5_decompress(&rar, 0, 0, &output[0], output.len, 4, &rar5_fix.s_state, &got),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rar5_decompress(&rar, 0, pklen, &output[0], output.len, 0, &rar5_fix.s_state, &got),
    );
    try std.testing.expectEqual(@as(usize, 0), got);
}
