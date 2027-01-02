//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPC-correct SCSI INQUIRY handler for the `ra8_usb_core` device storage class
//! (Zig SPC INQUIRY handler).

const std = @import("std");
const usb_types = @import("usb_types");

pub const InquiryOps = struct {
    stall: *const fn (?*usb_types.Endpoint) u32,
    transfer: *const fn (?*usb_types.Transfer, usize, usize) u32,
};

const inq_cdb_off_evpd: usize = 1;
const inq_cdb_evpd_bit: u8 = 0x01;
const inq_off_page_code: usize = 1;
const inq_off_version: usize = 2;
const inq_off_data_format: usize = 3;
const inq_off_addl_len: usize = 4;
const inq_version_spc2: u8 = 0x04;
const inq_format_spc: u8 = 0x02;
const inq_format_cdrom: u8 = 0x32;
const inq_addl_len_std: u8 = 0x1F;
const inq_vpd0_count_off: usize = 3;
const inq_vpd0_first_off: usize = 4;
const inq_vpd0_second_off: usize = 5;
const inq_vpd0_pages: u8 = 2;
const inq_vpd0_len: usize = 6;
const inq_vpd_hdr_len: usize = 4;
const inq_serial_len: usize = 20;
const inq_vendor_id_len: usize = 8;
const inq_product_id_len: usize = 16;
const inq_product_rev_len: usize = 4;
const inq_serial_resp_len: usize = 24;
const inq_dir_in_bit: u8 = 0x80;
const inq_sense_illegal: u32 = 0x05;
const inq_sense_asc_field: u32 = 0x26;
const inq_sense_ascq: u32 = 0x01;

fn senseStatus(key: u32, code: u32, qualifier: u32) u32 {
    return (key & 0xFF) | ((code & 0xFF) << 8) | ((qualifier & 0xFF) << 16);
}

fn copyOptField(dst: []u8, src_opt: ?[*]const u8) void {
    const src = src_opt orelse return;
    @memcpy(dst, src[0..dst.len]);
}

fn fillStandard(storage: *usb_types.StorageInstance, lun: usize, buf: []u8) void {
    const lun_entry = &storage.lun[lun];
    buf[usb_types.storage_inquiry_off_peripheral_type] =
        @truncate(lun_entry.media_type);
    buf[usb_types.storage_inquiry_off_removable] =
        @truncate(lun_entry.removable_flag);
    if (lun_entry.media_type == usb_types.storage_media_cdrom) {
        buf[inq_off_data_format] = inq_format_cdrom;
        buf[inq_off_addl_len] = usb_types.storage_inquiry_cdrom_addl_len;
    } else {
        buf[inq_off_version] = inq_version_spc2;
        buf[inq_off_data_format] = inq_format_spc;
        buf[inq_off_addl_len] = inq_addl_len_std;
    }
    const v_off = usb_types.storage_inquiry_off_vendor_id;
    const p_off = usb_types.storage_inquiry_off_product_id;
    const r_off = usb_types.storage_inquiry_off_product_rev;
    copyOptField(buf[v_off .. v_off + inq_vendor_id_len], storage.vendor_id);
    copyOptField(buf[p_off .. p_off + inq_product_id_len], storage.product_id);
    copyOptField(buf[r_off .. r_off + inq_product_rev_len], storage.product_rev);
}

fn fillVpdPages(buf: []u8) usize {
    buf[inq_off_page_code] = usb_types.storage_inquiry_page_standard;
    buf[inq_vpd0_count_off] = inq_vpd0_pages;
    buf[inq_vpd0_first_off] = usb_types.storage_inquiry_page_standard;
    buf[inq_vpd0_second_off] = usb_types.storage_inquiry_page_serial;
    return inq_vpd0_len;
}

