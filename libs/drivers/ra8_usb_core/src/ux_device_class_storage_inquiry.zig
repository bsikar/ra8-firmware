//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPC-correct SCSI INQUIRY handler for the USBX device storage class
//! (first-party pure-Zig SPC INQUIRY handler).

const std = @import("std");
const ux = @import("usb_types");

pub const InquiryOps = struct {
    stall: *const fn (?*ux.UxSlaveEndpoint) u32,
    transfer: *const fn (?*ux.UxSlaveTransfer, usize, usize) u32,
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

fn senseStatus(key: u32, code: u32, qualifier: u32) usize {
    return (key & 0xFF) | ((code & 0xFF) << 8) | ((qualifier & 0xFF) << 16);
}

fn copyOptField(dst: []u8, src_opt: ?[*]const u8) void {
    const src = src_opt orelse return;
    @memcpy(dst, src[0..dst.len]);
}

fn fillStandard(storage: *ux.UxSlaveClassStorage, lun: usize, buf: []u8) void {
    const lun_entry = &storage.ux_slave_class_storage_lun[lun];
    buf[ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PERIPHERAL_TYPE] =
        @truncate(lun_entry.ux_slave_class_storage_media_type);
    buf[ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_REMOVABLE_MEDIA] =
        @truncate(lun_entry.ux_slave_class_storage_media_removable_flag);
    if (lun_entry.ux_slave_class_storage_media_type == ux.UX_SLAVE_CLASS_STORAGE_MEDIA_CDROM) {
        buf[inq_off_data_format] = inq_format_cdrom;
        buf[inq_off_addl_len] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM;
    } else {
        buf[inq_off_version] = inq_version_spc2;
        buf[inq_off_data_format] = inq_format_spc;
        buf[inq_off_addl_len] = inq_addl_len_std;
    }
    const v_off = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION;
    const p_off = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID;
    const r_off = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION;
    copyOptField(buf[v_off .. v_off + inq_vendor_id_len], storage.ux_slave_class_storage_vendor_id);
    copyOptField(buf[p_off .. p_off + inq_product_id_len], storage.ux_slave_class_storage_product_id);
    copyOptField(buf[r_off .. r_off + inq_product_rev_len], storage.ux_slave_class_storage_product_rev);
}

fn fillVpdPages(buf: []u8) usize {
    buf[inq_off_page_code] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[inq_vpd0_count_off] = inq_vpd0_pages;
    buf[inq_vpd0_first_off] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[inq_vpd0_second_off] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL;
    return inq_vpd0_len;
}

fn fillSerial(storage: *ux.UxSlaveClassStorage, buf: []u8) usize {
    std.mem.writeInt(u16, buf[0..2], ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL, .big);
    std.mem.writeInt(u16, buf[inq_off_version..][0..2], @truncate(inq_serial_len), .big);
    copyOptField(
        buf[inq_vpd_hdr_len .. inq_vpd_hdr_len + inq_serial_len],
        storage.ux_slave_class_storage_product_serial,
    );
    return inq_serial_resp_len;
}

fn rejectInquiry(
    storage: *ux.UxSlaveClassStorage,
    lun: usize,
    endpoint_in: ?*ux.UxSlaveEndpoint,
    ops: InquiryOps,
) u32 {
    _ = ops.stall(endpoint_in);
    storage.ux_slave_class_storage_lun[lun].ux_slave_class_storage_request_sense_status =
        senseStatus(inq_sense_illegal, inq_sense_asc_field, inq_sense_ascq);
    storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_FAILED;
    return ux.UX_ERROR;
}

fn sendInquiry(
    storage: *ux.UxSlaveClassStorage,
    endpoint_in: ?*ux.UxSlaveEndpoint,
    transfer_request: *ux.UxSlaveTransfer,
    inquiry_length: usize,
    ops: InquiryOps,
) void {
    const status: u32 = ops.transfer(
        transfer_request,
        inquiry_length,
        storage.ux_slave_class_storage_host_length,
    );
    if (status == ux.UX_SUCCESS) {
        if (storage.ux_slave_class_storage_host_length > inquiry_length) {
            storage.ux_slave_class_storage_csw_residue =
                storage.ux_slave_class_storage_host_length - inquiry_length;
            _ = ops.stall(endpoint_in);
        }
    }
    storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_PASSED;
}

/// Handle a SCSI INQUIRY command (`0x12`) with SPC-2 standard and VPD pages.
pub fn handleInquiry(
    storage: *ux.UxSlaveClassStorage,
    lun: usize,
    endpoint_in: *ux.UxSlaveEndpoint,
    endpoint_out: ?*ux.UxSlaveEndpoint,
    cbwcb: []const u8,
    ops: InquiryOps,
) u32 {
    const transfer_request = &endpoint_in.ux_slave_endpoint_transfer_request;

    if (storage.ux_slave_class_storage_host_length != 0 and
        (storage.ux_slave_class_storage_cbw_flags & inq_dir_in_bit) == 0)
    {
        _ = ops.stall(endpoint_out);
        storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR;
        return ux.UX_ERROR;
    }

    const buf_ptr = transfer_request.ux_slave_transfer_request_data_pointer orelse return ux.UX_ERROR;
    const buf = buf_ptr[0..ux.UX_SLAVE_REQUEST_DATA_MAX_LENGTH];
    @memset(buf, 0);

    var inquiry_length: usize = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH;
    if ((cbwcb[inq_cdb_off_evpd] & inq_cdb_evpd_bit) == 0) {
        fillStandard(storage, lun, buf);
    } else if (cbwcb[ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE] == ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD) {
        inquiry_length = fillVpdPages(buf);
    } else if (cbwcb[ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE] == ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL) {
        inquiry_length = fillSerial(storage, buf);
    } else {
        return rejectInquiry(storage, lun, endpoint_in, ops);
    }

    if (storage.ux_slave_class_storage_host_length != 0) {
        sendInquiry(storage, endpoint_in, transfer_request, inquiry_length, ops);
    } else {
        storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_PASSED;
    }
    return ux.UX_SUCCESS;
}

test {
    _ = usbx_inquiry_tests;
}

const usbx_inquiry_tests = struct {
    const inq = @import("ux_device_class_storage_inquiry.zig");

    var mock_stall_calls: u32 = 0;
    var mock_last_stalled_ep: ?*ux.UxSlaveEndpoint = null;
    var mock_stack_xfer_calls: u32 = 0;
    var mock_last_stack_xfer_len: usize = 0;

    fn mockEndpointStall(ep: ?*ux.UxSlaveEndpoint) u32 {
        mock_stall_calls += 1;
        mock_last_stalled_ep = ep;
        return ux.UX_SUCCESS;
    }

    fn mockTransferRequest(tr: ?*ux.UxSlaveTransfer, len: usize, _: usize) u32 {
        mock_stack_xfer_calls += 1;
        mock_last_stack_xfer_len = len;
        tr.?.ux_slave_transfer_request_actual_length = len;
        return ux.UX_SUCCESS;
    }

    const mock_inq_ops: inq.InquiryOps = .{
        .stall = mockEndpointStall,
        .transfer = mockTransferRequest,
    };

    test "ux_device_class_storage_inquiry handles SPC-2 standard, VPD 0x00, VPD 0x80, and rejects bad requests" {
        mock_stall_calls = 0;
        mock_last_stalled_ep = null;
        mock_stack_xfer_calls = 0;
        mock_last_stack_xfer_len = 0;

        var vendor_id: [8]u8 = "RA8D2   ".*;
        var product_id: [16]u8 = "USBX MSC DRIVE  ".*;
        var product_rev: [4]u8 = "0100".*;
        var product_serial: [20]u8 = "SER12345678901234567".*;
        var storage: ux.UxSlaveClassStorage = .{};
        storage.ux_slave_class_storage_vendor_id = &vendor_id;
        storage.ux_slave_class_storage_product_id = &product_id;
        storage.ux_slave_class_storage_product_rev = &product_rev;
        storage.ux_slave_class_storage_product_serial = &product_serial;
        storage.ux_slave_class_storage_lun[1].ux_slave_class_storage_media_type = 0;
        storage.ux_slave_class_storage_lun[1].ux_slave_class_storage_media_removable_flag = 0x80;
        storage.ux_slave_class_storage_cbw_flags = 0x80;
        storage.ux_slave_class_storage_host_length = 36;

        var buf: [ux.UX_SLAVE_REQUEST_DATA_MAX_LENGTH]u8 = @splat(0xAA);
        var ep_in: ux.UxSlaveEndpoint = .{};
        var ep_out: ux.UxSlaveEndpoint = .{};
        ep_in.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &buf;

        // Standard INQUIRY on LUN 1 -> SPC-2 version 0x04, response format 0x02.
        var cdb: [6]u8 = .{ 0x12, 0x00, 0x00, 0x00, 36, 0x00 };
        try std.testing.expectEqual(ux.UX_SUCCESS, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(@as(u8, 0x04), buf[2]);
        try std.testing.expectEqual(@as(u8, 0x02), buf[3]);
        try std.testing.expectEqual(@as(usize, 36), mock_last_stack_xfer_len);

        // VPD page 0x00 -> lists pages 0x00 and 0x80 (6 bytes, short host length -> residue + IN stall).
        cdb = .{ 0x12, 0x01, 0x00, 0x00, 36, 0x00 };
        try std.testing.expectEqual(ux.UX_SUCCESS, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(@as(u8, 2), buf[3]);
        try std.testing.expectEqual(@as(u8, 0x00), buf[4]);
        try std.testing.expectEqual(@as(u8, 0x80), buf[5]);
        try std.testing.expectEqual(@as(usize, 30), storage.ux_slave_class_storage_csw_residue);
        try std.testing.expectEqual(@as(u32, 1), mock_stall_calls);

        // VPD page 0x80 -> 24-byte unit serial.
        storage.ux_slave_class_storage_host_length = 24;
        cdb = .{ 0x12, 0x01, 0x80, 0x00, 24, 0x00 };
        try std.testing.expectEqual(ux.UX_SUCCESS, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(@as(usize, 24), mock_last_stack_xfer_len);
        try std.testing.expectEqualSlices(u8, "SER12345678901234567", buf[4..24]);

        // Invalid VPD page -> ILLEGAL REQUEST sense code + CSW_FAILED.
        cdb = .{ 0x12, 0x01, 0x99, 0x00, 24, 0x00 };
        try std.testing.expectEqual(ux.UX_ERROR, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(ux.UX_SLAVE_CLASS_STORAGE_CSW_FAILED, storage.ux_slave_class_storage_csw_status);
        try std.testing.expectEqual(@as(usize, 0x00012605), storage.ux_slave_class_storage_lun[1].ux_slave_class_storage_request_sense_status);

        // Direction bit clear with host_length > 0 -> PHASE_ERROR + OUT stall.
        storage.ux_slave_class_storage_cbw_flags = 0x00;
        try std.testing.expectEqual(ux.UX_ERROR, inq.handleInquiry(&storage, 1, &ep_in, &ep_out, &cdb, mock_inq_ops));
        try std.testing.expectEqual(ux.UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR, storage.ux_slave_class_storage_csw_status);
    }
};
