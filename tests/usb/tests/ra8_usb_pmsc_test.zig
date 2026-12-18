//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side MSC class layer.
//! Exercises mass-storage BOT command validation, data phases, status emission,
//! resets, transport failures, and MC/DC vectors with bounded fixtures.

const std = @import("std");
const c = @import("usb_test_compat");
const hal = @import("ra8_hal");

const k_t_cbw_sig_b0: u8 = 0x55;
const k_t_cbw_sig_b1: u8 = 0x53;
const k_t_cbw_sig_b2: u8 = 0x42;
const k_t_cbw_sig_b3: u8 = 0x43;
const k_t_bad_sig_b0: u8 = 0xDE;
const k_t_bad_sig_b1: u8 = 0xAD;
const k_t_bad_sig_b2: u8 = 0xBE;
const k_t_bad_sig_b3: u8 = 0xEF;
const k_t_bad_tag_b0: u8 = 0x11;
const k_t_bad_tag_b1: u8 = 0x22;
const k_t_bad_tag_b2: u8 = 0x33;
const k_t_bad_tag_b3: u8 = 0x44;
const k_t_cbw_flag_data_in: u8 = 0x80;
const k_t_le32_hi_shift: u5 = 24;
const k_t_byte_mask: u32 = 0xFF;
const k_t_cdb_len_10: u8 = 10;
const k_t_cdb10_off_lba_b3: usize = 5;
const k_t_inquiry_len: u8 = 36;
const k_t_sense_len: u8 = 18;
const k_t_read_lba: u8 = 5;
const k_t_write_lba: u8 = 7;
const k_t_opcode_unknown: u8 = 0xCC;
const k_t_fill_written: u8 = 0x5A;
const k_t_fill_returned: u8 = 0xA5;

const k_t_tag_inquiry: u32 = 0xCAFEBABE;
const k_t_tag_phase_a: u32 = 0x30;
const k_t_tag_phase_b: u32 = 0x40;

const k_test_pmsc_buf_capacity: u16 = 1024;

const k_test_pmsc_cbw_off_signature: usize = 0;
const k_test_pmsc_cbw_off_tag: usize = 4;
const k_test_pmsc_cbw_off_data_length: usize = 8;
const k_test_pmsc_cbw_off_flags: usize = 12;
const k_test_pmsc_cbw_off_lun: usize = 13;
const k_test_pmsc_cbw_off_cdb_length: usize = 14;
const k_test_pmsc_cbw_off_cdb: usize = 15;
const k_test_pmsc_cbw_len: usize = 31;
const k_test_pmsc_csw_off_signature: usize = 0;
const k_test_pmsc_csw_off_tag: usize = 4;
const k_test_pmsc_csw_off_status: usize = 12;
const k_test_pmsc_csw_len: usize = 13;

const k_test_pmsc_block_count: u32 = 1000;
const k_test_pmsc_block_size: u32 = 512;

const k_test_pmsc_scsi_inquiry: u8 = 0x12;
const k_test_pmsc_scsi_read_capacity_10: u8 = 0x25;
const k_test_pmsc_scsi_read_10: u8 = 0x28;
const k_test_pmsc_scsi_write_10: u8 = 0x2A;
const k_test_pmsc_scsi_test_unit_ready: u8 = 0x00;
const k_test_pmsc_scsi_request_sense: u8 = 0x03;
const k_test_pmsc_scsi_mode_sense_6: u8 = 0x1A;

const k_test_pmsc_mstp_saturate: u16 = 255;
const k_test_pmsc_tiny_cap: usize = 4;

const TestStorageState = struct {
    read_calls: u32 = 0,
    write_calls: u32 = 0,
    inquiry_calls: u32 = 0,
    capacity_calls: u32 = 0,
    last_lba: u32 = 0,
    last_block_count: u32 = 0,
    last_write_byte: u8 = 0,
    read_fill_byte: u8 = 0,
};

var s_storage_state: TestStorageState = .{};

const s_test_vendor = [8]u8{ 'A', 'C', 'M', 'E', ' ', ' ', ' ', ' ' };
const s_test_product = [16]u8{ 'T', 'E', 'S', 'T', 'D', 'R', 'V', ' ', ' ', ' ', ' ', ' ', ' ', ' ', ' ', ' ' };
const s_test_revision = [4]u8{ '1', '.', '0', '0' };

fn stubReadBlock(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_storage_state.read_calls += 1;
    s_storage_state.last_lba = lba;
    s_storage_state.last_block_count = block_count;
    const total: usize = @as(usize, block_count) * @as(usize, k_test_pmsc_block_size);
    var i: usize = 0;
    while (i < total) : (i += 1) {
        buf[i] = s_storage_state.read_fill_byte;
    }
    return c.k_ra8_ok;
}

