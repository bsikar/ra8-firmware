//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig USB device-stack types, constants, descriptor parser, and
//! `fw_rtos` synchronization bindings for `ra8_usb_core`.

const std = @import("std");
const usb_rtos_opts = @import("usb_rtos_options");

pub const status_ok: u32 = 0x00;
pub const status_error: u32 = 0xFF;
pub const status_not_supported: u32 = 0x54;
pub const status_transfer_error: u32 = 0x55;

pub const rtos_ok: u32 = 0;
pub const rtos_err: u32 = 1;

pub const no_wait: usize = 0;
pub const wait_forever: usize = 0xFFFF_FFFF;
pub const controller_unknown: u32 = 0;
pub const periodic_rate_hz: usize = 1000;
pub const control_transfer_timeout_ticks: usize = 1000;
pub const device_descriptor_entries: u32 = 14;
pub const request_data_max_len: usize = 4096;

pub const dcd_status_uninitialized: u32 = 0;
pub const dcd_status_operational: u32 = 1;
pub const dcd_status_halted: u32 = 2;

pub const device_state_reset: usize = 0;
pub const device_state_attached: usize = 1;
pub const device_state_addressed: usize = 2;
pub const device_state_configured: usize = 3;
pub const device_state_suspended: usize = 4;

pub const speed_full: usize = 1;
pub const speed_high: usize = 2;

pub const endpoint_reset: usize = 0;
pub const transfer_phase_data_in: usize = 1;
pub const transfer_phase_data_out: usize = 2;

pub const dcd_cmd_disable_controller: u32 = 1;
pub const dcd_cmd_get_frame_number: u32 = 10;
pub const dcd_cmd_transfer_request: u32 = 12;
pub const dcd_cmd_transfer_abort: u32 = 13;
pub const dcd_cmd_create_endpoint: u32 = 14;
pub const dcd_cmd_destroy_endpoint: u32 = 15;
pub const dcd_cmd_reset_endpoint: u32 = 16;
pub const dcd_cmd_set_device_address: u32 = 17;
pub const dcd_cmd_isr_pending: u32 = 18;
pub const dcd_cmd_change_state: u32 = 19;
pub const dcd_cmd_stall_endpoint: u32 = 20;
pub const dcd_cmd_endpoint_status: u32 = 21;

pub const storage_media_fat_disk: u32 = 0x00;
pub const storage_media_cdrom: u32 = 0x05;
pub const storage_media_is_removable: u32 = 0x100;
pub const storage_inquiry_off_peripheral_type: usize = 0;
pub const storage_inquiry_off_removable: usize = 1;
pub const storage_inquiry_off_vendor_id: usize = 8;
pub const storage_inquiry_off_product_id: usize = 16;
pub const storage_inquiry_off_product_rev: usize = 32;
pub const storage_inquiry_std_len: usize = 36;
pub const storage_inquiry_cdrom_addl_len: u8 = 0x5B;
pub const storage_inquiry_off_page_code: usize = 2;
pub const storage_inquiry_page_standard: u8 = 0x00;
pub const storage_inquiry_page_serial: u8 = 0x80;
pub const storage_csw_passed: usize = 0x00;
pub const storage_csw_failed: usize = 0x01;
pub const storage_csw_phase_error: usize = 0x02;
pub const storage_cmd_read: u8 = 0x01;
pub const storage_state_trans_start: u8 = 0x01;

pub const hid_report_type_input: u32 = 1;

pub const dfu_media_status_ok: u32 = 0;
pub const dfu_media_status_error: u32 = 2;
pub const dfu_notify_end_download: u32 = 0x02;
pub const dfu_cap_can_download: u32 = 0x01;
pub const dfu_cap_can_upload: u32 = 0x02;

pub const class_cmd_initialize: u32 = 1;
pub const class_cmd_query: u32 = 2;
pub const class_cmd_change: u32 = 3;
pub const class_cmd_activate: u32 = 4;
pub const class_cmd_deactivate: u32 = 5;
pub const class_cmd_request: u32 = 6;
pub const class_cmd_uninitialize: u32 = 7;

