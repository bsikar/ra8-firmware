// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_devcfg.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const ra8_devcfg = @import("ra8_devcfg");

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
    ra8_devcfg.ra8_devcfg_reset();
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

const s_mock: ra8_devcfg.Store = .{
    .read = @ptrCast(&internalDcMockRead),
    .write = @ptrCast(&internalDcMockWrite),
};

fn internalDcMakeRec(vcom: u16, flags: u32) ra8_devcfg.Record {
    var r = std.mem.zeroes(ra8_devcfg.Record);
    @memcpy(r.body.serial[0..7], "SN-0001");
    @memcpy(r.body.panel_serial[0..8], "PANEL-01");
    @memcpy(r.body.panel_lut_id[0..4], "M641");
    for (0..ra8_devcfg.constants.touch_cal_len) |i| {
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
    s_mem[ra8_devcfg.constants.copy0_off + field_off] = value;
}

test "devcfg: commit/load round-trip" {
    internalDcMockBlank();
    const rec = internalDcMakeRec(
        k_dc_good_mv,
        ra8_devcfg.flag_provisioned | ra8_devcfg.flag_vcom_valid | ra8_devcfg.flag_touch_valid,
    );
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));

    var body: ?*const ra8_devcfg.Body = null;
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_body(&body));
    const body_ptr = body orelse return error.TestUnexpectedNull;
    try std.testing.expectEqualSlices(u8, &rec.body.serial, &body_ptr.serial);
    try std.testing.expectEqualSlices(u8, &rec.body.panel_serial, &body_ptr.panel_serial);
    try std.testing.expectEqualSlices(u8, &rec.body.touch_cal, &body_ptr.touch_cal);
    try std.testing.expectEqual(k_dc_mfg_date, body_ptr.mfg_date);
    try std.testing.expectEqual(k_dc_key_id, body_ptr.device_key_id);
    try std.testing.expectEqual(k_dc_hw_rev, body_ptr.hw_rev);
    try std.testing.expectEqual(k_dc_fixture, body_ptr.fixture_id);
    try std.testing.expectEqual(k_dc_good_mv, body_ptr.panel_vcom_mv);
    try std.testing.expect(!ra8_devcfg.ra8_devcfg_is_blank());
}

test "devcfg MC/DC: validation 4-gate chain" {
    const rec = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));

    ra8_devcfg.ra8_devcfg_reset();
    internalDcPokeCopy0(ra8_devcfg.constants.off_magic, s_mem[ra8_devcfg.constants.copy0_off] ^ k_dc_bit_flip);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_load(&s_mock));

    internalDcMockBlank();
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    internalDcPokeCopy0(ra8_devcfg.constants.off_schema, k_dc_bad_schema);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_load(&s_mock));

    internalDcMockBlank();
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    internalDcPokeCopy0(
        ra8_devcfg.constants.off_reclen,
        s_mem[ra8_devcfg.constants.copy0_off + ra8_devcfg.constants.off_reclen] ^ k_dc_bit_flip,
    );
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_load(&s_mock));

    internalDcMockBlank();
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    internalDcPokeCopy0(
        ra8_devcfg.constants.off_serial,
        s_mem[ra8_devcfg.constants.copy0_off + ra8_devcfg.constants.off_serial] ^ k_dc_bit_flip,
    );
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expect(ra8_devcfg.ra8_devcfg_is_blank());
}

test "devcfg MC/DC: two-copy resolution" {
    const r0 = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);
    const r1 = internalDcMakeRec(k_dc_other_mv, ra8_devcfg.flag_vcom_valid);
    var mv: u16 = 0;

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_commit(&s_mock, &r0));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_commit(&s_mock, &r1));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_other_mv, mv);

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_commit(&s_mock, &r0));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    internalDcMockBlank();
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &r0);
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &r1);
    @memset(s_mem[ra8_devcfg.constants.copy0_off..][0..ra8_devcfg.constants.slot_bytes], k_dc_blank_byte);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_other_mv, mv);

    internalDcMockBlank();
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &r0);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_load(&s_mock));
}

test "devcfg: torn-write recovery" {
    const good = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);
    const next = internalDcMakeRec(k_dc_other_mv, ra8_devcfg.flag_vcom_valid);

    internalDcMockBlank();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_commit(&s_mock, &good));

    s_write_budget = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, ra8_devcfg.ra8_devcfg_commit(&s_mock, &next));

    s_write_budget = -1;
    var mv: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);
}

test "devcfg: body write fault propagates" {
    const rec = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);
    internalDcMockBlank();
    s_write_budget = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec));
    s_write_budget = -1;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_load(&s_mock));
}

