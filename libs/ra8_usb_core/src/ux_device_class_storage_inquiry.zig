//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPC-correct SCSI INQUIRY override for the USBX device storage class
//! (replaces vendored `ux_device_class_storage_inquiry.c`).

const std = @import("std");
const ux = @import("ux_compat_types");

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
const k_inq_vpd0_len: c_ulong = 6;
const k_inq_vpd_hdr_len: usize = 4;
const k_inq_serial_len: c_ulong = 20;
const k_inq_vendor_id_len: c_ulong = 8;
const k_inq_product_id_len: c_ulong = 16;
const k_inq_product_rev_len: c_ulong = 4;
const k_inq_serial_resp_len: c_ulong = 24;
const k_inq_dir_in_bit: u8 = 0x80;
const k_inq_sense_illegal: u32 = 0x05;
const k_inq_sense_asc_field: u32 = 0x26;
const k_inq_sense_ascq: u32 = 0x01;

fn senseStatus(key: u32, code: u32, qualifier: u32) c_ulong {
    return (key & 0xFF) | ((code & 0xFF) << 8) | ((qualifier & 0xFF) << 16);
}

fn fillStandard(storage: *ux.UxSlaveClassStorage, lun: c_ulong, buf: [*]u8) void {
    const lun_idx: usize = @intCast(lun);
    const lun_entry = &storage.ux_slave_class_storage_lun[lun_idx];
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
    ux._ux_utility_memory_copy(
        buf + ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION,
        storage.ux_slave_class_storage_vendor_id,
        k_inq_vendor_id_len,
    );
    ux._ux_utility_memory_copy(
        buf + ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID,
        storage.ux_slave_class_storage_product_id,
        k_inq_product_id_len,
    );
    ux._ux_utility_memory_copy(
        buf + ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION,
        storage.ux_slave_class_storage_product_rev,
        k_inq_product_rev_len,
    );
}

fn fillVpdPages(buf: [*]u8) c_ulong {
    buf[k_inq_off_page_code] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[k_inq_vpd0_count_off] = k_inq_vpd0_pages;
    buf[k_inq_vpd0_first_off] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
    buf[k_inq_vpd0_second_off] = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL;
    return k_inq_vpd0_len;
}

fn fillSerial(storage: *ux.UxSlaveClassStorage, buf: [*]u8) c_ulong {
    ux._ux_utility_short_put_big_endian(buf, ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL);
    ux._ux_utility_short_put_big_endian(buf + k_inq_off_version, @truncate(k_inq_serial_len));
    ux._ux_utility_memory_copy(
        buf + k_inq_vpd_hdr_len,
        storage.ux_slave_class_storage_product_serial,
        k_inq_serial_len,
    );
    return k_inq_serial_resp_len;
}

fn rejectInquiry(
    storage: *ux.UxSlaveClassStorage,
    lun: c_ulong,
    endpoint_in: ?*ux.UxSlaveEndpoint,
) c_uint {
    _ = ux._ux_device_stack_endpoint_stall(endpoint_in);
    const lun_idx: usize = @intCast(lun);
    storage.ux_slave_class_storage_lun[lun_idx].ux_slave_class_storage_request_sense_status =
        senseStatus(k_inq_sense_illegal, k_inq_sense_asc_field, k_inq_sense_ascq);
    storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_FAILED;
    return ux.UX_ERROR;
}

fn sendInquiry(
    storage: *ux.UxSlaveClassStorage,
    endpoint_in: ?*ux.UxSlaveEndpoint,
    transfer_request: *ux.UxSlaveTransfer,
    inquiry_length: c_ulong,
) void {
    const status: c_uint = ux._ux_device_stack_transfer_request(
        transfer_request,
        inquiry_length,
        storage.ux_slave_class_storage_host_length,
    );
    if (status == ux.UX_SUCCESS) {
        if (storage.ux_slave_class_storage_host_length > inquiry_length) {
            storage.ux_slave_class_storage_csw_residue =
                storage.ux_slave_class_storage_host_length - inquiry_length;
            _ = ux._ux_device_stack_endpoint_stall(endpoint_in);
        }
    }
    storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_PASSED;
}

/// Handle a SCSI INQUIRY command (`0x12`) with SPC-2 standard and VPD pages.
pub export fn _ux_device_class_storage_inquiry(
    storage_opt: ?*ux.UxSlaveClassStorage,
    lun: c_ulong,
    endpoint_in_opt: ?*ux.UxSlaveEndpoint,
    endpoint_out_opt: ?*ux.UxSlaveEndpoint,
    cbwcb_opt: ?[*]u8,
) callconv(.c) c_uint {
    const storage = storage_opt orelse return ux.UX_ERROR;
    const endpoint_in = endpoint_in_opt orelse return ux.UX_ERROR;
    const cbwcb = cbwcb_opt orelse return ux.UX_ERROR;
    const transfer_request = &endpoint_in.ux_slave_endpoint_transfer_request;

    if (storage.ux_slave_class_storage_host_length != 0 and
        (storage.ux_slave_class_storage_cbw_flags & k_inq_dir_in_bit) == 0)
    {
        _ = ux._ux_device_stack_endpoint_stall(endpoint_out_opt);
        storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR;
        return ux.UX_ERROR;
    }

    const buf = transfer_request.ux_slave_transfer_request_data_pointer orelse return ux.UX_ERROR;
    ux._ux_utility_memory_set(buf, 0, ux.UX_SLAVE_REQUEST_DATA_MAX_LENGTH);

    var inquiry_length: c_ulong = ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH;
    if ((cbwcb[k_inq_cdb_off_evpd] & k_inq_cdb_evpd_bit) == 0) {
        fillStandard(storage, lun, buf);
    } else if (cbwcb[ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE] == ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD) {
        inquiry_length = fillVpdPages(buf);
    } else if (cbwcb[ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE] == ux.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL) {
        inquiry_length = fillSerial(storage, buf);
    } else {
        return rejectInquiry(storage, lun, endpoint_in);
    }

    if (storage.ux_slave_class_storage_host_length != 0) {
        sendInquiry(storage, endpoint_in, transfer_request, inquiry_length);
    } else {
        storage.ux_slave_class_storage_csw_status = ux.UX_SLAVE_CLASS_STORAGE_CSW_PASSED;
    }
    return ux.UX_SUCCESS;
}
