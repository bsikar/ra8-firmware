//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI compatible Eclipse USBX device-stack structures and constants.
//! Matches ILP32 ARM layout invariants assumed by RA8 firmware apps.

const std = @import("std");

pub const is_64 = @sizeOf(usize) == 8;

pub const UX_FALSE: c_uint = 0;
pub const UX_TRUE: c_uint = 1;
pub const UX_SUCCESS: c_uint = 0x00;
pub const UX_NO_TIME_WAIT: c_ulong = 0;
pub const UX_WAIT_FOREVER: c_ulong = 0xFFFF_FFFF;
pub const UX_ERROR: c_uint = 0xFF;
pub const UX_FUNCTION_NOT_SUPPORTED: c_uint = 0x54;
pub const UX_TRANSFER_ERROR: c_uint = 0x55;
pub const UX_CONTROLLER_UNKNOWN: c_uint = 0;
pub const UX_PERIODIC_RATE: c_ulong = 1000;
pub const UX_CONTROL_TRANSFER_TIMEOUT: c_ulong = 1000;
pub const UX_DEVICE_DESCRIPTOR_ENTRIES: c_uint = 14;
pub const UX_SLAVE_REQUEST_DATA_MAX_LENGTH: usize = 4096;

pub const UX_DCD_STATUS_UNINITIALIZED: c_uint = 0;
pub const UX_DCD_STATUS_OPERATIONAL: c_uint = 1;
pub const UX_DCD_STATUS_HALTED: c_uint = 2;

pub const TX_SUCCESS: c_uint = 0;
pub const TX_WAIT_FOREVER: c_ulong = 0xFFFF_FFFF;
pub const UX_DEVICE_RESET: c_ulong = 0;
pub const UX_DEVICE_ATTACHED: c_ulong = 1;
pub const UX_DEVICE_ADDRESSED: c_ulong = 2;
pub const UX_DEVICE_CONFIGURED: c_ulong = 3;
pub const UX_DEVICE_SUSPENDED: c_ulong = 4;
pub const UX_FULL_SPEED_DEVICE: c_ulong = 1;
pub const UX_HIGH_SPEED_DEVICE: c_ulong = 2;
pub const UX_ENDPOINT_RESET: c_ulong = 0;
pub const UX_TRANSFER_PHASE_DATA_IN: c_ulong = 1;
pub const UX_TRANSFER_PHASE_DATA_OUT: c_ulong = 2;

pub const UX_DCD_DISABLE_CONTROLLER: c_uint = 1;
pub const UX_DCD_GET_FRAME_NUMBER: c_uint = 10;
pub const UX_DCD_TRANSFER_REQUEST: c_uint = 12;
pub const UX_DCD_TRANSFER_ABORT: c_uint = 13;
pub const UX_DCD_CREATE_ENDPOINT: c_uint = 14;
pub const UX_DCD_DESTROY_ENDPOINT: c_uint = 15;
pub const UX_DCD_RESET_ENDPOINT: c_uint = 16;
pub const UX_DCD_SET_DEVICE_ADDRESS: c_uint = 17;
pub const UX_DCD_ISR_PENDING: c_uint = 18;
pub const UX_DCD_CHANGE_STATE: c_uint = 19;
pub const UX_DCD_STALL_ENDPOINT: c_uint = 20;
pub const UX_DCD_ENDPOINT_STATUS: c_uint = 21;

pub const UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK: c_ulong = 0x00;
pub const UX_SLAVE_CLASS_STORAGE_MEDIA_CDROM: c_ulong = 0x05;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PERIPHERAL_TYPE: usize = 0;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_REMOVABLE_MEDIA: usize = 1;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION: usize = 8;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID: usize = 16;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION: usize = 32;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH: c_ulong = 36;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM: u8 = 0x5B;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE: usize = 2;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD: u8 = 0x00;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL: u8 = 0x80;
pub const UX_SLAVE_CLASS_STORAGE_CSW_PASSED: c_ulong = 0x00;
pub const UX_SLAVE_CLASS_STORAGE_CSW_FAILED: c_ulong = 0x01;
pub const UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR: c_ulong = 0x02;
pub const UX_DEVICE_CLASS_STORAGE_CMD_READ: u8 = 0x01;
pub const UX_DEVICE_CLASS_STORAGE_STATE_TRANS_START: u8 = 0x01;

