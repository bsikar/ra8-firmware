//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig USB protocol constants and ABI-matching test structs for
//! `tests/usb/tests/*` (zero `extern fn`, zero `export fn`).

const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");

// ---- Core USB device states ----------------------------------------------
pub const dev_state_powered: u8 = 0;
pub const dev_state_default: u8 = 1;
pub const dev_state_address: u8 = 2;
pub const dev_state_configured: u8 = 3;
pub const dev_state_suspended: u8 = 4;

// ---- CDC -----------------------------------------------------------------
pub const cdc_intr_max_packet: u16 = 8;
pub const cdc_req_set_line_coding: u8 = 0x20;
pub const cdc_req_get_line_coding: u8 = 0x21;
pub const cdc_req_set_control_line_state: u8 = 0x22;
pub const cdc_line_state_dtr: u16 = 0x0001;
pub const cdc_line_state_rts: u16 = 0x0002;

pub const CdcLineCoding = hal.usb.CdcLineCoding;

// ---- HMSC ----------------------------------------------------------------
pub const hmsc_csw_status_passed: u8 = 0x00;
pub const hmsc_csw_status_failed: u8 = 0x01;
pub const hmsc_csw_status_phase_error: u8 = 0x02;

pub const HmscInquiryResponse = hal.usb.HmscInquiryResponse;

// ---- PAUD ----------------------------------------------------------------
pub const paud_req_set_cur: u8 = 0x01;
pub const paud_req_get_cur: u8 = 0x81;
pub const paud_req_set_min: u8 = 0x02;
pub const paud_req_get_min: u8 = 0x82;
pub const paud_req_set_max: u8 = 0x03;
pub const paud_req_get_max: u8 = 0x83;
pub const paud_req_set_res: u8 = 0x04;
pub const paud_req_get_res: u8 = 0x84;
pub const paud_req_get_stat: u8 = 0xFF;
pub const paud_ctl_volume: u8 = 0x02;

// ---- PMSC ----------------------------------------------------------------
pub const pmsc_csw_status_passed: u8 = 0x00;
pub const pmsc_csw_status_failed: u8 = 0x01;
pub const pmsc_csw_status_phase_error: u8 = 0x02;
pub const pmsc_inquiry_resp_len: u16 = 36;
pub const pmsc_read_capacity_resp_len: u16 = 8;
pub const pmsc_request_sense_resp_len: u16 = 18;
pub const pmsc_mode_sense_resp_len: u16 = 4;

// ---- Composite -----------------------------------------------------------
pub const composite_max_classes: u8 = 4;
pub const composite_max_ifs: u8 = 16;
pub const composite_class_misc: u8 = 0xEF;
pub const composite_subclass_common: u8 = 0x02;
pub const composite_protocol_iad: u8 = 0x01;

pub const CompositeInitFn = ?*const fn (?*anyopaque) fw_err.Err;
pub const CompositeSetupFn = ?*const fn (?*anyopaque, *const hal.usb.Setup) fw_err.Err;
pub const CompositeCloseFn = ?*const fn (?*anyopaque) fw_err.Err;

pub const CompositeClass = hal.usb.CompositeClass;

// ---- HAUD ----------------------------------------------------------------
pub const HaudDevice = hal.usb.HaudDevice;

// ---- HHID ----------------------------------------------------------------
pub const hhid_report_type_input: u8 = 0x01;
pub const hhid_report_type_output: u8 = 0x02;
pub const hhid_report_type_feature: u8 = 0x03;
pub const hhid_proto_boot: u8 = 0;
pub const hhid_proto_report: u8 = 1;

pub const HhidDevice = hal.usb.HhidDevice;

// ---- HHUB ----------------------------------------------------------------
pub const hhub_feature_port_reset: u16 = 4;
pub const hhub_feature_port_power: u16 = 8;
pub const hhub_feature_c_port_reset: u16 = 20;

pub const HhubDevice = hal.usb.HhubDevice;

// ---- PHID ----------------------------------------------------------------
pub const phid_req_get_report: u8 = 0x01;
pub const phid_req_get_idle: u8 = 0x02;
pub const phid_req_get_protocol: u8 = 0x03;
pub const phid_req_set_report: u8 = 0x09;
pub const phid_req_set_idle: u8 = 0x0A;
pub const phid_req_set_protocol: u8 = 0x0B;
pub const phid_report_type_input: u8 = 0x01;
pub const phid_proto_boot: u8 = 0;
pub const phid_proto_report: u8 = 1;

// ---- PPRN ----------------------------------------------------------------
pub const pprn_req_get_device_id: u8 = 0x00;
pub const pprn_req_get_port_status: u8 = 0x01;
pub const pprn_req_soft_reset: u8 = 0x02;
pub const pprn_status_bit_paper_empty: u8 = 5;
pub const pprn_status_bit_select: u8 = 4;
pub const pprn_status_bit_not_error: u8 = 3;

// ---- PVND ----------------------------------------------------------------
pub const pvnd_class_vendor: u8 = 0xFF;
pub const pvnd_bm_vendor_dev_in: u8 = 0xC0;
pub const pvnd_bm_vendor_dev_out: u8 = 0x40;
pub const pvnd_bm_vendor_iface_in: u8 = 0xC1;
pub const pvnd_bm_vendor_iface_out: u8 = 0x41;
pub const pvnd_bm_vendor_ep_in: u8 = 0xC2;
pub const pvnd_bm_vendor_ep_out: u8 = 0x42;

comptime {
    if (@sizeOf(CdcLineCoding) != 8) @compileError("CdcLineCoding must be 8 bytes");
    if (@sizeOf(HmscInquiryResponse) != 32) @compileError("HmscInquiryResponse must be 32 bytes");
    if (@sizeOf(HhubDevice) != 6) @compileError("HhubDevice must be 6 bytes");
    if (@sizeOf(HaudDevice) != 24) @compileError("HaudDevice must be 24 bytes");
}