fn fillSerial(storage: *usb_types.StorageInstance, buf: []u8) usize {
    std.mem.writeInt(u16, buf[0..2], usb_types.storage_inquiry_page_serial, .big);
    std.mem.writeInt(u16, buf[inq_off_version..][0..2], @truncate(inq_serial_len), .big);
    copyOptField(
        buf[inq_vpd_hdr_len .. inq_vpd_hdr_len + inq_serial_len],
        storage.product_serial,
    );
    return inq_serial_resp_len;
}

fn rejectInquiry(
    storage: *usb_types.StorageInstance,
    lun: usize,
    endpoint_in: ?*usb_types.Endpoint,
    ops: InquiryOps,
) u32 {
    _ = ops.stall(endpoint_in);
    storage.lun[lun].request_sense_status =
        senseStatus(inq_sense_illegal, inq_sense_asc_field, inq_sense_ascq);
    storage.csw_status = usb_types.storage_csw_failed;
    return usb_types.status_error;
}

fn sendInquiry(
    storage: *usb_types.StorageInstance,
    endpoint_in: ?*usb_types.Endpoint,
    transfer_request: *usb_types.Transfer,
    inquiry_length: usize,
    ops: InquiryOps,
) void {
    const status: u32 = ops.transfer(
        transfer_request,
        inquiry_length,
        storage.host_len,
    );
    if (status == usb_types.status_ok) {
        if (storage.host_len > inquiry_length) {
            storage.csw_residue =
                storage.host_len - inquiry_length;
            _ = ops.stall(endpoint_in);
        }
    }
    storage.csw_status = usb_types.storage_csw_passed;
}

/// Handle a SCSI INQUIRY command (`0x12`) with SPC-2 standard and VPD pages.
pub fn handleInquiry(
    storage: *usb_types.StorageInstance,
    lun: usize,
    endpoint_in: *usb_types.Endpoint,
    endpoint_out: ?*usb_types.Endpoint,
    cbwcb: []const u8,
    ops: InquiryOps,
) u32 {
    const transfer_request = &endpoint_in.transfer_request;

    if (storage.host_len != 0 and
        (storage.cbw_flags & inq_dir_in_bit) == 0)
    {
        _ = ops.stall(endpoint_out);
        storage.csw_status = usb_types.storage_csw_phase_error;
        return usb_types.status_error;
    }

    const buf_ptr = transfer_request.data_ptr orelse return usb_types.status_error;
    const buf = buf_ptr[0..usb_types.request_data_max_len];
    @memset(buf, 0);

    var inquiry_length: usize = usb_types.storage_inquiry_std_len;
    if ((cbwcb[inq_cdb_off_evpd] & inq_cdb_evpd_bit) == 0) {
        fillStandard(storage, lun, buf);
    } else if (cbwcb[usb_types.storage_inquiry_off_page_code] == usb_types.storage_inquiry_page_standard) {
        inquiry_length = fillVpdPages(buf);
    } else if (cbwcb[usb_types.storage_inquiry_off_page_code] == usb_types.storage_inquiry_page_serial) {
        inquiry_length = fillSerial(storage, buf);
    } else {
        return rejectInquiry(storage, lun, endpoint_in, ops);
    }

    if (storage.host_len != 0) {
        sendInquiry(storage, endpoint_in, transfer_request, inquiry_length, ops);
    } else {
        storage.csw_status = usb_types.storage_csw_passed;
    }
    return usb_types.status_ok;
}

test {
    _ = msc_inquiry_tests;
}