pub const UX_SLAVE_CLASS_COMMAND_INITIALIZE: c_uint = 1;
pub const UX_SLAVE_CLASS_COMMAND_QUERY: c_uint = 2;
pub const UX_SLAVE_CLASS_COMMAND_CHANGE: c_uint = 3;
pub const UX_SLAVE_CLASS_COMMAND_ACTIVATE: c_uint = 4;
pub const UX_SLAVE_CLASS_COMMAND_DEACTIVATE: c_uint = 5;
pub const UX_SLAVE_CLASS_COMMAND_REQUEST: c_uint = 6;
pub const UX_SLAVE_CLASS_COMMAND_UNINITIALIZE: c_uint = 7;

pub const UX_MAX_SLAVE_INTERFACES: usize = 16;
pub const UX_MAX_SLAVE_LUN: usize = 2;
pub const UX_MAX_CLASS_NAME_LEN: usize = 63;
pub const UX_THREAD_PRIORITY_CLASS: c_uint = 20;

// ThreadX control-block storage matching 32-bit ARM (28B sem, 176B thread) and 64-bit host.
pub const TxSemaphore = [if (is_64) 12 else 7]c_ulong;
pub const TxThread = [if (is_64) 48 else 44]c_ulong;

pub extern fn _tx_semaphore_create(sem: *TxSemaphore, name: [*:0]u8, initial_count: c_ulong) callconv(.c) c_uint;
pub extern fn _tx_semaphore_delete(sem: *TxSemaphore) callconv(.c) c_uint;
pub extern fn _tx_semaphore_put(sem: *TxSemaphore) callconv(.c) c_uint;
pub extern fn _tx_semaphore_get(sem: *TxSemaphore, wait_option: c_ulong) callconv(.c) c_uint;
pub extern fn _tx_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]u8,
    entry_function: *const fn (c_ulong) callconv(.c) void,
    entry_input: c_ulong,
    stack_start: ?*anyopaque,
    stack_size: c_ulong,
    priority: c_uint,
    preempt_threshold: c_uint,
    time_slice: c_ulong,
    auto_start: c_uint,
) callconv(.c) c_uint;
pub extern fn _tx_thread_terminate(thread_ptr: *TxThread) callconv(.c) c_uint;
pub extern fn _tx_thread_delete(thread_ptr: *TxThread) callconv(.c) c_uint;
pub extern fn _tx_thread_sleep(ticks: c_ulong) callconv(.c) c_uint;

pub const UxEndpointDescriptor = extern struct {
    bLength: u8 = 0,
    bDescriptorType: u8 = 0,
    bEndpointAddress: u8 = 0,
    bmAttributes: u8 = 0,
    wMaxPacketSize: u16 = 0,
    bInterval: u8 = 0,
    _align_size: [1]u8 = .{0},
};

pub const UxDeviceDescriptor = extern struct {
    bLength: u8 = 0,
    bDescriptorType: u8 = 0,
    bcdUSB: u16 = 0,
    bDeviceClass: u8 = 0,
    bDeviceSubClass: u8 = 0,
    bDeviceProtocol: u8 = 0,
    bMaxPacketSize0: u8 = 0,
    idVendor: u16 = 0,
    idProduct: u16 = 0,
    bcdDevice: u16 = 0,
    iManufacturer: u8 = 0,
    iProduct: u8 = 0,
    iSerialNumber: u8 = 0,
    bNumConfigurations: u8 = 0,
    _align_size: [2]u8 = .{ 0, 0 },
};

pub const UxConfigurationDescriptor = extern struct {
    bLength: u8 = 0,
    bDescriptorType: u8 = 0,
    wTotalLength: u16 = 0,
    bNumInterfaces: u8 = 0,
    bConfigurationValue: u8 = 0,
    iConfiguration: u8 = 0,
    bmAttributes: u8 = 0,
    MaxPower: c_ulong = 0,
};

pub const UxInterfaceDescriptor = extern struct {
    bLength: u8 = 0,
    bDescriptorType: u8 = 0,
    bInterfaceNumber: u8 = 0,
    bAlternateSetting: u8 = 0,
    bNumEndpoints: u8 = 0,
    bInterfaceClass: u8 = 0,
    bInterfaceSubClass: u8 = 0,
    bInterfaceProtocol: u8 = 0,
    iInterface: u8 = 0,
    _align_size: [3]u8 = .{ 0, 0, 0 },
};

