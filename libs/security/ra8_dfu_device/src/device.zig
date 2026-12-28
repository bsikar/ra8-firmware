//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported USBX DFU device class entry points for `ra8_dfu_device`: registers the USBX DFU
//! class and backs its callbacks with the `ra8_dfu` MRAM slot programmer.
//!
//! The callbacks program each 64-byte block synchronously; the caller's
//! worker thread only commits the header after end-of-download, through
//! `ra8_dfu_device_worker_step`. DFU_UPLOAD reads straight out of the
//! target slot.
//!
//! `ra8_dfu`, the HAL and USBX are reached through their C ABIs, so an app
//! that names this archive also links those.

const usbx = @import("usbx");
const device = @import("device");

/// `ra8_err_t` values this membrane returns itself.
const err_invalid_state: u16 = 0x104;
const err_null_ptr: u16 = 0x504;

/// Class registration arguments, for USBX DFU device registration.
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
const test_dcd_stub = struct {
    extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16;
};
fn ux_dcd_ra8_usb_initialize(speed: u8) u16 {
    if (@import("builtin").is_test) return test_dcd_stub.ux_dcd_ra8_usb_initialize(speed);
    return @import("ux_dcd_ra8_usb").ux_dcd_ra8_usb_initialize(speed);
}
const ra8_usb_device_attach = hal_abi.ra8_usb_device_attach;

/// The single device instance, shared by the USBX callbacks and the worker.
var state: device.State = .{};
var class_name: [18:0]u8 = "ux_slave_class_dfu".*;

/// Binds `device.State` to the real `ra8_dfu` programmer.
const Mram = struct {
    pub fn image(_: Mram, target: device.Slot, offset: u32, bytes: []const u8) u16 {
        return ra8_dfu_program_image(@backingInt(target), offset, bytes.ptr, @intCast(bytes.len));
    }

    pub fn commit(_: Mram, target: device.Slot, img_len: u32, seq: u32) u16 {
        return ra8_dfu_program_commit(@backingInt(target), img_len, seq);
    }

    /// Zero when the other slot has no valid header, when no valid header is present.
    pub fn otherSeq(_: Mram, target: device.Slot) u32 {
        var seq: u32 = 0;
        _ = ra8_dfu_slot_seq(ra8_dfu_other_slot(@backingInt(target)), &seq);
        return seq;
    }
};

fn mediaStatus() usize {
    return if (state.mediaOk()) usbx.media_status_ok else usbx.media_status_error;
}

/// State lives here, so there is nothing to set up or tear down; a
/// deactivate keeps the captured image for the worker to inspect.
fn onActivate(_: ?*anyopaque) callconv(.c) void {}

fn onWrite(_: ?*anyopaque, block: usize, data: [*]u8, length: usize, status: *usize) callconv(.c) u32 {
    if (block >= device.slot_img_max / device.block_bytes or length > device.block_bytes) {
        state.prog_err = device.err_invalid_size;
        status.* = usbx.media_status_error;
        return usbx.success;
    }
    state.write(Mram{}, @intCast(block), data[0..length]);
    status.* = mediaStatus();
    return usbx.success;
}

fn onRead(_: ?*anyopaque, block: usize, data: [*]u8, length: usize, actual: *usize) callconv(.c) u32 {
    actual.* = 0;
    if (block >= device.slot_img_max / device.block_bytes or length > device.block_bytes) {
        return usbx.success;
    }
    const base = ra8_dfu_slot_base(@backingInt(state.target));
    if (base == 0) return usbx.success;
    const span = state.readSpan(@intCast(block), @intCast(length)) orelse {
        return usbx.success;
    };
    if (@as(u64, span.offset) + @as(u64, span.len) > device.slot_img_max) {
        return usbx.success;
    }
    const src: [*]const u8 = @ptrFromInt(base + span.offset);
    @memcpy(data[0..span.len], src[0..span.len]);
    actual.* = span.len;
    return usbx.success;
}

fn onGetStatus(_: ?*anyopaque, status: *usize) callconv(.c) u32 {
    status.* = mediaStatus();
    return usbx.success;
}

fn onNotify(_: ?*anyopaque, notification: usize) callconv(.c) u32 {
    if (notification == usbx.notification_end_download) state.manifest = true;
    return usbx.success;
}

