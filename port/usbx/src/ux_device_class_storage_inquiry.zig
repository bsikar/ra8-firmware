//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPC-correct SCSI INQUIRY override for the USBX device storage class
//! (replaces vendored `ux_device_class_storage_inquiry.c`).

const std = @import("std");
pub const c = @import("c");

const is_standalone = @hasDecl(c, "UX_DEVICE_STANDALONE");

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
const k_inq_vpd0_len: c.ULONG = 6;
const k_inq_vpd_hdr_len: usize = 4;
const k_inq_serial_len: c.ULONG = 20;
const k_inq_vendor_id_len: c.ULONG = 8;
const k_inq_product_id_len: c.ULONG = 16;
const k_inq_product_rev_len: c.ULONG = 4;
const k_inq_serial_resp_len: c.ULONG = 24;
const k_inq_dir_in_bit: u8 = 0x80;
const k_inq_sense_illegal: u32 = 0x05;
const k_inq_sense_asc_field: u32 = 0x26;
const k_inq_sense_ascq: u32 = 0x01;

fn senseStatus(key: u32, code: u32, qualifier: u32) c.ULONG {
    return (key & 0xFF) | ((code & 0xFF) << 8) | ((qualifier & 0xFF) << 16);
}

fn fillStandard(storage: [*c]c.UX_SLAVE_CLASS_STORAGE, lun: c.ULONG, buf: [*c]c.UCHAR) void {
    const lun_idx: usize = @intCast(lun);
    const lun_entry = &storage.*.ux_slave_class_storage_lun[lun_idx];
    buf[c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PERIPHERAL_TYPE] =
        @truncate(lun_entry.*.ux_slave_class_storage_media_type);
    buf[c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_REMOVABLE_MEDIA] =
        @truncate(lun_entry.*.ux_slave_class_storage_media_removable_flag);
    if (lun_entry.*.ux_slave_class_storage_media_type == c.UX_SLAVE_CLASS_STORAGE_MEDIA_CDROM) {
        buf[k_inq_off_data_format] = k_inq_format_cdrom;
        buf[k_inq_off_addl_len] = c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM;
    } else {
        buf[k_inq_off_version] = k_inq_version_spc2;
        buf[k_inq_off_data_format] = k_inq_format_spc;
        buf[k_inq_off_addl_len] = k_inq_addl_len_std;
    }
    c._ux_utility_memory_copy(
        buf + c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION,
        storage.*.ux_slave_class_storage_vendor_id,
        k_inq_vendor_id_len,
    );
    c._ux_utility_memory_copy(
        buf + c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID,
        storage.*.ux_slave_class_storage_product_id,
        k_inq_product_id_len,
    );
    c._ux_utility_memory_copy(
        buf + c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION,
        storage.*.ux_slave_class_storage_product_rev,
        k_inq_product_rev_len,
    );
}

fn fillVpdPages(buf: [*c]c.UCHAR) c.ULONG {
    buf[k_inq_off_page_code] = c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[k_inq_vpd0_count_off] = k_inq_vpd0_pages;
    buf[k_inq_vpd0_first_off] = c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[k_inq_vpd0_second_off] = c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL;
    return k_inq_vpd0_len;
}

fn fillSerial(storage: [*c]c.UX_SLAVE_CLASS_STORAGE, buf: [*c]c.UCHAR) c.ULONG {
    c._ux_utility_short_put_big_endian(buf, c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL);
    c._ux_utility_short_put_big_endian(buf + k_inq_off_version, @truncate(k_inq_serial_len));
    c._ux_utility_memory_copy(
        buf + k_inq_vpd_hdr_len,
        storage.*.ux_slave_class_storage_product_serial,
        k_inq_serial_len,
    );
    return k_inq_serial_resp_len;
}

fn rejectInquiry(
    storage: [*c]c.UX_SLAVE_CLASS_STORAGE,
    lun: c.ULONG,
    endpoint_in: [*c]c.UX_SLAVE_ENDPOINT,
) c.UINT {
    if (comptime !is_standalone) {
        _ = c._ux_device_stack_endpoint_stall(endpoint_in);
    }
    const lun_idx: usize = @intCast(lun);
    storage.*.ux_slave_class_storage_lun[lun_idx].ux_slave_class_storage_request_sense_status =
        senseStatus(k_inq_sense_illegal, k_inq_sense_asc_field, k_inq_sense_ascq);
    storage.*.ux_slave_class_storage_csw_status = c.UX_SLAVE_CLASS_STORAGE_CSW_FAILED;
    return c.UX_ERROR;
}

