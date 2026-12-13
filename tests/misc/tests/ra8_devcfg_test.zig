// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_devcfg.c`.

const std = @import("std");
const c = @import("c");

const k_dc_region: usize = 448;
const k_dc_good_mv: u16 = 1530;
const k_dc_other_mv: u16 = 1670;
const k_dc_low_mv: u16 = 100;
const k_dc_high_mv: u16 = 5000;
const k_dc_zero_mv: u16 = 0;
const k_dc_blank_mv: u16 = 0xFFFF;
const k_dc_hw_rev: u16 = 2;
const k_dc_fixture: u16 = 7;
const k_dc_mfg_date: u32 = 20260723;
const k_dc_key_id: u32 = 0xDEADBEEF;
const k_dc_bit_flip: u8 = 0x01;
const k_dc_bad_schema: u8 = 99;
const k_dc_scratch_len: usize = 4;
const k_dc_blank_byte: u8 = 0xFF;

var s_mem: [k_dc_region]u8 = @splat(k_dc_blank_byte);
var s_write_budget: i32 = -1;

fn internalDcMockBlank() void {
    @memset(&s_mem, k_dc_blank_byte);
    s_write_budget = -1;
    c.ra8_devcfg_reset();
}

fn internalDcMockRead(offset: u32, dst: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    if (dst == null) {
        return c.k_ra8_err_null_ptr;
    }
    if ((@as(u64, offset) + len) > s_mem.len) {
        return c.k_ra8_err_out_of_range;
    }
    const dst_slice: [*]u8 = @ptrCast(dst);
    @memcpy(dst_slice[0..len], s_mem[offset..][0..len]);
    return c.k_ra8_ok;
}

fn internalDcMockWrite(offset: u32, src: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    if (src == null) {
        return c.k_ra8_err_null_ptr;
    }
    if ((@as(u64, offset) + len) > s_mem.len) {
        return c.k_ra8_err_out_of_range;
    }
    if (s_write_budget == 0) {
        return c.k_ra8_err_hw_error;
    }
    if (s_write_budget > 0) {
        s_write_budget -= 1;
    }
    const src_slice: [*]const u8 = @ptrCast(src);
    @memcpy(s_mem[offset..][0..len], src_slice[0..len]);
    return c.k_ra8_ok;
}

const s_mock: c.ra8_devcfg_store_t = .{
    .read = internalDcMockRead,
    .write = internalDcMockWrite,
};

fn internalDcMakeRec(vcom: u16, flags: u32) c.ra8_devcfg_record_t {
    var r = std.mem.zeroes(c.ra8_devcfg_record_t);
    @memcpy(r.body.serial[0..7], "SN-0001");
    @memcpy(r.body.panel_serial[0..8], "PANEL-01");
    @memcpy(r.body.panel_lut_id[0..4], "M641");
    for (0..c.k_ra8_devcfg_touch_cal_len) |i| {
        r.body.touch_cal[i] = @intCast(i);
    }
    r.body.mfg_date = k_dc_mfg_date;
    r.body.device_key_id = k_dc_key_id;
    r.body.hw_rev = k_dc_hw_rev;
    r.body.fixture_id = k_dc_fixture;
    r.body.panel_vcom_mv = vcom;
    r.flags = flags;
    return r;
}

fn internalDcPokeCopy0(field_off: u8, value: u8) void {
    s_mem[c.k_ra8_devcfg_copy0_off + field_off] = value;
}

