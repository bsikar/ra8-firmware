//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI compatible Eclipse USBX device-stack structures and constants.
//! Matches ILP32 ARM layout invariants assumed by RA8 firmware apps.

const std = @import("std");

pub const is_64 = @sizeOf(usize) == 8;

pub const UX_FALSE: u32 = 0;
pub const UX_TRUE: u32 = 1;
pub const UX_SUCCESS: u32 = 0x00;
pub const UX_NO_TIME_WAIT: usize = 0;
pub const UX_WAIT_FOREVER: usize = 0xFFFF_FFFF;
pub const UX_ERROR: u32 = 0xFF;
pub const UX_FUNCTION_NOT_SUPPORTED: u32 = 0x54;
pub const UX_TRANSFER_ERROR: u32 = 0x55;
pub const UX_CONTROLLER_UNKNOWN: u32 = 0;
pub const UX_PERIODIC_RATE: usize = 1000;
pub const UX_CONTROL_TRANSFER_TIMEOUT: usize = 1000;
pub const UX_DEVICE_DESCRIPTOR_ENTRIES: u32 = 14;
pub const UX_SLAVE_REQUEST_DATA_MAX_LENGTH: usize = 4096;

pub const UX_DCD_STATUS_UNINITIALIZED: u32 = 0;
pub const UX_DCD_STATUS_OPERATIONAL: u32 = 1;
pub const UX_DCD_STATUS_HALTED: u32 = 2;

pub const TX_SUCCESS: u32 = 0;
pub const TX_WAIT_FOREVER: usize = 0xFFFF_FFFF;
pub const UX_DEVICE_RESET: usize = 0;
pub const UX_DEVICE_ATTACHED: usize = 1;
pub const UX_DEVICE_ADDRESSED: usize = 2;
pub const UX_DEVICE_CONFIGURED: usize = 3;
pub const UX_DEVICE_SUSPENDED: usize = 4;
pub const UX_FULL_SPEED_DEVICE: usize = 1;
pub const UX_HIGH_SPEED_DEVICE: usize = 2;
pub const UX_ENDPOINT_RESET: usize = 0;
pub const UX_TRANSFER_PHASE_DATA_IN: usize = 1;
pub const UX_TRANSFER_PHASE_DATA_OUT: usize = 2;

pub const UX_DCD_DISABLE_CONTROLLER: u32 = 1;
pub const UX_DCD_GET_FRAME_NUMBER: u32 = 10;
pub const UX_DCD_TRANSFER_REQUEST: u32 = 12;
pub const UX_DCD_TRANSFER_ABORT: u32 = 13;
pub const UX_DCD_CREATE_ENDPOINT: u32 = 14;
pub const UX_DCD_DESTROY_ENDPOINT: u32 = 15;
pub const UX_DCD_RESET_ENDPOINT: u32 = 16;
pub const UX_DCD_SET_DEVICE_ADDRESS: u32 = 17;
pub const UX_DCD_ISR_PENDING: u32 = 18;
pub const UX_DCD_CHANGE_STATE: u32 = 19;
pub const UX_DCD_STALL_ENDPOINT: u32 = 20;
pub const UX_DCD_ENDPOINT_STATUS: u32 = 21;

pub const UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK: usize = 0x00;
pub const UX_SLAVE_CLASS_STORAGE_MEDIA_CDROM: usize = 0x05;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PERIPHERAL_TYPE: usize = 0;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_REMOVABLE_MEDIA: usize = 1;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION: usize = 8;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID: usize = 16;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION: usize = 32;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH: usize = 36;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM: u8 = 0x5B;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE: usize = 2;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD: u8 = 0x00;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL: u8 = 0x80;
pub const UX_SLAVE_CLASS_STORAGE_CSW_PASSED: usize = 0x00;
pub const UX_SLAVE_CLASS_STORAGE_CSW_FAILED: usize = 0x01;
pub const UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR: usize = 0x02;
pub const UX_DEVICE_CLASS_STORAGE_CMD_READ: u8 = 0x01;
pub const UX_DEVICE_CLASS_STORAGE_STATE_TRANS_START: u8 = 0x01;