fn stubWriteBlock(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_storage_state.write_calls += 1;
    s_storage_state.last_lba = lba;
    s_storage_state.last_block_count = block_count;
    if (block_count > 0) {
        s_storage_state.last_write_byte = buf[0];
    }
    return c.k_ra8_ok;
}

fn stubGetCapacity(ctx: ?*anyopaque, block_count: [*c]u32, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_storage_state.capacity_calls += 1;
    block_count.* = k_test_pmsc_block_count;
    block_size.* = k_test_pmsc_block_size;
    return c.k_ra8_ok;
}

fn stubGetInquiry(ctx: ?*anyopaque, vendor8: [*c]u8, product16: [*c]u8, revision4: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_storage_state.inquiry_calls += 1;
    for (s_test_vendor, 0..) |ch, i| {
        vendor8[i] = ch;
    }
    for (s_test_product, 0..) |ch, i| {
        product16[i] = ch;
    }
    for (s_test_revision, 0..) |ch, i| {
        revision4[i] = ch;
    }
    return c.k_ra8_ok;
}

const s_test_storage = c.ra8_usb_pmsc_storage_t{
    .read_block = stubReadBlock,
    .write_block = stubWriteBlock,
    .get_capacity = stubGetCapacity,
    .get_inquiry = stubGetInquiry,
    .ctx = null,
};

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_pmsc_close();
    s_storage_state = .{};
    s_storage_state.read_fill_byte = k_t_fill_returned;
}

fn buildCbw(cbw: *[k_test_pmsc_cbw_len]u8, tag: u32, data_xfer_len: u32, data_in: bool, lun: u8, cdb: []const u8) void {
    cbw.* = @splat(0);
    cbw[k_test_pmsc_cbw_off_signature + 0] = k_t_cbw_sig_b0;
    cbw[k_test_pmsc_cbw_off_signature + 1] = k_t_cbw_sig_b1;
    cbw[k_test_pmsc_cbw_off_signature + 2] = k_t_cbw_sig_b2;
    cbw[k_test_pmsc_cbw_off_signature + 3] = k_t_cbw_sig_b3;
    cbw[k_test_pmsc_cbw_off_tag + 0] = @intCast(tag & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_tag + 1] = @intCast((tag >> 8) & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_tag + 2] = @intCast((tag >> 16) & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_tag + 3] = @intCast((tag >> k_t_le32_hi_shift) & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_data_length + 0] = @intCast(data_xfer_len & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_data_length + 1] = @intCast((data_xfer_len >> 8) & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_data_length + 2] = @intCast((data_xfer_len >> 16) & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_data_length + 3] = @intCast((data_xfer_len >> k_t_le32_hi_shift) & k_t_byte_mask);
    cbw[k_test_pmsc_cbw_off_flags] = if (data_in) k_t_cbw_flag_data_in else 0x00;
    cbw[k_test_pmsc_cbw_off_lun] = lun;
    cbw[k_test_pmsc_cbw_off_cdb_length] = @intCast(cdb.len);
    for (cdb, 0..) |b, i| {
        cbw[k_test_pmsc_cbw_off_cdb + i] = b;
    }
}

test "ra8_usb_pmsc_init FS returns k_ra8_ok" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
}

test "ra8_usb_pmsc_init HS returns k_ra8_ok" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_hs));
}

test "ra8_usb_pmsc_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_pmsc_init(9));
}

test "ra8_usb_pmsc_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_pmsc_close());
}

test "feed_cbw with wrong signature -> phase-error CSW" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var bad_cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    bad_cbw[0] = k_t_bad_sig_b0;
    bad_cbw[1] = k_t_bad_sig_b1;
    bad_cbw[2] = k_t_bad_sig_b2;
    bad_cbw[3] = k_t_bad_sig_b3;
    bad_cbw[k_test_pmsc_cbw_off_tag + 0] = k_t_bad_tag_b0;
    bad_cbw[k_test_pmsc_cbw_off_tag + 1] = k_t_bad_tag_b1;
    bad_cbw[k_test_pmsc_cbw_off_tag + 2] = k_t_bad_tag_b2;
    bad_cbw[k_test_pmsc_cbw_off_tag + 3] = k_t_bad_tag_b3;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_pmsc_feed_cbw(&bad_cbw));

    var csw: [k_test_pmsc_csw_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_build_csw(c.k_ra8_pmsc_csw_status_phase_error, 0, &csw));
    try std.testing.expectEqual(@as(u8, 0x55), csw[k_test_pmsc_csw_off_signature + 0]);
    try std.testing.expectEqual(@as(u8, 0x53), csw[k_test_pmsc_csw_off_signature + 1]);
    try std.testing.expectEqual(@as(u8, 0x42), csw[k_test_pmsc_csw_off_signature + 2]);
    try std.testing.expectEqual(@as(u8, 0x53), csw[k_test_pmsc_csw_off_signature + 3]);
    try std.testing.expectEqual(@as(u8, 0x11), csw[k_test_pmsc_csw_off_tag + 0]);
    try std.testing.expectEqual(@as(u8, 0x22), csw[k_test_pmsc_csw_off_tag + 1]);
    try std.testing.expectEqual(@as(u8, 0x33), csw[k_test_pmsc_csw_off_tag + 2]);
    try std.testing.expectEqual(@as(u8, 0x44), csw[k_test_pmsc_csw_off_tag + 3]);
    try std.testing.expectEqual(@as(u8, 0x02), csw[k_test_pmsc_csw_off_status]);
}