fn registerClass(framework: []u8) u32 {
    var parameter = usbx.DfuParameter{
        .will_detach = 0,
        .capabilities = usbx.capability_can_download | usbx.capability_can_upload,
        .instance_activate = onActivate,
        .instance_deactivate = onActivate,
        .read = onRead,
        .write = onWrite,
        .get_status = onGetStatus,
        .notify = onNotify,
        .framework = framework.ptr,
        .framework_length = @intCast(framework.len),
    };
    return usbx._ux_device_stack_class_register(&class_name, usbx._ux_device_class_dfu_entry, reg_interface, reg_config, &parameter);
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
    if (usbx._ux_system_initialize(pool, pool_bytes, null, 0) != usbx.success) return err_invalid_state;
    if (usbx._ux_device_stack_initialize(null, 0, fw, framework_len, strings, strings_len, langids, langids_len, null) != usbx.success) {
        return err_invalid_state;
    }
    if (registerClass(fw[0..framework_len]) != usbx.success) return err_invalid_state;
    const dcd_err = ux_dcd_ra8_usb_initialize(speed);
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

comptime {
    if (@import("builtin").is_test) {
        const Stub = struct {
            fn progImg(_: u8, _: u32, _: [*]const u8, _: u32) callconv(.c) u16 {
                return 0;
            }
            fn progCommit(_: u8, _: u32, _: u32) callconv(.c) u16 {
                return 0;
            }
            fn slotSeq(_: u8, out: ?*u32) callconv(.c) u16 {
                if (out) |p| p.* = 0;
                return 0;
            }
            fn otherSlot(s: u8) callconv(.c) u8 {
                return s ^ 1;
            }
            fn progPrep(_: u8) callconv(.c) u16 {
                return 0;
            }
            fn slotBase(_: u8) callconv(.c) usize {
                return 0;
            }
            fn usbAttach(_: bool) callconv(.c) void {}
            fn uxDcdInit(_: u8) callconv(.c) u16 {
                return 0;
            }
            fn uxSysInit(_: ?*anyopaque, _: usize, _: ?*anyopaque, _: usize) callconv(.c) u32 {
                return 0;
            }
            fn uxStackInit(_: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?[*]u8, _: usize, _: ?usbx.SlaveChange) callconv(.c) u32 {
                return 0;
            }
            fn uxClassReg(_: ?[*:0]u8, _: usbx.ClassEntry, _: usize, _: usize, _: ?*anyopaque) callconv(.c) u32 {
                return 0;
            }
            fn uxDfuEntry(_: ?*anyopaque) callconv(.c) u32 {
                return 0;
            }
        };
        @export(&Stub.progImg, .{ .name = "ra8_dfu_program_image", .linkage = .weak });
        @export(&Stub.progCommit, .{ .name = "ra8_dfu_program_commit", .linkage = .weak });
        @export(&Stub.slotSeq, .{ .name = "ra8_dfu_slot_seq", .linkage = .weak });
        @export(&Stub.otherSlot, .{ .name = "ra8_dfu_other_slot", .linkage = .weak });
        @export(&Stub.progPrep, .{ .name = "ra8_dfu_program_prepare", .linkage = .weak });
        @export(&Stub.slotBase, .{ .name = "ra8_dfu_slot_base", .linkage = .weak });
        @export(&Stub.usbAttach, .{ .name = "ra8_usb_device_attach", .linkage = .weak });
        @export(&Stub.uxDcdInit, .{ .name = "ux_dcd_ra8_usb_initialize", .linkage = .weak });
        @export(&Stub.uxSysInit, .{ .name = "_ux_system_initialize", .linkage = .weak });
        @export(&Stub.uxStackInit, .{ .name = "_ux_device_stack_initialize", .linkage = .weak });
        @export(&Stub.uxClassReg, .{ .name = "_ux_device_stack_class_register", .linkage = .weak });
        @export(&Stub.uxDfuEntry, .{ .name = "_ux_device_class_dfu_entry", .linkage = .weak });
    }
}

test "ra8_dfu_device onWrite rejects out-of-bounds block and oversize length" {
    const testing = @import("std").testing;
    state = .{};
    var data: [64]u8 = @splat(0x5A);
    var status: usize = usbx.media_status_ok;
    const rc_block = onWrite(null, device.slot_img_max / device.block_bytes, &data, 64, &status);
    try testing.expectEqual(usbx.success, rc_block);
    try testing.expectEqual(usbx.media_status_error, status);
    try testing.expectEqual(device.err_invalid_size, state.prog_err);

    state = .{};
    status = usbx.media_status_ok;
    const rc_len = onWrite(null, 0, &data, device.block_bytes + 1, &status);
    try testing.expectEqual(usbx.success, rc_len);
    try testing.expectEqual(usbx.media_status_error, status);
    try testing.expectEqual(device.err_invalid_size, state.prog_err);
}