fn sendInquiry(
    storage: [*c]c.UX_SLAVE_CLASS_STORAGE,
    endpoint_in: [*c]c.UX_SLAVE_ENDPOINT,
    transfer_request: [*c]c.UX_SLAVE_TRANSFER,
    inquiry_length: c.ULONG,
) void {
    if (comptime is_standalone) {
        storage.*.ux_device_class_storage_state = c.UX_DEVICE_CLASS_STORAGE_STATE_TRANS_START;
        storage.*.ux_device_class_storage_cmd_state = c.UX_DEVICE_CLASS_STORAGE_CMD_READ;
        storage.*.ux_device_class_storage_transfer = transfer_request;
        storage.*.ux_device_class_storage_device_length = inquiry_length;
        storage.*.ux_device_class_storage_data_length = inquiry_length;
        storage.*.ux_device_class_storage_data_count = 0;
    } else {
        if (inquiry_length != 0) {
            _ = c._ux_device_stack_transfer_request(transfer_request, inquiry_length, inquiry_length);
        }
        if (storage.*.ux_slave_class_storage_host_length != inquiry_length) {
            storage.*.ux_slave_class_storage_csw_residue =
                storage.*.ux_slave_class_storage_host_length - inquiry_length;
            _ = c._ux_device_stack_endpoint_stall(endpoint_in);
        }
    }
}

/// SCSI INQUIRY command handler overriding vendored `ux_device_class_storage_inquiry.c`.
pub export fn _ux_device_class_storage_inquiry(
    storage: [*c]c.UX_SLAVE_CLASS_STORAGE,
    lun: c.ULONG,
    endpoint_in: [*c]c.UX_SLAVE_ENDPOINT,
    endpoint_out: [*c]c.UX_SLAVE_ENDPOINT,
    cbwcb: [*c]c.UCHAR,
) callconv(.c) c.UINT {
    comptime {
        std.debug.assert(c.UX_SLAVE_REQUEST_DATA_MAX_LENGTH >= k_inq_serial_resp_len);
    }

    if (comptime !is_standalone) {
        if (storage.*.ux_slave_class_storage_host_length != 0) {
            if ((storage.*.ux_slave_class_storage_cbw_flags & k_inq_dir_in_bit) == 0) {
                _ = c._ux_device_stack_endpoint_stall(endpoint_out);
                storage.*.ux_slave_class_storage_csw_status = c.UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR;
                return c.UX_ERROR;
            }
        }
    }

    const transfer_request: [*c]c.UX_SLAVE_TRANSFER = &endpoint_in.*.ux_slave_endpoint_transfer_request;
    const buf: [*c]c.UCHAR = transfer_request.*.ux_slave_transfer_request_data_pointer;
    const evpd: u8 = cbwcb[k_inq_cdb_off_evpd] & k_inq_cdb_evpd_bit;
    const page: c.UCHAR = cbwcb[c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE];
    var inquiry_length: c.ULONG = storage.*.ux_slave_class_storage_host_length;

    c._ux_utility_memory_set(buf, 0, c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH);
    storage.*.ux_slave_class_storage_csw_status = c.UX_SLAVE_CLASS_STORAGE_CSW_PASSED;

    var response_length: c.ULONG = 0;
    if (evpd == 0) {
        if (page != c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD) {
            return rejectInquiry(storage, lun, endpoint_in);
        }
        fillStandard(storage, lun, buf);
        response_length = c.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH;
    } else if (page == c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD) {
        response_length = fillVpdPages(buf);
    } else if (page == c.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL) {
        response_length = fillSerial(storage, buf);
    } else {
        return rejectInquiry(storage, lun, endpoint_in);
    }

    if (inquiry_length > response_length) {
        inquiry_length = response_length;
    }

    sendInquiry(storage, endpoint_in, transfer_request, inquiry_length);
    return c.UX_SUCCESS;
}