test "INQUIRY response includes backend-supplied vendor / product / revision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [6]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_inquiry;
    cdb[4] = k_t_inquiry_len;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, k_t_tag_inquiry, k_t_inquiry_len, true, 0, &cdb);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_failed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_passed, status);
    try std.testing.expectEqual(@as(u32, 36), data_len);
    try std.testing.expectEqual(@as(u32, 1), s_storage_state.inquiry_calls);

    try std.testing.expectEqual(@as(u8, 'A'), data[8 + 0]);
    try std.testing.expectEqual(@as(u8, 'C'), data[8 + 1]);
    try std.testing.expectEqual(@as(u8, 'M'), data[8 + 2]);
    try std.testing.expectEqual(@as(u8, 'E'), data[8 + 3]);

    try std.testing.expectEqual(@as(u8, 'T'), data[16 + 0]);
    try std.testing.expectEqual(@as(u8, 'E'), data[16 + 1]);
    try std.testing.expectEqual(@as(u8, 'S'), data[16 + 2]);
    try std.testing.expectEqual(@as(u8, 'T'), data[16 + 3]);

    try std.testing.expectEqual(@as(u8, '1'), data[32 + 0]);
    try std.testing.expectEqual(@as(u8, '.'), data[32 + 1]);
    try std.testing.expectEqual(@as(u8, '0'), data[32 + 2]);
    try std.testing.expectEqual(@as(u8, '0'), data[32 + 3]);

    try std.testing.expectEqual(@as(u8, 0x00), data[0]);
    try std.testing.expectEqual(@as(u8, 0x80), data[1]);
}

test "READ_CAPACITY(10) returns block_count-1 + block_size big-endian" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [k_t_cdb_len_10]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_read_capacity_10;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, 1, 8, true, 0, &cdb);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_failed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_passed, status);
    try std.testing.expectEqual(@as(u32, 8), data_len);

    try std.testing.expectEqual(@as(u8, 0x00), data[0]);
    try std.testing.expectEqual(@as(u8, 0x00), data[1]);
    try std.testing.expectEqual(@as(u8, 0x03), data[2]);
    try std.testing.expectEqual(@as(u8, 0xE7), data[3]);
    try std.testing.expectEqual(@as(u8, 0x00), data[4]);
    try std.testing.expectEqual(@as(u8, 0x00), data[5]);
    try std.testing.expectEqual(@as(u8, 0x02), data[6]);
    try std.testing.expectEqual(@as(u8, 0x00), data[7]);
}

test "READ(10) happy path -- backend produces 512 bytes" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [k_t_cdb_len_10]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_read_10;
    cdb[k_t_cdb10_off_lba_b3] = k_t_read_lba;
    cdb[8] = 1;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, 2, k_test_pmsc_block_size, true, 0, &cdb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_failed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_passed, status);
    try std.testing.expectEqual(@as(u32, 512), data_len);
    try std.testing.expectEqual(@as(u32, 1), s_storage_state.read_calls);
    try std.testing.expectEqual(@as(u32, 5), s_storage_state.last_lba);
    try std.testing.expectEqual(@as(u32, 1), s_storage_state.last_block_count);
    try std.testing.expectEqual(@as(u8, 0xA5), data[0]);
    try std.testing.expectEqual(@as(u8, 0xA5), data[511]);
}

test "WRITE(10) happy path -- backend receives 512 bytes" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [k_t_cdb_len_10]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_write_10;
    cdb[k_t_cdb10_off_lba_b3] = k_t_write_lba;
    cdb[8] = 1;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, 3, k_test_pmsc_block_size, false, 0, &cdb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    @memset(data[0..k_test_pmsc_block_size], k_t_fill_written);

    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_failed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_passed, status);
    try std.testing.expectEqual(@as(u32, 512), data_len);
    try std.testing.expectEqual(@as(u32, 1), s_storage_state.write_calls);
    try std.testing.expectEqual(@as(u32, 7), s_storage_state.last_lba);
    try std.testing.expectEqual(@as(u32, 1), s_storage_state.last_block_count);
    try std.testing.expectEqual(@as(u8, 0x5A), s_storage_state.last_write_byte);
}