pub const max_interfaces: usize = 16;
pub const max_storage_lun: usize = 2;
pub const max_class_name_len: usize = 63;
pub const class_thread_priority: u32 = 20;

pub const RtosSemaphore = if (usb_rtos_opts.has_rtos_runtime) struct {
    sem: @import("rtos_runtime").Sem = undefined,
    active: bool = false,
} else struct {
    count: usize = 0,
    active: bool = false,
};

pub const RtosThread = if (usb_rtos_opts.has_rtos_runtime) struct {
    tid: ?@import("rtos_runtime").cfg_mod.ThreadId = null,
} else struct {
    active: bool = false,
};

pub const ThreadEntryFn = *const fn (usize) void;

pub const RtosOps = struct {
    sem_create: ?*const fn (*RtosSemaphore, u32) u32 = null,
    sem_delete: ?*const fn (*RtosSemaphore) u32 = null,
    sem_give: ?*const fn (*RtosSemaphore) u32 = null,
    sem_take: ?*const fn (*RtosSemaphore, usize) u32 = null,
    thread_create: ?*const fn (*RtosThread, []const u8, ThreadEntryFn, usize, []u8, u32) u32 = null,
    thread_terminate: ?*const fn (*RtosThread) u32 = null,
    thread_sleep: ?*const fn (u32) u32 = null,
};

var rtos_ops: RtosOps = .{};

pub fn setRtosOps(next: RtosOps) void {
    rtos_ops = next;
}

pub fn resetRtosOps() void {
    rtos_ops = .{};
}

pub fn semCreate(sem: *RtosSemaphore, initial_count: u32) u32 {
    if (rtos_ops.sem_create) |f| return f(sem, initial_count);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        const rt = @import("rtos_runtime");
        rt.ensureInit();
        sem.sem = rt.Sem.init(&rt.kernel, initial_count, std.math.maxInt(u32)) catch return rtos_err;
        sem.active = true;
        return rtos_ok;
    }
    sem.count = initial_count;
    sem.active = true;
    return rtos_ok;
}

pub fn semDelete(sem: *RtosSemaphore) u32 {
    if (rtos_ops.sem_delete) |f| return f(sem);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        if (!sem.active) return rtos_err;
        sem.sem.deinit() catch return rtos_err;
        sem.active = false;
        return rtos_ok;
    }
    sem.active = false;
    sem.count = 0;
    return rtos_ok;
}

pub fn semGive(sem: *RtosSemaphore) u32 {
    if (rtos_ops.sem_give) |f| return f(sem);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        if (!sem.active) return rtos_err;
        sem.sem.release() catch return rtos_err;
        return rtos_ok;
    }
    sem.count +|= 1;
    return rtos_ok;
}

pub fn semTake(sem: *RtosSemaphore, wait_opt: usize) u32 {
    if (rtos_ops.sem_take) |f| return f(sem, wait_opt);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        const rt = @import("rtos_runtime");
        if (!sem.active) return rtos_err;
        if (!rt.kernel.started or rt.kernel.currentThread() == null or wait_opt == no_wait) {
            sem.sem.tryAcquire() catch return rtos_err;
            return rtos_ok;
        }
        const wait_ticks: u32 = if (wait_opt == wait_forever)
            rt.cfg_mod.wait_forever
        else if (wait_opt >= rt.cfg_mod.wait_forever)
            rt.cfg_mod.wait_forever - 1
        else
            @intCast(wait_opt);
        sem.sem.acquire(wait_ticks) catch return rtos_err;
        return rtos_ok;
    }
    if (sem.count > 0) {
        sem.count -= 1;
        return rtos_ok;
    }
    return rtos_ok;
}