const msc_inquiry_tests = struct {
    const inq = @import("msc_inquiry.zig");

    var mock_stall_calls: u32 = 0;
    var mock_last_stalled_ep: ?*usb_types.Endpoint = null;
    var mock_stack_xfer_calls: u32 = 0;
    var mock_last_stack_xfer_len: usize = 0;

    fn mockEndpointStall(ep: ?*usb_types.Endpoint) u32 {
        mock_stall_calls += 1;
        mock_last_stalled_ep = ep;
        return usb_types.status_ok;
    }

    fn mockTransferRequest(tr: ?*usb_types.Transfer, len: usize, _: usize) u32 {
        mock_stack_xfer_calls += 1;
        mock_last_stack_xfer_len = len;
        tr.?.actual_len = len;
        return usb_types.status_ok;
    }

    const mock_inq_ops: inq.InquiryOps = .{
        .stall = mockEndpointStall,
        .transfer = mockTransferRequest,
    };

    test "msc_inquiry handles SPC-2 standard, VPD 0x00, VPD 0x80, and rejects bad requests" {
        mock_stall_calls = 0;
        mock_last_stalled_ep = null;
        mock_stack_xfer_calls = 0;
        mock_last_stack_xfer_len = 0;

        var vendor_id: [8]u8 = "RA8D2   ".*;
        var product_id: [16]u8 = "RA8  MSC DRIVE  ".*;
        var product_rev: [4]u8 = "0100".*;
        var product_serial: [20]u8 = "SER12345678901234567".*;
        var storage: usb_types.StorageInstance = .{};
        storage.vendor_id = &vendor_id;
        storage.product_id = &product_id;
        storage.product_rev = &product_rev;
        storage.product_serial = &product_serial;
        storage.lun[1].media_type = 0;
        storage.lun[1].removable_flag = 0x80;
        storage.cbw_flags = 0x80;
        storage.host_len = 36;

        var buf: [usb_types.request_data_max_len]u8 = @splat(0xAA);
        var ep_in: usb_types.Endpoint = .{};
        var ep_out: usb_types.Endpoint = .{};
        ep_in.transfer_request.data_ptr = &buf;

        // Standard INQUIRY on LUN 1 -> SPC-2 version 0x04, response format 0x02.
        var cdb: [6]u8 = .{ 0x12, 0x00, 0x00, 0x00, 36, 0x00 };
        try std.testing.expectEqual(usb_types.status_ok, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(@as(u8, 0x04), buf[2]);
        try std.testing.expectEqual(@as(u8, 0x02), buf[3]);
        try std.testing.expectEqual(@as(usize, 36), mock_last_stack_xfer_len);

        // VPD page 0x00 -> lists pages 0x00 and 0x80 (6 bytes, short host length -> residue + IN stall).
        cdb = .{ 0x12, 0x01, 0x00, 0x00, 36, 0x00 };
        try std.testing.expectEqual(usb_types.status_ok, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(@as(u8, 2), buf[3]);
        try std.testing.expectEqual(@as(u8, 0x00), buf[4]);
        try std.testing.expectEqual(@as(u8, 0x80), buf[5]);
        try std.testing.expectEqual(@as(usize, 30), storage.csw_residue);
        try std.testing.expectEqual(@as(u32, 1), mock_stall_calls);

        // VPD page 0x80 -> 24-byte unit serial.
        storage.host_len = 24;
        cdb = .{ 0x12, 0x01, 0x80, 0x00, 24, 0x00 };
        try std.testing.expectEqual(usb_types.status_ok, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(@as(usize, 24), mock_last_stack_xfer_len);
        try std.testing.expectEqualSlices(u8, "SER12345678901234567", buf[4..24]);

        // Invalid VPD page -> ILLEGAL REQUEST sense code + CSW_FAILED.
        cdb = .{ 0x12, 0x01, 0x99, 0x00, 24, 0x00 };
        try std.testing.expectEqual(usb_types.status_error, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(usb_types.storage_csw_failed, storage.csw_status);
        try std.testing.expectEqual(@as(u32, 0x00012605), storage.lun[1].request_sense_status);

        // Direction bit clear with host_length > 0 -> PHASE_ERROR + OUT stall.
        storage.cbw_flags = 0x00;
        try std.testing.expectEqual(usb_types.status_error, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(usb_types.storage_csw_phase_error, storage.csw_status);
    }
};