test "devcfg: commit/load round-trip" {
    internalDcMockBlank();
    const rec = internalDcMakeRec(
        k_dc_good_mv,
        c.k_ra8_devcfg_flag_provisioned | c.k_ra8_devcfg_flag_vcom_valid | c.k_ra8_devcfg_flag_touch_valid,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_commit(&s_mock, &rec));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));

    var body: [*c]const c.ra8_devcfg_body_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_body(&body));
    try std.testing.expect(body != null);
    try std.testing.expectEqualSlices(u8, &rec.body.serial, &body.*.serial);
    try std.testing.expectEqualSlices(u8, &rec.body.panel_serial, &body.*.panel_serial);
    try std.testing.expectEqualSlices(u8, &rec.body.touch_cal, &body.*.touch_cal);
    try std.testing.expectEqual(k_dc_mfg_date, body.*.mfg_date);
    try std.testing.expectEqual(k_dc_key_id, body.*.device_key_id);
    try std.testing.expectEqual(k_dc_hw_rev, body.*.hw_rev);
    try std.testing.expectEqual(k_dc_fixture, body.*.fixture_id);
    try std.testing.expectEqual(k_dc_good_mv, body.*.panel_vcom_mv);
    try std.testing.expect(!c.ra8_devcfg_is_blank());
}

test "devcfg MC/DC: validation 4-gate chain" {
    const rec = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_commit(&s_mock, &rec));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));

    c.ra8_devcfg_reset();
    internalDcPokeCopy0(c.k_ra8_devcfg_off_magic, s_mem[c.k_ra8_devcfg_copy0_off] ^ k_dc_bit_flip);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_load(&s_mock));

    internalDcMockBlank();
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    internalDcPokeCopy0(c.k_ra8_devcfg_off_schema, k_dc_bad_schema);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_load(&s_mock));

    internalDcMockBlank();
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    internalDcPokeCopy0(
        c.k_ra8_devcfg_off_reclen,
        s_mem[c.k_ra8_devcfg_copy0_off + c.k_ra8_devcfg_off_reclen] ^ k_dc_bit_flip,
    );
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_load(&s_mock));

    internalDcMockBlank();
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    internalDcPokeCopy0(
        c.k_ra8_devcfg_off_serial,
        s_mem[c.k_ra8_devcfg_copy0_off + c.k_ra8_devcfg_off_serial] ^ k_dc_bit_flip,
    );
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_load(&s_mock));
    try std.testing.expect(c.ra8_devcfg_is_blank());
}

test "devcfg MC/DC: two-copy resolution" {
    const r0 = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);
    const r1 = internalDcMakeRec(k_dc_other_mv, c.k_ra8_devcfg_flag_vcom_valid);
    var mv: u16 = 0;

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_commit(&s_mock, &r0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_commit(&s_mock, &r1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_other_mv, mv);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_commit(&s_mock, &r0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    internalDcMockBlank();
    _ = c.ra8_devcfg_commit(&s_mock, &r0);
    _ = c.ra8_devcfg_commit(&s_mock, &r1);
    @memset(s_mem[c.k_ra8_devcfg_copy0_off..][0..c.k_ra8_devcfg_slot_bytes], k_dc_blank_byte);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_other_mv, mv);

    internalDcMockBlank();
    _ = c.ra8_devcfg_commit(&s_mock, &r0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_load(&s_mock));
}

test "devcfg: torn-write recovery" {
    const good = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);
    const next = internalDcMakeRec(k_dc_other_mv, c.k_ra8_devcfg_flag_vcom_valid);

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_commit(&s_mock, &good));

    s_write_budget = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_devcfg_commit(&s_mock, &next));

    s_write_budget = -1;
    var mv: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);
}

test "devcfg: body write fault propagates" {
    const rec = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);
    internalDcMockBlank();
    s_write_budget = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_devcfg_commit(&s_mock, &rec));
    s_write_budget = -1;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_load(&s_mock));
}

test "devcfg MC/DC: VCOM validity + range" {
    var mv: u16 = 0;

    c.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    var rec = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_provisioned);
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_low_mv, c.k_ra8_devcfg_flag_vcom_valid);
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    _ = c.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_high_mv, c.k_ra8_devcfg_flag_vcom_valid);
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    _ = c.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_zero_mv, c.k_ra8_devcfg_flag_vcom_valid);
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    _ = c.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_blank_mv, c.k_ra8_devcfg_flag_vcom_valid);
    _ = c.ra8_devcfg_commit(&s_mock, &rec);
    _ = c.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_get_vcom_mv(&mv));
}

