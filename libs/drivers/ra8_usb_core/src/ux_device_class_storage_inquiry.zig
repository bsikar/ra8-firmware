//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPC-correct SCSI INQUIRY handler for the USBX device storage class
//! (replaces vendored `ux_device_class_storage_inquiry.c`).

const std = @import("std");
const ux = @import("usb_types");

pub const InquiryOps = struct {
    stall: *const fn (?*ux.UxSlaveEndpoint) u32,
    transfer: *const fn (?*ux.UxSlaveTransfer, usize, usize) u32,
};

const k_inq_cdb_off_evpd: usize = 1;
const k_inq_cdb_evpd_bit: u8 = 0x01;
const k_inq_off_page_code: usize = 1;
const k_inq_off_version: usize = 2;
const k_inq_off_data_format: usize = 3;
const k_inq_off_addl_len: usize = 4;
const k_inq_version_spc2: u8 = 0x04;
const k_inq_format_spc: u8 = 0x02;
const k_inq_format_cdrom: u8 = 0x32;
const k_inq_addl_len_std: u8 = 0x1F;
const k_inq_vpd0_count_off: usize = 3;
const k_inq_vpd0_first_off: usize = 4;
const k_inq_vpd0_second_off: usize = 5;
const k_inq_vpd0_pages: u8 = 2;
const k_inq_vpd0_len: usize = 6;
const k_inq_vpd_hdr_len: usize = 4;
const k_inq_serial_len: usize = 20;
const k_inq_vendor_id_len: usize = 8;
const k_inq_product_id_len: usize = 16;
const k_inq_product_rev_len: usize = 4;
const k_inq_serial_resp_len: usize = 24;
const k_inq_dir_in_bit: u8 = 0x80;
const k_inq_sense_illegal: u32 = 0x05;
const k_inq_sense_asc_field: u32 = 0x26;
const k_inq_sense_ascq: u32 = 0x01;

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
        buf[k_inq_off_data_format] = k_inq_format_cdrom;
        buf[k_inq_off_addl_len] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM;
    } else {
        buf[k_inq_off_version] = k_inq_version_spc2;
        buf[k_inq_off_data_format] = k_inq_format_spc;
        buf[k_inq_off_addl_len] = k_inq_addl_len_std;
    }
    const v_off = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION;
    const p_off = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID;
    const r_off = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION;
    copyOptField(buf[v_off .. v_off + k_inq_vendor_id_len], storage.ux_slave_class_storage_vendor_id);
    copyOptField(buf[p_off .. p_off + k_inq_product_id_len], storage.ux_slave_class_storage_product_id);
    copyOptField(buf[r_off .. r_off + k_inq_product_rev_len], storage.ux_slave_class_storage_product_rev);
}

fn fillVpdPages(buf: []u8) usize {
    buf[k_inq_off_page_code] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[k_inq_vpd0_count_off] = k_inq_vpd0_pages;
    buf[k_inq_vpd0_first_off] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[k_inq_vpd0_second_off] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL;
    return k_inq_vpd0_len;
}

fn fillSerial(storage: *ux.UxSlaveClassStorage, buf: []u8) usize {
    std.mem.writeInt(u16, buf[0..2], ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL, .big);
    std.mem.writeInt(u16, buf[k_inq_off_version..][0..2], @truncate(k_inq_serial_len), .big);
    copyOptField(
        buf[k_inq_vpd_hdr_len .. k_inq_vpd_hdr_len + k_inq_serial_len],
        storage.ux_slave_class_storage_product_serial,
    );
    return k_inq_serial_resp_len;
}

fn rejectInquiry(
    storage: *ux.UxSlaveClassStorage,
    lun: usize,
    endpoint_in: ?*ux.UxSlaveEndpoint,
    ops: InquiryOps,
) u32 {
    _ = ops.stall(endpoint_in);
    storage.ux_slave_class_storage_lun[lun].ux_slave_class_storage_request_sense_status =
        senseStatus(k_inq_sense_illegal, k_inq_sense_asc_field, k_inq_sense_ascq);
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
        (storage.ux_slave_class_storage_cbw_flags & k_inq_dir_in_bit) == 0)
    {
        _ = ops.stall(endpoint_out);
        storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR;
        return ux.UX_ERROR;
    }

    const buf_ptr = transfer_request.ux_slave_transfer_request_data_pointer orelse return ux.UX_ERROR;
    const buf = buf_ptr[0..ux.UX_SLAVE_REQUEST_DATA_MAX_LENGTH];
    @memset(buf, 0);

    var inquiry_length: usize = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH;
    if ((cbwcb[k_inq_cdb_off_evpd] & k_inq_cdb_evpd_bit) == 0) {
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