test "devcfg MC/DC: VCOM validity + range" {
    var mv: u16 = 0;

    ra8_devcfg.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    var rec = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_provisioned);
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_low_mv, ra8_devcfg.flag_vcom_valid);
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    _ = ra8_devcfg.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_high_mv, ra8_devcfg.flag_vcom_valid);
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    _ = ra8_devcfg.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_zero_mv, ra8_devcfg.flag_vcom_valid);
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    _ = ra8_devcfg.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));

    internalDcMockBlank();
    rec = internalDcMakeRec(k_dc_blank_mv, ra8_devcfg.flag_vcom_valid);
    _ = ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec);
    _ = ra8_devcfg.ra8_devcfg_load(&s_mock);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
}

test "devcfg: null-argument guards" {
    const no_read: ra8_devcfg.Store = .{ .read = null, .write = internalDcMockWrite };
    const no_write: ra8_devcfg.Store = .{ .read = @ptrCast(&internalDcMockRead), .write = null };
    const rec = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);
    var body: ?*const ra8_devcfg.Body = null;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_load(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_load(&no_read));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_get_vcom_mv(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_get_body(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_commit(null, &rec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_commit(&no_read, &rec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_commit(&no_write, &rec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_commit(&s_mock, null));

    ra8_devcfg.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, ra8_devcfg.ra8_devcfg_get_body(&body));
}

test "devcfg: extra-MRAM default store" {
    const ds = ra8_devcfg.ra8_devcfg_default_store();
    try std.testing.expect(@intFromPtr(ds) != 0);
    try std.testing.expect(ds.*.read != null);
    try std.testing.expect(ds.*.write != null);

    ra8_devcfg.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_load(ds));
    try std.testing.expect(ra8_devcfg.ra8_devcfg_is_blank());

    const rec = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_commit(ds, &rec));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(ds));
    var mv: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&mv));
    try std.testing.expectEqual(k_dc_good_mv, mv);

    var scratch: [k_dc_scratch_len]u8 = @splat(0);
    const past: u32 = ra8_devcfg.constants.copy1_off + ra8_devcfg.constants.slot_bytes;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ds.*.read.?(past, &scratch, k_dc_scratch_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ds.*.write.?(past, &scratch, k_dc_scratch_len),
    );
    const raw_read: *const fn (u32, ?[*]u8, u32) callconv(.c) ra8_devcfg.RawErr = @ptrCast(ds.read.?);
    const raw_write: *const fn (u32, ?[*]const u8, u32) callconv(.c) ra8_devcfg.RawErr = @ptrCast(ds.write.?);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, raw_read(0, null, k_dc_scratch_len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, raw_write(0, null, k_dc_scratch_len));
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
    ra8_devcfg.ra8_devcfg_set_token_pubkey_for_test(&test_pubkey);
    defer ra8_devcfg.ra8_devcfg_set_token_pubkey_for_test(null);

    const rec = internalDcMakeRec(k_dc_good_mv, ra8_devcfg.flag_vcom_valid);
    var tok = std.mem.zeroes(ra8_devcfg.FactoryToken);
    var nonce: [ra8_devcfg.constants.token_nonce_len]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_get_provision_challenge(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_provision(null, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_provision(&s_mock, null, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_build_token(null, &nonce, &test_seed, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_build_token(&rec, null, &test_seed, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, null, &tok));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, null));

    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.magic = 0xBAD1;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.version = 99;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.flags = 0;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    var tampered_vcom = rec;
    tampered_vcom.body.panel_vcom_mv = k_dc_other_mv;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_provision(&s_mock, &tampered_vcom, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    var tampered_serial = rec;
    tampered_serial.body.serial[0] = 'Z';
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_provision(&s_mock, &tampered_serial, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.nonce[0] ^= 0xFF;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    tok.signature[0] ^= 0x01;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_build_token(&rec, &nonce, &test_seed, &tok));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));

    try std.testing.expect(!ra8_devcfg.ra8_devcfg_is_blank());
    var read_vcom: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_get_vcom_mv(&read_vcom));
    try std.testing.expectEqual(k_dc_good_mv, read_vcom);

    const sig_offset: usize = ra8_devcfg.constants.copy0_off + ra8_devcfg.constants.record_len;
    try std.testing.expectEqualSlices(u8, &tok.signature, s_mem[sig_offset..][0..tok.signature.len]);

    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec));

    ra8_devcfg.ra8_devcfg_reset();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_devcfg.ra8_devcfg_load(&s_mock));
    try std.testing.expect(!ra8_devcfg.ra8_devcfg_is_blank());
    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_get_provision_challenge(&nonce));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_provision(&s_mock, &rec, &tok));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, ra8_devcfg.ra8_devcfg_commit(&s_mock, &rec));
}