pub const UX_SLAVE_CLASS_COMMAND_INITIALIZE: u32 = 1;
pub const UX_SLAVE_CLASS_COMMAND_QUERY: u32 = 2;
pub const UX_SLAVE_CLASS_COMMAND_CHANGE: u32 = 3;
pub const UX_SLAVE_CLASS_COMMAND_ACTIVATE: u32 = 4;
pub const UX_SLAVE_CLASS_COMMAND_DEACTIVATE: u32 = 5;
pub const UX_SLAVE_CLASS_COMMAND_REQUEST: u32 = 6;
pub const UX_SLAVE_CLASS_COMMAND_UNINITIALIZE: u32 = 7;

pub const UX_MAX_SLAVE_INTERFACES: usize = 16;
pub const UX_MAX_SLAVE_LUN: usize = 2;
pub const UX_MAX_CLASS_NAME_LEN: usize = 63;
pub const UX_THREAD_PRIORITY_CLASS: u32 = 20;

// `fw_rtos` `_tx_*` control-block storage matching 32-bit ARM (28B sem, 176B thread) and 64-bit host.
pub const TxSemaphore = [if (is_64) 12 else 7]usize;
pub const TxThread = [if (is_64) 48 else 44]usize;

const usb_rtos_opts = @import("usb_rtos_options");
pub const ThreadEntryFn = *const fn (usize) callconv(.c) void;

pub const RtosOps = struct {
    semaphore_create: ?*const fn (*TxSemaphore, [*:0]u8, usize) u32 = null,
    semaphore_delete: ?*const fn (*TxSemaphore) u32 = null,
    semaphore_put: ?*const fn (*TxSemaphore) u32 = null,
    semaphore_get: ?*const fn (*TxSemaphore, usize) u32 = null,
    thread_create: ?*const fn (*TxThread, [*:0]u8, ThreadEntryFn, usize, ?*anyopaque, usize, u32, u32, usize, u32) u32 = null,
    thread_terminate: ?*const fn (*TxThread) u32 = null,
    thread_delete: ?*const fn (*TxThread) u32 = null,
    thread_sleep: ?*const fn (usize) u32 = null,
};

var rtos_ops: RtosOps = .{};

pub fn setRtosOps(next: RtosOps) void {
    rtos_ops = next;
}

pub fn resetRtosOps() void {
    rtos_ops = .{};
}

pub fn _tx_semaphore_create(sem: *TxSemaphore, name: [*:0]u8, initial_count: usize) u32 {
    if (rtos_ops.semaphore_create) |f| return f(sem, name, initial_count);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime").sync._tx_semaphore_create(@ptrCast(@alignCast(sem)), name, initial_count);
    }
    return 0;
}

pub fn _tx_semaphore_delete(sem: *TxSemaphore) u32 {
    if (rtos_ops.semaphore_delete) |f| return f(sem);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime").sync._tx_semaphore_delete(@ptrCast(@alignCast(sem)));
    }
    return 0;
}

pub fn _tx_semaphore_put(sem: *TxSemaphore) u32 {
    if (rtos_ops.semaphore_put) |f| return f(sem);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime").sync._tx_semaphore_put(@ptrCast(@alignCast(sem)));
    }
    return 0;
}

pub fn _tx_semaphore_get(sem: *TxSemaphore, wait_opt: usize) u32 {
    if (rtos_ops.semaphore_get) |f| return f(sem, wait_opt);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime").sync._tx_semaphore_get(@ptrCast(@alignCast(sem)), wait_opt);
    }
    return 0;
}