test "devcfg: null-argument guards" {
    const no_read: c.ra8_devcfg_store_t = .{ .read = null, .write = internalDcMockWrite };
    const no_write: c.ra8_devcfg_store_t = .{ .read = internalDcMockRead, .write = null };
    const rec = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);
    var body: [*c]const c.ra8_devcfg_body_t = null;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_load(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_load(&no_read));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_get_vcom_mv(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_get_body(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_commit(null, &rec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_commit(&no_read, &rec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_commit(&no_write, &rec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_commit(&s_mock, null));

    c.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_devcfg_get_body(&body));
}

test "devcfg: extra-MRAM default store" {
    const ds = c.ra8_devcfg_default_store();
    try std.testing.expect(ds != null);
    try std.testing.expect(ds.*.read != null);
    try std.testing.expect(ds.*.write != null);

    c.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_load(ds));
    try std.testing.expect(c.ra8_devcfg_is_blank());

    const rec = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_commit(ds, &rec));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(ds));
    var mv: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    var scratch: [k_dc_scratch_len]u8 = @splat(0);
    const past: u32 = c.k_ra8_devcfg_copy1_off + c.k_ra8_devcfg_slot_bytes;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ds.*.read.?(past, &scratch, k_dc_scratch_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ds.*.write.?(past, &scratch, k_dc_scratch_len),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ds.*.read.?(0, null, k_dc_scratch_len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ds.*.write.?(0, null, k_dc_scratch_len));
}

test "devcfg: factory-token provisioning gate (RA8FW-266)" {
    const test_seed: [64]u8 = @as([32]u8, @splat(0x24)) ++ @as([32]u8, @splat(0));
    const test_pubkey = [_]u8{
        0x58, 0x93, 0x66, 0x04, 0xab, 0xda, 0x11, 0x2b,
        0xc9, 0x49, 0x33, 0x56, 0x9c, 0x82, 0xf8, 0xd0,
        0xcc, 0x0d, 0xdf, 0x92, 0xa3, 0xf8, 0x32, 0x9f,
        0x2f, 0x44, 0x8f, 0x7f, 0x48, 0x4a, 0x59, 0x4c,
    };

    internalDcMockBlank();
    c.ra8_devcfg_set_token_pubkey_for_test(&test_pubkey);
    defer c.ra8_devcfg_set_token_pubkey_for_test(null);

    const rec = internalDcMakeRec(k_dc_good_mv, c.k_ra8_devcfg_flag_vcom_valid);
    var tok = std.mem.zeroes(c.ra8_devcfg_factory_token_t);
    var nonce: [c.k_ra8_devcfg_token_nonce_len]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_get_provision_challenge(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_provision(null, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_provision(&s_mock, null, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_provision(&s_mock, &rec, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_build_token(null, &nonce, &test_seed, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_build_token(&rec, null, &test_seed, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_build_token(&rec, &nonce, null, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, null));

    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.magic = 0xBAD1;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.version = 99;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.flags = 0;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    var tampered_vcom = rec;
    tampered_vcom.body.panel_vcom_mv = k_dc_other_mv;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_provision(&s_mock, &tampered_vcom, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    var tampered_serial = rec;
    tampered_serial.body.serial[0] = 'Z';
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_provision(&s_mock, &tampered_serial, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.nonce[0] ^= 0xFF;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.signature[0] ^= 0x01;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expect(!c.ra8_devcfg_is_blank());
    var read_vcom: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_get_vcom_mv(&read_vcom));
    try std.testing.expectEqual(k_dc_good_mv, read_vcom);

    const sig_offset: usize = c.k_ra8_devcfg_copy0_off + c.k_ra8_devcfg_record_len;
    try std.testing.expectEqualSlices(u8, &tok.signature, s_mem[sig_offset..][0..tok.signature.len]);

    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_commit(&s_mock, &rec));

    c.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_devcfg_load(&s_mock));
    try std.testing.expect(!c.ra8_devcfg_is_blank());
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_devcfg_commit(&s_mock, &rec));
}