pub const UxSlaveTransfer = extern struct {
    ux_slave_transfer_request_status: c_ulong = 0,
    ux_slave_transfer_request_type: c_ulong = 0,
    ux_slave_transfer_request_endpoint: ?*UxSlaveEndpoint = null,
    ux_slave_transfer_request_data_pointer: ?[*]u8 = null,
    ux_slave_transfer_request_current_data_pointer: ?[*]u8 = null,
    ux_slave_transfer_request_requested_length: c_ulong = 0,
    ux_slave_transfer_request_actual_length: c_ulong = 0,
    ux_slave_transfer_request_in_transfer_length: c_ulong = 0,
    ux_slave_transfer_request_transfer_length: c_ulong = 0,
    ux_slave_transfer_request_completion_code: c_ulong = 0,
    ux_slave_transfer_request_phase: c_ulong = 0,
    ux_slave_transfer_request_completion_function: ?*const fn (?*UxSlaveTransfer) callconv(.c) void = null,
    ux_slave_transfer_request_semaphore: TxSemaphore = std.mem.zeroes(TxSemaphore),
    ux_slave_transfer_request_timeout: c_ulong = 0,
    ux_slave_transfer_request_force_zlp: c_ulong = 0,
    ux_slave_transfer_request_setup: [8]u8 = @splat(0),
    ux_slave_transfer_request_status_phase_ignore: c_ulong = 0,
};

pub const UxSlaveEndpoint = extern struct {
    ux_slave_endpoint_status: c_ulong = 0,
    ux_slave_endpoint_state: c_ulong = 0,
    ux_slave_endpoint_ed: ?*anyopaque = null,
    ux_slave_endpoint_descriptor: UxEndpointDescriptor = .{},
    ux_slave_endpoint_next_endpoint: ?*UxSlaveEndpoint = null,
    ux_slave_endpoint_interface: ?*UxSlaveInterface = null,
    ux_slave_endpoint_device: ?*UxSlaveDevice = null,
    ux_slave_endpoint_transfer_request: UxSlaveTransfer = .{},
};

pub const UxSlaveClassCommand = extern struct {
    ux_slave_class_command_request: c_uint = 0,
    ux_slave_class_command_container: ?*anyopaque = null,
    ux_slave_class_command_interface: ?*anyopaque = null,
    ux_slave_class_command_pid: c_uint = 0,
    ux_slave_class_command_vid: c_uint = 0,
    ux_slave_class_command_class: c_uint = 0,
    ux_slave_class_command_subclass: c_uint = 0,
    ux_slave_class_command_protocol: c_uint = 0,
    ux_slave_class_command_class_ptr: ?*UxSlaveClass = null,
    ux_slave_class_command_parameter: ?*anyopaque = null,
    ux_slave_class_command_interface_number: ?*anyopaque = null,
};

pub const ClassEntryFn = *const fn (?*UxSlaveClassCommand) callconv(.c) c_uint;

pub const UxSlaveClass = extern struct {
    ux_slave_class_name: [UX_MAX_CLASS_NAME_LEN + 1]u8 = @splat(0),
    ux_slave_class_status: c_uint = 0,
    ux_slave_class_entry_function: ?ClassEntryFn = null,
    ux_slave_class_instance: ?*anyopaque = null,
    ux_slave_class_client: ?*anyopaque = null,
    ux_slave_class_thread: TxThread = std.mem.zeroes(TxThread),
    ux_slave_class_thread_stack: ?*anyopaque = null,
    ux_slave_class_interface_parameter: ?*anyopaque = null,
    ux_slave_class_interface_number: c_ulong = 0,
    ux_slave_class_configuration_number: c_ulong = 0,
    ux_slave_class_interface: ?*UxSlaveInterface = null,
};

pub const UxSlaveInterface = extern struct {
    ux_slave_interface_status: c_ulong = 0,
    ux_slave_interface_class: ?*UxSlaveClass = null,
    ux_slave_interface_class_instance: ?*anyopaque = null,
    ux_slave_interface_descriptor: UxInterfaceDescriptor = .{},
    ux_slave_interface_next_interface: ?*UxSlaveInterface = null,
    ux_slave_interface_first_endpoint: ?*UxSlaveEndpoint = null,
};