pub fn _tx_thread_create(
    thread: *TxThread,
    name: [*:0]u8,
    entry_fn: ThreadEntryFn,
    entry_input: usize,
    stack_start: ?*anyopaque,
    stack_size: usize,
    priority: u32,
    preempt_threshold: u32,
    time_slice: usize,
    auto_start: u32,
) u32 {
    if (rtos_ops.thread_create) |f| {
        return f(thread, name, entry_fn, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime")._tx_thread_create(@ptrCast(@alignCast(thread)), name, entry_fn, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    return 0;
}

pub fn _tx_thread_terminate(thread: *TxThread) u32 {
    if (rtos_ops.thread_terminate) |f| return f(thread);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime")._tx_thread_terminate(@ptrCast(@alignCast(thread)));
    }
    return 0;
}

pub fn _tx_thread_delete(thread: *TxThread) u32 {
    if (rtos_ops.thread_delete) |f| return f(thread);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime")._tx_thread_delete(@ptrCast(@alignCast(thread)));
    }
    return 0;
}

pub fn _tx_thread_sleep(ticks: usize) u32 {
    if (rtos_ops.thread_sleep) |f| return f(ticks);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        return @import("rtos_runtime")._tx_thread_sleep(ticks);
    }
    return 0;
}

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
    MaxPower: usize = 0,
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
    ux_slave_transfer_request_status: usize = 0,
    ux_slave_transfer_request_type: usize = 0,
    ux_slave_transfer_request_endpoint: ?*UxSlaveEndpoint = null,
    ux_slave_transfer_request_data_pointer: ?[*]u8 = null,
    ux_slave_transfer_request_current_data_pointer: ?[*]u8 = null,
    ux_slave_transfer_request_requested_length: usize = 0,
    ux_slave_transfer_request_actual_length: usize = 0,
    ux_slave_transfer_request_in_transfer_length: usize = 0,
    ux_slave_transfer_request_transfer_length: usize = 0,
    ux_slave_transfer_request_completion_code: usize = 0,
    ux_slave_transfer_request_phase: usize = 0,
    ux_slave_transfer_request_completion_function: ?*const fn (?*UxSlaveTransfer) callconv(.c) void = null,
    ux_slave_transfer_request_semaphore: TxSemaphore = @splat(0),
    ux_slave_transfer_request_timeout: usize = 0,
    ux_slave_transfer_request_force_zlp: usize = 0,
    ux_slave_transfer_request_setup: [8]u8 = @splat(0),
    ux_slave_transfer_request_status_phase_ignore: usize = 0,
};

pub const UxSlaveEndpoint = extern struct {
    ux_slave_endpoint_status: usize = 0,
    ux_slave_endpoint_state: usize = 0,
    ux_slave_endpoint_ed: ?*anyopaque = null,
    ux_slave_endpoint_descriptor: UxEndpointDescriptor = .{},
    ux_slave_endpoint_next_endpoint: ?*UxSlaveEndpoint = null,
    ux_slave_endpoint_interface: ?*UxSlaveInterface = null,
    ux_slave_endpoint_device: ?*UxSlaveDevice = null,
    ux_slave_endpoint_transfer_request: UxSlaveTransfer = .{},
};

pub const UxSlaveClassCommand = extern struct {
    ux_slave_class_command_request: u32 = 0,
    ux_slave_class_command_container: ?*anyopaque = null,
    ux_slave_class_command_interface: ?*anyopaque = null,
    ux_slave_class_command_pid: u32 = 0,
    ux_slave_class_command_vid: u32 = 0,
    ux_slave_class_command_class: u32 = 0,
    ux_slave_class_command_subclass: u32 = 0,
    ux_slave_class_command_protocol: u32 = 0,
    ux_slave_class_command_class_ptr: ?*UxSlaveClass = null,
    ux_slave_class_command_parameter: ?*anyopaque = null,
    ux_slave_class_command_interface_number: ?*anyopaque = null,
};

pub const ClassEntryFn = *const fn (?*UxSlaveClassCommand) callconv(.c) u32;

