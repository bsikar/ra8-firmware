//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-testable `usb_types` mirror with injectable `fw_rtos` sync/thread hooks.

const base = @import("usb_types.zig");

pub const status_ok = base.status_ok;
pub const status_error = base.status_error;
pub const status_not_supported = base.status_not_supported;
pub const status_transfer_error = base.status_transfer_error;
pub const rtos_ok = base.rtos_ok;
pub const rtos_err = base.rtos_err;

pub const no_wait = base.no_wait;
pub const wait_forever = base.wait_forever;
pub const controller_unknown = base.controller_unknown;
pub const periodic_rate_hz = base.periodic_rate_hz;
pub const control_transfer_timeout_ticks = base.control_transfer_timeout_ticks;
pub const device_descriptor_entries = base.device_descriptor_entries;
pub const request_data_max_len = base.request_data_max_len;

pub const dcd_status_uninitialized = base.dcd_status_uninitialized;
pub const dcd_status_operational = base.dcd_status_operational;
pub const dcd_status_halted = base.dcd_status_halted;

pub const device_state_reset = base.device_state_reset;
pub const device_state_attached = base.device_state_attached;
pub const device_state_addressed = base.device_state_addressed;
pub const device_state_configured = base.device_state_configured;
pub const device_state_suspended = base.device_state_suspended;
pub const speed_full = base.speed_full;
pub const speed_high = base.speed_high;
pub const endpoint_reset = base.endpoint_reset;
pub const transfer_phase_data_in = base.transfer_phase_data_in;
pub const transfer_phase_data_out = base.transfer_phase_data_out;

pub const dcd_cmd_disable_controller = base.dcd_cmd_disable_controller;
pub const dcd_cmd_get_frame_number = base.dcd_cmd_get_frame_number;
pub const dcd_cmd_transfer_request = base.dcd_cmd_transfer_request;
pub const dcd_cmd_transfer_abort = base.dcd_cmd_transfer_abort;
pub const dcd_cmd_create_endpoint = base.dcd_cmd_create_endpoint;
pub const dcd_cmd_destroy_endpoint = base.dcd_cmd_destroy_endpoint;
pub const dcd_cmd_reset_endpoint = base.dcd_cmd_reset_endpoint;
pub const dcd_cmd_set_device_address = base.dcd_cmd_set_device_address;
pub const dcd_cmd_isr_pending = base.dcd_cmd_isr_pending;
pub const dcd_cmd_change_state = base.dcd_cmd_change_state;
pub const dcd_cmd_stall_endpoint = base.dcd_cmd_stall_endpoint;
pub const dcd_cmd_endpoint_status = base.dcd_cmd_endpoint_status;

pub const storage_media_fat_disk = base.storage_media_fat_disk;
pub const storage_media_cdrom = base.storage_media_cdrom;
pub const storage_media_is_removable = base.storage_media_is_removable;
pub const storage_inquiry_off_peripheral_type = base.storage_inquiry_off_peripheral_type;
pub const storage_inquiry_off_removable = base.storage_inquiry_off_removable;
pub const storage_inquiry_off_vendor_id = base.storage_inquiry_off_vendor_id;
pub const storage_inquiry_off_product_id = base.storage_inquiry_off_product_id;
pub const storage_inquiry_off_product_rev = base.storage_inquiry_off_product_rev;
pub const storage_inquiry_std_len = base.storage_inquiry_std_len;
pub const storage_inquiry_cdrom_addl_len = base.storage_inquiry_cdrom_addl_len;
pub const storage_inquiry_off_page_code = base.storage_inquiry_off_page_code;
pub const storage_inquiry_page_standard = base.storage_inquiry_page_standard;
pub const storage_inquiry_page_serial = base.storage_inquiry_page_serial;
pub const storage_csw_passed = base.storage_csw_passed;
pub const storage_csw_failed = base.storage_csw_failed;
pub const storage_csw_phase_error = base.storage_csw_phase_error;
pub const storage_cmd_read = base.storage_cmd_read;
pub const storage_state_trans_start = base.storage_state_trans_start;

pub const hid_report_type_input = base.hid_report_type_input;
pub const dfu_media_status_ok = base.dfu_media_status_ok;
pub const dfu_media_status_error = base.dfu_media_status_error;
pub const dfu_notify_end_download = base.dfu_notify_end_download;
pub const dfu_cap_can_download = base.dfu_cap_can_download;
pub const dfu_cap_can_upload = base.dfu_cap_can_upload;

pub const class_cmd_initialize = base.class_cmd_initialize;
pub const class_cmd_query = base.class_cmd_query;
pub const class_cmd_change = base.class_cmd_change;
pub const class_cmd_activate = base.class_cmd_activate;
pub const class_cmd_deactivate = base.class_cmd_deactivate;
pub const class_cmd_request = base.class_cmd_request;
pub const class_cmd_uninitialize = base.class_cmd_uninitialize;

pub const max_interfaces = base.max_interfaces;
pub const max_storage_lun = base.max_storage_lun;
pub const max_class_name_len = base.max_class_name_len;
pub const class_thread_priority = base.class_thread_priority;

pub const RtosSemaphore = base.RtosSemaphore;
pub const RtosThread = base.RtosThread;
pub const ThreadEntryFn = base.ThreadEntryFn;
pub const RtosOps = base.RtosOps;
pub const setRtosOps = base.setRtosOps;
pub const resetRtosOps = base.resetRtosOps;
pub const semCreate = base.semCreate;
pub const semDelete = base.semDelete;
pub const semGive = base.semGive;
pub const semTake = base.semTake;
pub const threadCreate = base.threadCreate;
pub const threadTerminate = base.threadTerminate;
pub const threadSleep = base.threadSleep;

pub const EndpointDescriptor = base.EndpointDescriptor;
pub const DeviceDescriptor = base.DeviceDescriptor;
pub const ConfigurationDescriptor = base.ConfigurationDescriptor;
pub const InterfaceDescriptor = base.InterfaceDescriptor;
pub const Transfer = base.Transfer;
pub const Endpoint = base.Endpoint;
pub const Interface = base.Interface;
pub const ClassCommand = base.ClassCommand;
pub const ClassEntryFn = base.ClassEntryFn;
pub const Class = base.Class;
pub const DcdFunction = base.DcdFunction;
pub const Dcd = base.Dcd;
pub const Device = base.Device;
pub const DeviceSystem = base.DeviceSystem;
pub const CdcAcmConfig = base.CdcAcmConfig;
pub const HidEvent = base.HidEvent;
pub const HidConfig = base.HidConfig;
pub const StorageLunConfig = base.StorageLunConfig;
pub const StorageConfig = base.StorageConfig;
pub const StorageInstance = base.StorageInstance;
pub const DfuConfig = base.DfuConfig;
pub const device_descriptor_structure = base.device_descriptor_structure;
pub const parseDescriptor = base.parseDescriptor;