pub fn threadCreate(
    thread: *RtosThread,
    name: []const u8,
    entry_fn: ThreadEntryFn,
    entry_arg: usize,
    stack: []u8,
    priority: u32,
) u32 {
    if (rtos_ops.thread_create) |f| {
        return f(thread, name, entry_fn, entry_arg, stack, priority);
    }
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        const rt = @import("rtos_runtime");
        rt.ensureInit();
        const tid = rt.kernel.createThread(.{
            .name = name,
            .entry = entry_fn,
            .arg = entry_arg,
            .priority = rt.clampPriority(priority),
            .stack = stack,
            .time_slice_ticks = 0,
            .auto_start = false,
            .use_fp = true,
        }) catch return rtos_err;
        thread.tid = tid;
        rt.kernel.resumeThread(tid) catch {
            thread.tid = null;
            return rtos_err;
        };
        return rtos_ok;
    }
    thread.active = true;
    return rtos_ok;
}

pub fn threadTerminate(thread: *RtosThread) u32 {
    if (rtos_ops.thread_terminate) |f| return f(thread);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        const rt = @import("rtos_runtime");
        const tid = thread.tid orelse return rtos_ok;
        rt.kernel.terminateThread(tid) catch return rtos_err;
        thread.tid = null;
        return rtos_ok;
    }
    thread.active = false;
    return rtos_ok;
}

pub fn threadSleep(ticks: u32) u32 {
    if (rtos_ops.thread_sleep) |f| return f(ticks);
    if (comptime usb_rtos_opts.has_rtos_runtime) {
        const rt = @import("rtos_runtime");
        if (!rt.kernel.started) return rtos_ok;
        rt.kernel.sleep(ticks) catch return rtos_err;
        return rtos_ok;
    }
    return rtos_ok;
}

pub const EndpointDescriptor = extern struct {
    bLength: u8 = 0,
    bDescriptorType: u8 = 0,
    bEndpointAddress: u8 = 0,
    bmAttributes: u8 = 0,
    wMaxPacketSize: u16 = 0,
    bInterval: u8 = 0,
    _pad: [1]u8 = .{0},
};

pub const DeviceDescriptor = extern struct {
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
    _pad: [2]u8 = .{ 0, 0 },
};

pub const ConfigurationDescriptor = extern struct {
    bLength: u8 = 0,
    bDescriptorType: u8 = 0,
    wTotalLength: u16 = 0,
    bNumInterfaces: u8 = 0,
    bConfigurationValue: u8 = 0,
    iConfiguration: u8 = 0,
    bmAttributes: u8 = 0,
    MaxPower: usize = 0,
};

pub const InterfaceDescriptor = extern struct {
    bLength: u8 = 0,
    bDescriptorType: u8 = 0,
    bInterfaceNumber: u8 = 0,
    bAlternateSetting: u8 = 0,
    bNumEndpoints: u8 = 0,
    bInterfaceClass: u8 = 0,
    bInterfaceSubClass: u8 = 0,
    bInterfaceProtocol: u8 = 0,
    iInterface: u8 = 0,
    _pad: [3]u8 = .{ 0, 0, 0 },
};

pub const Transfer = struct {
    status: usize = 0,
    transfer_type: usize = 0,
    endpoint: ?*Endpoint = null,
    data_ptr: ?[*]u8 = null,
    current_data_ptr: ?[*]u8 = null,
    requested_len: usize = 0,
    actual_len: usize = 0,
    in_transfer_len: usize = 0,
    transfer_len: usize = 0,
    completion_code: usize = 0,
    phase: usize = 0,
    completion_fn: ?*const fn (?*Transfer) void = null,
    semaphore: RtosSemaphore = .{},
    timeout: usize = 0,
    force_zlp: usize = 0,
    setup: [8]u8 = @splat(0),
    status_phase_ignore: usize = 0,
};

pub const Endpoint = struct {
    status: usize = 0,
    state: usize = 0,
    descriptor: EndpointDescriptor = .{},
    transfer_request: Transfer = .{},
    next_endpoint: ?*Endpoint = null,
    interface: ?*Interface = null,
    device: ?*Device = null,
    ed: ?*anyopaque = null,
};

pub const Interface = struct {
    status: usize = 0,
    descriptor: InterfaceDescriptor = .{},
    class: ?*Class = null,
    class_instance: ?*anyopaque = null,
    first_endpoint: ?*Endpoint = null,
    next_interface: ?*Interface = null,
};