pub const UxSlaveClass = extern struct {
    ux_slave_class_name: [UX_MAX_CLASS_NAME_LEN + 1]u8 = @splat(0),
    ux_slave_class_status: u32 = 0,
    ux_slave_class_entry_function: ?ClassEntryFn = null,
    ux_slave_class_instance: ?*anyopaque = null,
    ux_slave_class_client: ?*anyopaque = null,
    ux_slave_class_thread: TxThread = @splat(0),
    ux_slave_class_thread_stack: ?*anyopaque = null,
    ux_slave_class_interface_parameter: ?*anyopaque = null,
    ux_slave_class_interface_number: usize = 0,
    ux_slave_class_configuration_number: usize = 0,
    ux_slave_class_interface: ?*UxSlaveInterface = null,
};

pub const UxSlaveInterface = extern struct {
    ux_slave_interface_status: usize = 0,
    ux_slave_interface_class: ?*UxSlaveClass = null,
    ux_slave_interface_class_instance: ?*anyopaque = null,
    ux_slave_interface_descriptor: UxInterfaceDescriptor = .{},
    ux_slave_interface_next_interface: ?*UxSlaveInterface = null,
    ux_slave_interface_first_endpoint: ?*UxSlaveEndpoint = null,
};

pub const UxSlaveDevice = extern struct {
    ux_slave_device_state: usize = 0,
    ux_slave_device_descriptor: UxDeviceDescriptor = .{},
    ux_slave_device_control_endpoint: UxSlaveEndpoint = .{},
    ux_slave_device_configuration_selected: usize = 0,
    ux_slave_device_configuration_descriptor: UxConfigurationDescriptor = .{},
    ux_slave_device_first_interface: ?*UxSlaveInterface = null,
    ux_slave_device_interfaces_pool: ?[*]UxSlaveInterface = null,
    ux_slave_device_interfaces_pool_number: usize = 0,
    ux_slave_device_endpoints_pool: ?[*]UxSlaveEndpoint = null,
    ux_slave_device_endpoints_pool_number: usize = 0,
    ux_slave_device_power_state: usize = 0,
};

pub const DcdFn = *const fn (?*UxSlaveDcd, u32, ?*anyopaque) callconv(.c) u32;

pub const UxSlaveDcd = extern struct {
    ux_slave_dcd_status: u32 = 0,
    ux_slave_dcd_controller_type: u32 = 0,
    ux_slave_dcd_otg_capabilities: u32 = 0,
    ux_slave_dcd_irq: u32 = 0,
    ux_slave_dcd_io: usize = 0,
    ux_slave_dcd_device_address: usize = 0,
    ux_slave_dcd_function: ?DcdFn = null,
    ux_slave_dcd_controller_hardware: ?*anyopaque = null,
};

pub const UxSystemSlave = extern struct {
    ux_system_slave_dcd: UxSlaveDcd = .{},
    ux_system_slave_device: UxSlaveDevice = .{},
    ux_system_slave_device_framework: ?[*]u8 = null,
    ux_system_slave_device_framework_length: usize = 0,
    ux_system_slave_device_framework_full_speed: ?[*]u8 = null,
    ux_system_slave_device_framework_length_full_speed: usize = 0,
    ux_system_slave_device_framework_high_speed: ?[*]u8 = null,
    ux_system_slave_device_framework_length_high_speed: usize = 0,
    ux_system_slave_string_framework: ?[*]u8 = null,
    ux_system_slave_string_framework_length: usize = 0,
    ux_system_slave_language_id_framework: ?[*]u8 = null,
    ux_system_slave_language_id_framework_length: usize = 0,
    ux_system_slave_dfu_framework: ?[*]u8 = null,
    ux_system_slave_dfu_framework_length: usize = 0,
    ux_system_slave_max_class: u32 = 0,
    ux_system_slave_class_array: ?[*]UxSlaveClass = null,
    ux_system_slave_interface_class_array: [UX_MAX_SLAVE_INTERFACES]?*UxSlaveClass = @splat(null),
    ux_system_slave_speed: usize = 0,
    ux_system_slave_power_state: usize = 0,
    ux_system_slave_remote_wakeup_capability: usize = 0,
    ux_system_slave_remote_wakeup_enabled: usize = 0,
    ux_system_slave_device_dfu_capabilities: usize = 0,
    ux_system_slave_device_dfu_detach_timeout: usize = 0,
    ux_system_slave_device_dfu_transfer_size: usize = 0,
    ux_system_slave_device_dfu_state_machine: usize = 0,
    ux_system_slave_device_dfu_mode: usize = 0,
    ux_system_slave_change_function: ?*const fn (usize) callconv(.c) u32 = null,
    ux_system_slave_device_vendor_request: usize = 0,
    ux_system_slave_device_vendor_request_function: ?*const fn (usize, usize, usize, usize, ?[*]u8, ?*usize) callconv(.c) u32 = null,
};

