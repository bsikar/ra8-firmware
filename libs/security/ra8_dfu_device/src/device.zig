//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native `ra8_usb_core` DFU device class entry points for `ra8_dfu_device`: registers the DFU
//! class and backs its callbacks with the `ra8_dfu` MRAM slot programmer.
//!
//! The callbacks program each 64-byte block synchronously; the caller's
//! worker thread only commits the header after end-of-download, through
//! `ra8_dfu_device_worker_step`. DFU_UPLOAD reads straight out of the
//! target slot.
//!
//! Backed by `ra8_dfu`, `ra8_hal`, and `ra8_usb_core`.

const usb_stack = @import("usb_stack");
const device = @import("device");

/// `ra8_err` values this membrane returns itself.
const err_invalid_state: u16 = 0x104;
const err_null_ptr: u16 = 0x504;

/// Class registration arguments for `ra8_usb_core` DFU device registration.
const reg_interface: usize = 1;
const reg_config: usize = 0;

const dfu_abi = @import("ra8_dfu").abi;
const hal_abi = @import("ra8_hal").abi;
const ra8_dfu_program_prepare = dfu_abi.ra8_dfu_program_prepare;
const ra8_dfu_program_image = dfu_abi.ra8_dfu_program_image;
const ra8_dfu_program_commit = dfu_abi.ra8_dfu_program_commit;
const ra8_dfu_slot_seq = dfu_abi.ra8_dfu_slot_seq;
const ra8_dfu_other_slot = dfu_abi.ra8_dfu_other_slot;
const ra8_dfu_slot_base = dfu_abi.ra8_dfu_slot_base;
fn usbDcdInit(speed: u8) u16 {
    if (@import("builtin").is_test) return 0;
    return @import("ra8_usb_dcd").ra8UsbDcdInit(speed);
}
const ra8_usb_device_attach = hal_abi.ra8_usb_device_attach;

/// The single device instance, shared by the DFU USB callbacks and the worker.
var state: device.State = .{};
var class_name: [17:0]u8 = "ra8_usb_class_dfu".*;

/// Binds `device.State` to the real `ra8_dfu` programmer.
const Mram = struct {
    pub fn image(_: Mram, target: device.Slot, offset: u32, bytes: []const u8) u16 {
        if (@import("builtin").is_test) return device.ok;
        return ra8_dfu_program_image(@backingInt(target), offset, bytes.ptr, @intCast(bytes.len));
    }

    pub fn commit(_: Mram, target: device.Slot, img_len: u32, seq: u32) u16 {
        if (@import("builtin").is_test) return device.ok;
        return ra8_dfu_program_commit(@backingInt(target), img_len, seq);
    }

    /// Zero when the other slot has no valid header, when no valid header is present.
    pub fn otherSeq(_: Mram, target: device.Slot) u32 {
        if (@import("builtin").is_test) return 0;
        var seq: u32 = 0;
        _ = ra8_dfu_slot_seq(ra8_dfu_other_slot(@backingInt(target)), &seq);
        return seq;
    }
};

fn mediaStatus() u32 {
    return if (state.mediaOk()) usb_stack.media_status_ok else usb_stack.media_status_error;
}

/// State lives here, so there is nothing to set up or tear down; a
/// deactivate keeps the captured image for the worker to inspect.
fn onActivate(_: ?*anyopaque) void {}

fn onWrite(_: ?*anyopaque, block: u32, data: [*]u8, length: u32, status: *u32) u32 {
    if (block >= device.slot_img_max / device.block_bytes or length > device.block_bytes) {
        state.prog_err = device.err_invalid_size;
        status.* = usb_stack.media_status_error;
        return usb_stack.status_ok;
    }
    state.write(Mram{}, block, data[0..length]);
    status.* = mediaStatus();
    return usb_stack.status_ok;
}