pub const ClassCommand = struct {
    request: u32 = 0,
    container: ?*anyopaque = null,
    interface: ?*anyopaque = null,
    parameter: ?*anyopaque = null,
    class_ptr: ?*Class = null,
};

pub const ClassEntryFn = *const fn (?*ClassCommand) u32;

pub const Class = struct {
    status: usize = 0,
    name: [max_class_name_len + 1]u8 = @splat(0),
    entry_fn: ?ClassEntryFn = null,
    instance: ?*anyopaque = null,
    interface: ?*Interface = null,
    configuration_number: usize = 0,
    interface_number: usize = 0,
    thread: RtosThread = .{},
    thread_stack: ?*anyopaque = null,
    client: ?*anyopaque = null,
    ext: ?*anyopaque = null,
};

pub const DcdFunction = *const fn (?*Dcd, u32, ?*anyopaque) u32;

pub const Dcd = struct {
    status: u32 = 0,
    controller_type: u32 = 0,
    io: u32 = 0,
    irq: u32 = 0,
    otg_capabilities: u32 = 0,
    function: ?DcdFunction = null,
    controller_hardware: ?*anyopaque = null,
    device_address: usize = 0,
    trigger_function: ?*const fn (?*Dcd) u32 = null,
};

pub const Device = struct {
    state: usize = 0,
    descriptor: DeviceDescriptor = .{},
    configuration_selected: usize = 0,
    control_endpoint: Endpoint = .{},
    first_interface: ?*Interface = null,
    interfaces_pool: ?[*]Interface = null,
    interfaces_pool_count: usize = 0,
    endpoints_pool: ?[*]Endpoint = null,
    endpoints_pool_count: usize = 0,
};

pub const DeviceSystem = struct {
    max_class: usize = 0,
    class_array: ?[*]Class = null,
    device_framework: ?[*]u8 = null,
    device_framework_len: usize = 0,
    device_framework_fs: ?[*]u8 = null,
    device_framework_fs_len: usize = 0,
    device_framework_hs: ?[*]u8 = null,
    device_framework_hs_len: usize = 0,
    device: Device = .{},
    speed: usize = 0,
    string_framework: ?[*]u8 = null,
    string_framework_len: usize = 0,
    language_id_framework: ?[*]u8 = null,
    language_id_framework_len: usize = 0,
    interface_class_array: [max_interfaces]?*Class = @splat(null),
    change_fn: ?*const fn (usize) u32 = null,
    dcd: Dcd = .{},
};

pub const CdcAcmConfig = struct {
    activate: ?*const fn (?*anyopaque) void = null,
    deactivate: ?*const fn (?*anyopaque) void = null,
    parameter_change: ?*const fn (?*anyopaque) void = null,
};

pub const HidEvent = struct {
    report_id: u32 = 0,
    report_type: u32 = 0,
    length: u32 = 0,
    buffer: [64]u8 = @splat(0),
};

pub const HidConfig = struct {
    activate: ?*const fn (?*anyopaque) void = null,
    deactivate: ?*const fn (?*anyopaque) void = null,
    report_address: ?[*]const u8 = null,
    report_id: u32 = 0,
    report_length: u32 = 0,
    callback: ?*const fn (?*anyopaque, *HidEvent) u32 = null,
    get_callback: ?*const fn (?*anyopaque, *HidEvent) u32 = null,
};

pub const StorageLunConfig = struct {
    last_lba: u32 = 0,
    block_length: u32 = 0,
    media_type: u32 = 0,
    removable_flag: u32 = 0,
    read_only_flag: u32 = 0,
    media_id: u32 = 0,
    request_sense_status: u32 = 0,
    disk_status: u32 = 0,
    last_session_state: u32 = 0,
    prevent_medium_removal: u32 = 0,
    medium_loaded_status: u32 = 0,
    media_read: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) u32 = null,
    media_write: ?*const fn (?*anyopaque, u32, [*]u8, u32, u32, *u32) u32 = null,
    media_flush: ?*const fn (?*anyopaque, u32, u32, u32, *u32) u32 = null,
    media_status: ?*const fn (?*anyopaque, u32, u32, *u32) u32 = null,
    media_notification: ?*const fn (?*anyopaque, u32, u32, u32, *u32) u32 = null,
    media_start_stop: ?*const fn (?*anyopaque, u32, u32, u32, u32) u32 = null,
};

