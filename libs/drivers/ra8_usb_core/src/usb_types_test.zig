//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `usb_types` used by `ra8_usb_core` unit tests.
//! Re-exports all types/constants from `usb_types.zig` and routes `_tx_*` through
//! function-pointer hooks instead of `extern fn` C-ABI symbols.

const base = @import("usb_types.zig");

pub const is_64 = base.is_64;
pub const UX_FALSE = base.UX_FALSE;
pub const UX_TRUE = base.UX_TRUE;
pub const UX_SUCCESS = base.UX_SUCCESS;
pub const UX_NO_TIME_WAIT = base.UX_NO_TIME_WAIT;
pub const UX_WAIT_FOREVER = base.UX_WAIT_FOREVER;
pub const UX_ERROR = base.UX_ERROR;
pub const UX_FUNCTION_NOT_SUPPORTED = base.UX_FUNCTION_NOT_SUPPORTED;
pub const UX_TRANSFER_ERROR = base.UX_TRANSFER_ERROR;
pub const UX_CONTROLLER_UNKNOWN = base.UX_CONTROLLER_UNKNOWN;
pub const UX_PERIODIC_RATE = base.UX_PERIODIC_RATE;
pub const UX_CONTROL_TRANSFER_TIMEOUT = base.UX_CONTROL_TRANSFER_TIMEOUT;
pub const UX_DEVICE_DESCRIPTOR_ENTRIES = base.UX_DEVICE_DESCRIPTOR_ENTRIES;
pub const UX_SLAVE_REQUEST_DATA_MAX_LENGTH = base.UX_SLAVE_REQUEST_DATA_MAX_LENGTH;
pub const UX_DCD_STATUS_UNINITIALIZED = base.UX_DCD_STATUS_UNINITIALIZED;
pub const UX_DCD_STATUS_OPERATIONAL = base.UX_DCD_STATUS_OPERATIONAL;
pub const UX_DCD_STATUS_HALTED = base.UX_DCD_STATUS_HALTED;
pub const TX_SUCCESS = base.TX_SUCCESS;
pub const TX_WAIT_FOREVER = base.TX_WAIT_FOREVER;
pub const UX_DEVICE_RESET = base.UX_DEVICE_RESET;
pub const UX_DEVICE_ATTACHED = base.UX_DEVICE_ATTACHED;
pub const UX_DEVICE_ADDRESSED = base.UX_DEVICE_ADDRESSED;
pub const UX_DEVICE_CONFIGURED = base.UX_DEVICE_CONFIGURED;
pub const UX_DEVICE_SUSPENDED = base.UX_DEVICE_SUSPENDED;
pub const UX_FULL_SPEED_DEVICE = base.UX_FULL_SPEED_DEVICE;
pub const UX_HIGH_SPEED_DEVICE = base.UX_HIGH_SPEED_DEVICE;
pub const UX_ENDPOINT_RESET = base.UX_ENDPOINT_RESET;
pub const UX_TRANSFER_PHASE_DATA_IN = base.UX_TRANSFER_PHASE_DATA_IN;
pub const UX_TRANSFER_PHASE_DATA_OUT = base.UX_TRANSFER_PHASE_DATA_OUT;
pub const UX_DCD_DISABLE_CONTROLLER = base.UX_DCD_DISABLE_CONTROLLER;
pub const UX_DCD_GET_FRAME_NUMBER = base.UX_DCD_GET_FRAME_NUMBER;
pub const UX_DCD_TRANSFER_REQUEST = base.UX_DCD_TRANSFER_REQUEST;
pub const UX_DCD_TRANSFER_ABORT = base.UX_DCD_TRANSFER_ABORT;
pub const UX_DCD_CREATE_ENDPOINT = base.UX_DCD_CREATE_ENDPOINT;
pub const UX_DCD_DESTROY_ENDPOINT = base.UX_DCD_DESTROY_ENDPOINT;
pub const UX_DCD_RESET_ENDPOINT = base.UX_DCD_RESET_ENDPOINT;
pub const UX_DCD_SET_DEVICE_ADDRESS = base.UX_DCD_SET_DEVICE_ADDRESS;
pub const UX_DCD_ISR_PENDING = base.UX_DCD_ISR_PENDING;
pub const UX_DCD_CHANGE_STATE = base.UX_DCD_CHANGE_STATE;
pub const UX_DCD_STALL_ENDPOINT = base.UX_DCD_STALL_ENDPOINT;
pub const UX_DCD_ENDPOINT_STATUS = base.UX_DCD_ENDPOINT_STATUS;
pub const UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK = base.UX_SLAVE_CLASS_STORAGE_MEDIA_FAT_DISK;
pub const UX_SLAVE_CLASS_STORAGE_MEDIA_CDROM = base.UX_SLAVE_CLASS_STORAGE_MEDIA_CDROM;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PERIPHERAL_TYPE = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PERIPHERAL_TYPE;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_REMOVABLE_MEDIA = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_REMOVABLE_MEDIA;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_VENDOR_INFORMATION;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_ID;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_PRODUCT_REVISION;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_RESPONSE_LENGTH_CD_ROM;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_STANDARD;
pub const UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL = base.UX_SLAVE_CLASS_STORAGE_INQUIRY_PAGE_CODE_SERIAL;
pub const UX_SLAVE_CLASS_STORAGE_CSW_PASSED = base.UX_SLAVE_CLASS_STORAGE_CSW_PASSED;
pub const UX_SLAVE_CLASS_STORAGE_CSW_FAILED = base.UX_SLAVE_CLASS_STORAGE_CSW_FAILED;
pub const UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR = base.UX_SLAVE_CLASS_STORAGE_CSW_PHASE_ERROR;
pub const UX_DEVICE_CLASS_STORAGE_CMD_READ = base.UX_DEVICE_CLASS_STORAGE_CMD_READ;
pub const UX_DEVICE_CLASS_STORAGE_STATE_TRANS_START = base.UX_DEVICE_CLASS_STORAGE_STATE_TRANS_START;
pub const UX_SLAVE_CLASS_COMMAND_INITIALIZE = base.UX_SLAVE_CLASS_COMMAND_INITIALIZE;
pub const UX_SLAVE_CLASS_COMMAND_QUERY = base.UX_SLAVE_CLASS_COMMAND_QUERY;
pub const UX_SLAVE_CLASS_COMMAND_CHANGE = base.UX_SLAVE_CLASS_COMMAND_CHANGE;
pub const UX_SLAVE_CLASS_COMMAND_ACTIVATE = base.UX_SLAVE_CLASS_COMMAND_ACTIVATE;
pub const UX_SLAVE_CLASS_COMMAND_DEACTIVATE = base.UX_SLAVE_CLASS_COMMAND_DEACTIVATE;
pub const UX_SLAVE_CLASS_COMMAND_REQUEST = base.UX_SLAVE_CLASS_COMMAND_REQUEST;
pub const UX_SLAVE_CLASS_COMMAND_UNINITIALIZE = base.UX_SLAVE_CLASS_COMMAND_UNINITIALIZE;
pub const UX_MAX_SLAVE_INTERFACES = base.UX_MAX_SLAVE_INTERFACES;
pub const UX_MAX_SLAVE_LUN = base.UX_MAX_SLAVE_LUN;
pub const UX_MAX_CLASS_NAME_LEN = base.UX_MAX_CLASS_NAME_LEN;
pub const UX_THREAD_PRIORITY_CLASS = base.UX_THREAD_PRIORITY_CLASS;
pub const TxSemaphore = base.TxSemaphore;
pub const TxThread = base.TxThread;
pub const UxEndpointDescriptor = base.UxEndpointDescriptor;
pub const UxDeviceDescriptor = base.UxDeviceDescriptor;
pub const UxConfigurationDescriptor = base.UxConfigurationDescriptor;
pub const UxInterfaceDescriptor = base.UxInterfaceDescriptor;
pub const UxSlaveTransfer = base.UxSlaveTransfer;
pub const UxSlaveEndpoint = base.UxSlaveEndpoint;
pub const UxSlaveClassCommand = base.UxSlaveClassCommand;
pub const ClassEntryFn = base.ClassEntryFn;
pub const UxSlaveClass = base.UxSlaveClass;
pub const UxSlaveInterface = base.UxSlaveInterface;
pub const UxSlaveDevice = base.UxSlaveDevice;
pub const DcdFn = base.DcdFn;
pub const UxSlaveDcd = base.UxSlaveDcd;
pub const UxSystemSlave = base.UxSystemSlave;
pub const UxSlaveClassCdcAcmParameter = base.UxSlaveClassCdcAcmParameter;
pub const UxSlaveClassHidEvent = base.UxSlaveClassHidEvent;
pub const UxSlaveClassHidParameter = base.UxSlaveClassHidParameter;
pub const UxSlaveClassStorageLun = base.UxSlaveClassStorageLun;
pub const UxSlaveClassStorageParameter = base.UxSlaveClassStorageParameter;
pub const UxSlaveClassStorage = base.UxSlaveClassStorage;
pub const UxSlaveClassDfuParameter = base.UxSlaveClassDfuParameter;
pub const device_descriptor_structure = base.device_descriptor_structure;
pub const parseDescriptor = base.parseDescriptor;