pub const UxSlaveClassCdcAcmParameter = extern struct {
    ux_slave_class_cdc_acm_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_cdc_acm_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_cdc_acm_parameter_change: ?*const fn (?*anyopaque) callconv(.c) void = null,
};

pub const UxSlaveClassHidEvent = extern struct {
    ux_device_class_hid_event_report_id: usize = 0,
    ux_device_class_hid_event_report_type: usize = 0,
    ux_device_class_hid_event_length: usize = 0,
    ux_device_class_hid_event_buffer: [32]u8 = @splat(0),
};

pub const UxSlaveClassHidParameter = extern struct {
    ux_slave_class_hid_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_hid_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_device_class_hid_parameter_report_address: ?[*]u8 = null,
    ux_device_class_hid_parameter_report_id: usize = 0,
    ux_device_class_hid_parameter_report_length: usize = 0,
    ux_device_class_hid_parameter_callback: ?*const fn (?*anyopaque, *UxSlaveClassHidEvent) callconv(.c) u32 = null,
    ux_device_class_hid_parameter_get_callback: ?*const fn (?*anyopaque, *UxSlaveClassHidEvent) callconv(.c) u32 = null,
};

pub const UxSlaveClassStorageLun = extern struct {
    ux_slave_class_storage_media_last_lba: usize = 0,
    ux_slave_class_storage_media_block_length: usize = 0,
    ux_slave_class_storage_media_type: usize = 0,
    ux_slave_class_storage_media_removable_flag: usize = 0,
    ux_slave_class_storage_media_read_only_flag: usize = 0,
    ux_slave_class_storage_media_id: usize = 0,
    ux_slave_class_storage_request_sense_status: usize = 0,
    ux_slave_class_storage_disk_status: usize = 0,
    ux_slave_class_storage_last_session_state: usize = 0,
    ux_slave_class_storage_prevent_medium_removal: usize = 0,
    ux_slave_class_storage_medium_loaded_status: usize = 0,
    ux_slave_class_storage_media_read: ?*const fn (?*anyopaque, usize, [*]u8, usize, usize, *usize) callconv(.c) u32 = null,
    ux_slave_class_storage_media_write: ?*const fn (?*anyopaque, usize, [*]u8, usize, usize, *usize) callconv(.c) u32 = null,
    ux_slave_class_storage_media_flush: ?*const fn (?*anyopaque, usize, usize, usize, *usize) callconv(.c) u32 = null,
    ux_slave_class_storage_media_status: ?*const fn (?*anyopaque, usize, usize, *usize) callconv(.c) u32 = null,
    ux_slave_class_storage_media_notification: ?*const fn (?*anyopaque, usize, usize, usize, *?[*]u8, *usize) callconv(.c) u32 = null,
    ux_slave_class_storage_media_start_stop: ?*const fn (?*anyopaque, usize, usize, usize, usize) callconv(.c) u32 = null,
};