pub const StorageConfig = struct {
    activate: ?*const fn (?*anyopaque) void = null,
    deactivate: ?*const fn (?*anyopaque) void = null,
    number_lun: u32 = 0,
    lun: [max_storage_lun]StorageLunConfig = .{ .{}, .{} },
    vendor_id: ?[*]const u8 = null,
    product_id: ?[*]const u8 = null,
    product_rev: ?[*]const u8 = null,
    product_serial: ?[*]const u8 = null,
};

pub const StorageInstance = struct {
    interface: ?*Interface = null,
    number_lun: u32 = 0,
    lun: [max_storage_lun]StorageLunConfig = .{ .{}, .{} },
    host_len: usize = 0,
    cbw_flags: u8 = 0,
    cbw_lun: u8 = 0,
    scsi_tag: usize = 0,
    csw_residue: usize = 0,
    csw_status: usize = 0,
    activate: ?*const fn (?*anyopaque) void = null,
    deactivate: ?*const fn (?*anyopaque) void = null,
    vendor_id: ?[*]const u8 = null,
    product_id: ?[*]const u8 = null,
    product_rev: ?[*]const u8 = null,
    product_serial: ?[*]const u8 = null,
    ep_out: ?*Endpoint = null,
    ep_in: ?*Endpoint = null,
};

pub const DfuConfig = struct {
    will_detach: u32 = 0,
    capabilities: u32 = 0,
    activate: ?*const fn (?*anyopaque) void = null,
    deactivate: ?*const fn (?*anyopaque) void = null,
    read: ?*const fn (?*anyopaque, u32, [*]u8, u32, *u32) u32 = null,
    write: ?*const fn (?*anyopaque, u32, [*]u8, u32, *u32) u32 = null,
    get_status: ?*const fn (?*anyopaque, *u32) u32 = null,
    notify: ?*const fn (?*anyopaque, u32) u32 = null,
    framework: ?[*]u8 = null,
    framework_length: u32 = 0,
};

pub const device_descriptor_structure = [14]u8{
    1, 1, 2, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1,
};

/// Parse a packed little-endian USB descriptor into a naturally aligned
/// struct described by `structure` (field widths 1, 2, or 4 bytes).
pub fn parseDescriptor(raw: []const u8, structure: []const u8, dst: []u8) u32 {
    const mem = std.mem;
    var raw_off: usize = 0;
    var dst_off: usize = 0;
    for (structure) |width| {
        switch (width) {
            1 => {
                if (raw_off + 1 > raw.len or dst_off + 1 > dst.len) return status_error;
                dst[dst_off] = raw[raw_off];
                raw_off += 1;
                dst_off += 1;
            },
            2 => {
                dst_off = mem.alignForward(usize, dst_off, 2);
                if (raw_off + 2 > raw.len or dst_off + 2 > dst.len) return status_error;
                const v = mem.readInt(u16, raw[raw_off..][0..2], .little);
                @memcpy(dst[dst_off .. dst_off + 2], mem.asBytes(&v));
                raw_off += 2;
                dst_off += 2;
            },
            4 => {
                dst_off = mem.alignForward(usize, dst_off, @alignOf(u32));
                if (raw_off + 4 > raw.len or dst_off + 4 > dst.len) return status_error;
                const v = mem.readInt(u32, raw[raw_off..][0..4], .little);
                @memcpy(dst[dst_off .. dst_off + 4], mem.asBytes(&v));
                raw_off += 4;
                dst_off += 4;
            },
            else => return status_error,
        }
    }
    return status_ok;
}