pub const TxHooks = struct {
    semaphore_create: ?*const fn (*TxSemaphore, [*:0]u8, usize) u32 = null,
    semaphore_delete: ?*const fn (*TxSemaphore) u32 = null,
    semaphore_put: ?*const fn (*TxSemaphore) u32 = null,
    semaphore_get: ?*const fn (*TxSemaphore, usize) u32 = null,
    thread_create: ?*const fn (*TxThread, [*:0]u8, *const fn (usize) callconv(.c) void, usize, ?*anyopaque, usize, u32, u32, usize, u32) u32 = null,
    thread_terminate: ?*const fn (*TxThread) u32 = null,
    thread_delete: ?*const fn (*TxThread) u32 = null,
    thread_sleep: ?*const fn (usize) u32 = null,
};

pub var tx_hooks: TxHooks = .{};

pub fn _tx_semaphore_create(sem: *TxSemaphore, name: [*:0]u8, initial_count: usize) u32 {
    if (tx_hooks.semaphore_create) |cb| return cb(sem, name, initial_count);
    return 0;
}
pub fn _tx_semaphore_delete(sem: *TxSemaphore) u32 {
    if (tx_hooks.semaphore_delete) |cb| return cb(sem);
    return 0;
}
pub fn _tx_semaphore_put(sem: *TxSemaphore) u32 {
    if (tx_hooks.semaphore_put) |cb| return cb(sem);
    return 0;
}
pub fn _tx_semaphore_get(sem: *TxSemaphore, wait_option: usize) u32 {
    if (tx_hooks.semaphore_get) |cb| return cb(sem, wait_option);
    return 0;
}
pub fn _tx_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]u8,
    entry_function: *const fn (usize) callconv(.c) void,
    entry_input: usize,
    stack_start: ?*anyopaque,
    stack_size: usize,
    priority: u32,
    preempt_threshold: u32,
    time_slice: usize,
    auto_start: u32,
) u32 {
    if (tx_hooks.thread_create) |cb| {
        return cb(thread_ptr, name_ptr, entry_function, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
    }
    return 0;
}
pub fn _tx_thread_terminate(thread_ptr: *TxThread) u32 {
    if (tx_hooks.thread_terminate) |cb| return cb(thread_ptr);
    return 0;
}
pub fn _tx_thread_delete(thread_ptr: *TxThread) u32 {
    if (tx_hooks.thread_delete) |cb| return cb(thread_ptr);
    return 0;
}
pub fn _tx_thread_sleep(ticks: usize) u32 {
    if (tx_hooks.thread_sleep) |cb| return cb(ticks);
    return 0;
}