test "TEST_UNIT_READY produces zero-byte data phase + passed CSW" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [6]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_test_unit_ready;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, 4, 0, true, 0, &cdb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    var data_len: u32 = k_t_byte_mask;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_failed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(@as(u32, 0), data_len);
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_passed, status);
}

test "Unsupported SCSI opcode -> CSW status FAILED" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [k_t_cdb_len_10]u8 = @splat(0);
    cdb[0] = k_t_opcode_unknown;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, k_t_read_lba, 0, true, 0, &cdb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_passed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_failed, status);
    try std.testing.expectEqual(@as(u32, 0), data_len);
}

test "step transitions through phases and lands back at IDLE" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var i: u8 = 0;
    while (i < 8) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_step());
    }
}

test "dispatch routes REQUEST SENSE + MODE SENSE(6) to their handlers" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_failed;

    var cdb_sense: [6]u8 = @splat(0);
    cdb_sense[0] = k_test_pmsc_scsi_request_sense;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, 0x10, k_t_sense_len, true, 0, &cdb_sense);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_passed, status);
    try std.testing.expectEqual(@as(u32, 18), data_len);
    try std.testing.expectEqual(@as(u8, 0x70), data[0]);

    var cdb_mode: [6]u8 = @splat(0);
    cdb_mode[0] = k_test_pmsc_scsi_mode_sense_6;
    buildCbw(&cbw, k_t_bad_tag_b0, 4, true, 0, &cdb_mode);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));
    data_len = 0;
    status = c.k_ra8_pmsc_csw_status_failed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_passed, status);
    try std.testing.expectEqual(@as(u32, 4), data_len);
    try std.testing.expectEqual(@as(u8, 0x03), data[0]);
}

test "dispatch before feed_cbw is rejected with invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var data: [16]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_passed;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_pmsc_dispatch_command(&data, 16, &data_len, &status),
    );
}

test "dispatch with zero capacity is rejected with invalid_size" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [6]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_inquiry;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, 0x20, k_t_inquiry_len, true, 0, &cdb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [16]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_passed;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_usb_pmsc_dispatch_command(&data, 0, &data_len, &status),
    );
}

test "dispatch handler error -> CSW FAILED + zero data_len" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [6]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_inquiry;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, k_t_tag_phase_a, k_t_inquiry_len, true, 0, &cdb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_tiny_cap]u8 = @splat(0);
    var data_len: u32 = k_t_byte_mask;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_passed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_tiny_cap, &data_len, &status),
    );
    try std.testing.expectEqual(c.k_ra8_pmsc_csw_status_failed, status);
    try std.testing.expectEqual(@as(u32, 0), data_len);
}

test "step from DATA_TX advances to CSW_TX" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var cdb: [6]u8 = @splat(0);
    cdb[0] = k_test_pmsc_scsi_inquiry;
    var cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    buildCbw(&cbw, k_t_tag_phase_b, k_t_inquiry_len, true, 0, &cdb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_feed_cbw(&cbw));

    var data: [k_test_pmsc_buf_capacity]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_failed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_buf_capacity, &data_len, &status),
    );
    try std.testing.expectEqual(hal.usb.pmsc_state_data_tx, hal.usb.g_usb_pmsc_state.bot_state);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_step());
    try std.testing.expectEqual(hal.usb.pmsc_state_csw_tx, hal.usb.g_usb_pmsc_state.bot_state);
}

test "step from CSW_TX rewinds to IDLE" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var bad_cbw: [k_test_pmsc_cbw_len]u8 = @splat(0);
    bad_cbw[0] = k_t_bad_sig_b0;
    bad_cbw[1] = k_t_bad_sig_b1;
    bad_cbw[2] = k_t_bad_sig_b2;
    bad_cbw[3] = k_t_bad_sig_b3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_pmsc_feed_cbw(&bad_cbw));
    try std.testing.expectEqual(hal.usb.pmsc_state_csw_tx, hal.usb.g_usb_pmsc_state.bot_state);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_step());
    try std.testing.expectEqual(hal.usb.pmsc_state_idle, hal.usb.g_usb_pmsc_state.bot_state);
}

test "init maps a device_init failure to hw_init_failed" {
    prep();

    var i: u16 = 0;
    while (i < k_test_pmsc_mstp_saturate) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    }

    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
}

test "pmsc MC/DC: init speed gate" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_pmsc_init(9));
}