pub const UxSlaveDevice = extern struct {
    ux_slave_device_state: c_ulong = 0,
    ux_slave_device_descriptor: UxDeviceDescriptor = .{},
    ux_slave_device_control_endpoint: UxSlaveEndpoint = .{},
    ux_slave_device_configuration_selected: c_ulong = 0,
    ux_slave_device_configuration_descriptor: UxConfigurationDescriptor = .{},
    ux_slave_device_first_interface: ?*UxSlaveInterface = null,
    ux_slave_device_interfaces_pool: ?[*]UxSlaveInterface = null,
    ux_slave_device_interfaces_pool_number: c_ulong = 0,
    ux_slave_device_endpoints_pool: ?[*]UxSlaveEndpoint = null,
    ux_slave_device_endpoints_pool_number: c_ulong = 0,
    ux_slave_device_power_state: c_ulong = 0,
};

pub const DcdFn = *const fn (?*UxSlaveDcd, c_uint, ?*anyopaque) callconv(.c) c_uint;

pub const UxSlaveDcd = extern struct {
    ux_slave_dcd_status: c_uint = 0,
    ux_slave_dcd_controller_type: c_uint = 0,
    ux_slave_dcd_otg_capabilities: c_uint = 0,
    ux_slave_dcd_irq: c_uint = 0,
    ux_slave_dcd_io: c_ulong = 0,
    ux_slave_dcd_device_address: c_ulong = 0,
    ux_slave_dcd_function: ?DcdFn = null,
    ux_slave_dcd_controller_hardware: ?*anyopaque = null,
};

pub const UxSystemSlave = extern struct {
    ux_system_slave_dcd: UxSlaveDcd = .{},
    ux_system_slave_device: UxSlaveDevice = .{},
    ux_system_slave_device_framework: ?[*]u8 = null,
    ux_system_slave_device_framework_length: c_ulong = 0,
    ux_system_slave_device_framework_full_speed: ?[*]u8 = null,
    ux_system_slave_device_framework_length_full_speed: c_ulong = 0,
    ux_system_slave_device_framework_high_speed: ?[*]u8 = null,
    ux_system_slave_device_framework_length_high_speed: c_ulong = 0,
    ux_system_slave_string_framework: ?[*]u8 = null,
    ux_system_slave_string_framework_length: c_ulong = 0,
    ux_system_slave_language_id_framework: ?[*]u8 = null,
    ux_system_slave_language_id_framework_length: c_ulong = 0,
    ux_system_slave_dfu_framework: ?[*]u8 = null,
    ux_system_slave_dfu_framework_length: c_ulong = 0,
    ux_system_slave_max_class: c_uint = 0,
    ux_system_slave_class_array: ?[*]UxSlaveClass = null,
    ux_system_slave_interface_class_array: [UX_MAX_SLAVE_INTERFACES]?*UxSlaveClass = @splat(null),
    ux_system_slave_speed: c_ulong = 0,
    ux_system_slave_power_state: c_ulong = 0,
    ux_system_slave_remote_wakeup_capability: c_ulong = 0,
    ux_system_slave_remote_wakeup_enabled: c_ulong = 0,
    ux_system_slave_device_dfu_capabilities: c_ulong = 0,
    ux_system_slave_device_dfu_detach_timeout: c_ulong = 0,
    ux_system_slave_device_dfu_transfer_size: c_ulong = 0,
    ux_system_slave_device_dfu_state_machine: c_ulong = 0,
    ux_system_slave_device_dfu_mode: c_ulong = 0,
    ux_system_slave_change_function: ?*const fn (c_ulong) callconv(.c) c_uint = null,
    ux_system_slave_device_vendor_request: c_ulong = 0,
    ux_system_slave_device_vendor_request_function: ?*const fn (c_ulong, c_ulong, c_ulong, c_ulong, ?[*]u8, ?*c_ulong) callconv(.c) c_uint = null,
};

pub const UxSlaveClassCdcAcmParameter = extern struct {
    ux_slave_class_cdc_acm_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_cdc_acm_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_cdc_acm_parameter_change: ?*const fn (?*anyopaque) callconv(.c) void = null,
};

pub const UxSlaveClassHidEvent = extern struct {
    ux_device_class_hid_event_report_id: c_ulong = 0,
    ux_device_class_hid_event_report_type: c_ulong = 0,
    ux_device_class_hid_event_length: c_ulong = 0,
    ux_device_class_hid_event_buffer: [32]u8 = @splat(0),
};