fn onRead(_: ?*anyopaque, block: u32, data: [*]u8, length: u32, actual: *u32) u32 {
    actual.* = 0;
    if (block >= device.slot_img_max / device.block_bytes or length > device.block_bytes) {
        return usb_stack.status_ok;
    }
    const base = ra8_dfu_slot_base(@backingInt(state.target));
    if (base == 0) return usb_stack.status_ok;
    const span = state.readSpan(block, length) orelse {
        return usb_stack.status_ok;
    };
    if (@as(u64, span.offset) + @as(u64, span.len) > device.slot_img_max) {
        return usb_stack.status_ok;
    }
    const src: [*]const u8 = @ptrFromInt(base + span.offset);
    @memcpy(data[0..span.len], src[0..span.len]);
    actual.* = span.len;
    return usb_stack.status_ok;
}

fn onGetStatus(_: ?*anyopaque, status: *u32) u32 {
    status.* = mediaStatus();
    return usb_stack.status_ok;
}

fn onNotify(_: ?*anyopaque, notification: u32) u32 {
    if (notification == usb_stack.notification_end_download) state.manifest = true;
    return usb_stack.status_ok;
}

fn registerClass(framework: []u8) u32 {
    const cfg = usb_stack.DfuConfig{
        .will_detach = 0,
        .capabilities = usb_stack.capability_can_download | usb_stack.capability_can_upload,
        .activate = onActivate,
        .deactivate = onActivate,
        .read = onRead,
        .write = onWrite,
        .get_status = onGetStatus,
        .notify = onNotify,
        .framework = framework.ptr,
        .framework_length = @intCast(framework.len),
    };
    return usb_stack.registerDfuClass(&class_name, reg_interface, reg_config, &cfg);
}

pub fn ra8_dfu_device_set_target(target: u8) void {
    state.setTarget(target);
}

pub fn ra8_dfu_device_start(
    speed: u8,
    pool: ?*anyopaque,
    pool_bytes: u32,
    framework: ?[*]u8,
    framework_len: u32,
    strings: ?[*]u8,
    strings_len: u32,
    langids: ?[*]u8,
    langids_len: u32,
) u16 {
    const fw = framework orelse return err_null_ptr;
    if (pool == null or strings == null or langids == null) return err_null_ptr;
    if (usb_stack.systemInit(pool, pool_bytes, null, 0) != usb_stack.status_ok) return err_invalid_state;
    if (usb_stack.deviceStackInit(null, 0, fw, framework_len, strings, strings_len, langids, langids_len, null) != usb_stack.status_ok) {
        return err_invalid_state;
    }
    if (registerClass(fw[0..framework_len]) != usb_stack.status_ok) return err_invalid_state;
    const dcd_err = usbDcdInit(speed);
    if (dcd_err != device.ok) return dcd_err;
    // Opened here, in thread context, so the per-block program path never
    // runs the controller bring-up (which logs over UART) from a USB
    // control request.
    const prep_err = ra8_dfu_program_prepare(@backingInt(state.target));
    if (prep_err != device.ok) return prep_err;
    state.prepared = true;
    return ra8_usb_device_attach(speed, true);
}

pub fn ra8_dfu_device_worker_step() u16 {
    return state.workerStep(Mram{});
}

pub fn ra8_dfu_device_image_len() u32 {
    return state.img_len;
}

pub fn ra8_dfu_device_block_writes() u32 {
    return state.writes;
}

pub fn ra8_dfu_device_manifested() bool {
    return state.manifest;
}

pub fn ra8_dfu_device_last_error() u16 {
    return state.prog_err;
}

pub fn ra8_dfu_device_committed() bool {
    return state.committed;
}

test "ra8_dfu_device onWrite rejects out-of-bounds block and oversize length" {
    const testing = @import("std").testing;
    state = .{};
    var data: [64]u8 = @splat(0x5A);
    var status: u32 = usb_stack.media_status_ok;
    const rc_block = onWrite(null, device.slot_img_max / device.block_bytes, &data, 64, &status);
    try testing.expectEqual(usb_stack.status_ok, rc_block);
    try testing.expectEqual(usb_stack.media_status_error, status);
    try testing.expectEqual(device.err_invalid_size, state.prog_err);

    state = .{};
    status = usb_stack.media_status_ok;
    const rc_len = onWrite(null, 0, &data, device.block_bytes + 1, &status);
    try testing.expectEqual(usb_stack.status_ok, rc_len);
    try testing.expectEqual(usb_stack.media_status_error, status);
    try testing.expectEqual(device.err_invalid_size, state.prog_err);
}