pub const UxSlaveClassStorageParameter = extern struct {
    ux_slave_class_storage_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_storage_parameter_number_lun: usize = 0,
    ux_slave_class_storage_parameter_lun: [UX_MAX_SLAVE_LUN]UxSlaveClassStorageLun = .{ .{}, .{} },
    ux_slave_class_storage_parameter_vendor_id: ?[*]u8 = null,
    ux_slave_class_storage_parameter_product_id: ?[*]u8 = null,
    ux_slave_class_storage_parameter_product_rev: ?[*]u8 = null,
    ux_slave_class_storage_parameter_product_serial: ?[*]u8 = null,
};

pub const UxSlaveClassStorage = extern struct {
    ux_slave_class_storage_interface: ?*UxSlaveInterface = null,
    ux_slave_class_storage_number_lun: usize = 0,
    ux_slave_class_storage_lun: [UX_MAX_SLAVE_LUN]UxSlaveClassStorageLun = .{ .{}, .{} },
    ux_slave_class_storage_host_length: usize = 0,
    ux_slave_class_storage_cbw_flags: u8 = 0,
    ux_slave_class_storage_cbw_lun: u8 = 0,
    ux_slave_class_storage_reserved: [2]u8 = .{ 0, 0 },
    ux_slave_class_storage_scsi_tag: usize = 0,
    ux_slave_class_storage_csw_residue: usize = 0,
    ux_slave_class_storage_csw_status: usize = 0,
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
    ux_slave_class_dfu_parameter_will_detach: usize = 0,
    ux_slave_class_dfu_parameter_capabilities: usize = 0,
    ux_slave_class_dfu_parameter_instance_activate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_dfu_parameter_instance_deactivate: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ux_slave_class_dfu_parameter_read: ?*const fn (?*anyopaque, usize, [*]u8, usize, *usize) callconv(.c) u32 = null,
    ux_slave_class_dfu_parameter_write: ?*const fn (?*anyopaque, usize, [*]u8, usize, *usize) callconv(.c) u32 = null,
    ux_slave_class_dfu_parameter_get_status: ?*const fn (?*anyopaque, *usize) callconv(.c) u32 = null,
    ux_slave_class_dfu_parameter_notify: ?*const fn (?*anyopaque, usize) callconv(.c) u32 = null,
    ux_slave_class_dfu_parameter_framework: ?[*]u8 = null,
    ux_slave_class_dfu_parameter_framework_length: usize = 0,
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

pub const device_descriptor_structure = [14]u8{
    1, 1, 2, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1,
};

/// Parse a packed little-endian USB descriptor into a naturally aligned
/// C-layout struct described by `structure` (field widths 1, 2, or 4 bytes).
pub fn parseDescriptor(raw: []const u8, structure: []const u8, dst: []u8) u32 {
    const mem = @import("std").mem;
    var raw_off: usize = 0;
    var dst_off: usize = 0;
    for (structure) |width| {
        switch (width) {
            1 => {
                if (raw_off + 1 > raw.len or dst_off + 1 > dst.len) return UX_ERROR;
                dst[dst_off] = raw[raw_off];
                raw_off += 1;
                dst_off += 1;
            },
            2 => {
                dst_off = mem.alignForward(usize, dst_off, 2);
                if (raw_off + 2 > raw.len or dst_off + 2 > dst.len) return UX_ERROR;
                const v = mem.readInt(u16, raw[raw_off..][0..2], .little);
                @memcpy(dst[dst_off .. dst_off + 2], mem.asBytes(&v));
                raw_off += 2;
                dst_off += 2;
            },
            4 => {
                dst_off = mem.alignForward(usize, dst_off, @alignOf(u32));
                if (raw_off + 4 > raw.len or dst_off + 4 > dst.len) return UX_ERROR;
                const v = mem.readInt(u32, raw[raw_off..][0..4], .little);
                @memcpy(dst[dst_off .. dst_off + 4], mem.asBytes(&v));
                raw_off += 4;
                dst_off += 4;
            },
            else => return UX_ERROR,
        }
    }
    return UX_SUCCESS;
}