pub const UxSlaveClassHidParameter = extern struct {
    ux_slave_class_hid_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_hid_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_device_class_hid_parameter_report_address: ?[*]u8 = null,
    ux_device_class_hid_parameter_report_id: c_ulong = 0,
    ux_device_class_hid_parameter_report_length: c_ulong = 0,
    ux_device_class_hid_parameter_callback: ?*const fn (?*anyopaque, *UxSlaveClassHidEvent) callconv(.c) c_uint = null,
    ux_device_class_hid_parameter_get_callback: ?*const fn (?*anyopaque, *UxSlaveClassHidEvent) callconv(.c) c_uint = null,
};

pub const UxSlaveClassStorageLun = extern struct {
    ux_slave_class_storage_media_last_lba: c_ulong = 0,
    ux_slave_class_storage_media_block_length: c_ulong = 0,
    ux_slave_class_storage_media_type: c_ulong = 0,
    ux_slave_class_storage_media_removable_flag: c_ulong = 0,
    ux_slave_class_storage_media_read_only_flag: c_ulong = 0,
    ux_slave_class_storage_media_id: c_ulong = 0,
    ux_slave_class_storage_request_sense_status: c_ulong = 0,
    ux_slave_class_storage_disk_status: c_ulong = 0,
    ux_slave_class_storage_last_session_state: c_ulong = 0,
    ux_slave_class_storage_prevent_medium_removal: c_ulong = 0,
    ux_slave_class_storage_medium_loaded_status: c_ulong = 0,
    ux_slave_class_storage_media_read: ?*const fn (?*anyopaque, c_ulong, [*]u8, c_ulong, c_ulong, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_storage_media_write: ?*const fn (?*anyopaque, c_ulong, [*]u8, c_ulong, c_ulong, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_storage_media_flush: ?*const fn (?*anyopaque, c_ulong, c_ulong, c_ulong, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_storage_media_status: ?*const fn (?*anyopaque, c_ulong, c_ulong, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_storage_media_notification: ?*const fn (?*anyopaque, c_ulong, c_ulong, c_ulong, *?[*]u8, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_storage_media_start_stop: ?*const fn (?*anyopaque, c_ulong, c_ulong, c_ulong, c_ulong) callconv(.c) c_uint = null,
};

pub const UxSlaveClassStorageParameter = extern struct {
    ux_slave_class_storage_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_parameter_number_lun: c_ulong = 0,
    ux_slave_class_storage_parameter_lun: [UX_MAX_SLAVE_LUN]UxSlaveClassStorageLun = .{ .{}, .{} },
    ux_slave_class_storage_parameter_vendor_id: ?[*]u8 = null,
    ux_slave_class_storage_parameter_product_id: ?[*]u8 = null,
    ux_slave_class_storage_parameter_product_rev: ?[*]u8 = null,
    ux_slave_class_storage_parameter_product_serial: ?[*]u8 = null,
};

pub const UxSlaveClassStorage = extern struct {
    ux_slave_class_storage_interface: ?*UxSlaveInterface = null,
    ux_slave_class_storage_number_lun: c_ulong = 0,
    ux_slave_class_storage_lun: [UX_MAX_SLAVE_LUN]UxSlaveClassStorageLun = .{ .{}, .{} },
    ux_slave_class_storage_host_length: c_ulong = 0,
    ux_slave_class_storage_cbw_flags: u8 = 0,
    ux_slave_class_storage_cbw_lun: u8 = 0,
    ux_slave_class_storage_reserved: [2]u8 = .{ 0, 0 },
    ux_slave_class_storage_scsi_tag: c_ulong = 0,
    ux_slave_class_storage_csw_residue: c_ulong = 0,
    ux_slave_class_storage_csw_status: c_ulong = 0,
    ux_slave_class_storage_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_vendor_id: ?[*]u8 = null,
    ux_slave_class_storage_product_id: ?[*]u8 = null,
    ux_slave_class_storage_product_rev: ?[*]u8 = null,
    ux_slave_class_storage_product_serial: ?[*]u8 = null,
    ux_device_class_storage_ep_out: ?*UxSlaveEndpoint = null,
    ux_device_class_storage_ep_in: ?*UxSlaveEndpoint = null,
};

pub const UxSlaveClassDfuParameter = extern struct {
    ux_slave_class_dfu_parameter_will_detach: c_ulong = 0,
    ux_slave_class_dfu_parameter_capabilities: c_ulong = 0,
    ux_slave_class_dfu_parameter_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_dfu_parameter_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_dfu_parameter_read: ?*const fn (?*anyopaque, c_ulong, [*]u8, c_ulong, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_dfu_parameter_write: ?*const fn (?*anyopaque, c_ulong, [*]u8, c_ulong, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_dfu_parameter_get_status: ?*const fn (?*anyopaque, *c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_dfu_parameter_notify: ?*const fn (?*anyopaque, c_ulong) callconv(.c) c_uint = null,
    ux_slave_class_dfu_parameter_framework: ?[*]u8 = null,
    ux_slave_class_dfu_parameter_framework_length: c_ulong = 0,
};

comptime {
    if (!is_64) {
        if (@offsetOf(UxSystemSlave, "ux_system_slave_device") != 32) {
            @compileError("ux_system_slave_device must sit at byte offset 32");
        }
        if (@sizeOf(UxSlaveClassStorageLun) != 68) {
            @compileError("UxSlaveClassStorageLun must be 68 bytes");
        }
        if (@offsetOf(UxSlaveClassStorageLun, "ux_slave_class_storage_media_read") != 44) {
            @compileError("UxSlaveClassStorageLun media_read offset must be 44");
        }
        if (@sizeOf(UxSlaveClassStorageParameter) != 164) {
            @compileError("UxSlaveClassStorageParameter must be 164 bytes");
        }
        if (@sizeOf(UxSlaveClassCdcAcmParameter) != 12) {
            @compileError("UxSlaveClassCdcAcmParameter must be 12 bytes");
        }
    }
}

pub extern var _ux_system_slave: ?*UxSystemSlave;
pub extern var _ux_system_device_descriptor_structure: [14]u8;

pub extern fn _ux_system_initialize(
    regular_memory_pool_start: ?*anyopaque,
    regular_memory_size: c_ulong,
    cache_safe_memory_pool_start: ?*anyopaque,
    cache_safe_memory_size: c_ulong,
) callconv(.c) c_uint;
pub extern fn _ux_utility_error_callback_register(
    error_callback: ?*const fn (c_uint, c_uint, c_uint) callconv(.c) void,
) callconv(.c) void;
pub extern fn _ux_utility_memory_copy(destination: ?*anyopaque, source: ?*const anyopaque, length: c_ulong) callconv(.c) void;
pub extern fn _ux_utility_memory_set(destination: ?*anyopaque, value: u8, length: c_ulong) callconv(.c) void;
pub extern fn _ux_utility_short_put_big_endian(address: ?[*]u8, value: u16) callconv(.c) void;
pub extern fn _ux_utility_descriptor_parse(
    raw_descriptor: ?[*]const u8,
    descriptor_structure: ?[*]const u8,
    descriptor_entries: c_uint,
    descriptor: ?[*]u8,
) callconv(.c) c_uint;
pub extern fn _ux_device_stack_initialize(
    hs_fw: ?[*]u8,
    hs_len: c_ulong,
    fs_fw: ?[*]u8,
    fs_len: c_ulong,
    str_fw: ?[*]u8,
    str_len: c_ulong,
    lang_fw: ?[*]u8,
    lang_len: c_ulong,
    change_fn: ?*const fn (c_ulong) callconv(.c) c_uint,
) callconv(.c) c_uint;
pub extern fn _ux_device_stack_class_register(
    class_name: ?[*:0]u8,
    class_entry_function: ?ClassEntryFn,
    configuration_number: c_ulong,
    interface_number: c_ulong,
    parameter: ?*anyopaque,
) callconv(.c) c_uint;
pub extern fn _ux_device_stack_disconnect() callconv(.c) c_uint;
pub extern fn _ux_device_stack_endpoint_stall(endpoint: ?*UxSlaveEndpoint) callconv(.c) c_uint;
pub extern fn _ux_device_stack_transfer_request(
    transfer_request: ?*UxSlaveTransfer,
    slave_length: c_ulong,
    host_length: c_ulong,
) callconv(.c) c_uint;
pub extern fn _ux_device_stack_control_request_process(transfer_request: ?*UxSlaveTransfer) callconv(.c) c_uint;
