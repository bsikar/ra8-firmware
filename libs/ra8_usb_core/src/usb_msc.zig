//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX Bulk-Only Mass Storage (MSC BOT) device class compatibility layer.
//! Delegates SCSI INQUIRY (0x12) to `ux_device_class_storage_inquiry.zig`.

const std = @import("std");
const t = @import("usb_types");
const dev = @import("usb_device.zig");
const sys = @import("usb_system.zig");

const k_thread_stack_bytes: usize = 2048;
const k_data_buf_bytes: usize = 4096;
const k_cbw_len: usize = 31;
const k_csw_len: usize = 13;
const k_csw_passed: u8 = 0x00;
const k_csw_failed: u8 = 0x01;
const k_csw_phase_error: u8 = 0x02;

extern fn _ux_device_class_storage_inquiry(
    storage: ?*t.UxSlaveClassStorage,
    lun: usize,
    ep_in: ?*t.UxSlaveEndpoint,
    ep_out: ?*t.UxSlaveEndpoint,
    cbwcb: ?[*]u8,
) callconv(.c) u32;

var s_storage: t.UxSlaveClassStorage = .{};
var s_thread_running: bool = false;
var s_thread_stack: [k_thread_stack_bytes]u8 align(8) = @splat(0);
var s_data_buf: [k_data_buf_bytes]u8 align(4) = @splat(0);
var s_cbw_buf: [64]u8 align(4) = @splat(0);
var s_csw_buf: [k_csw_len]u8 align(4) = @splat(0);
var s_thread_name = "ux_msc_bot".*;

pub fn resetState() void {
    s_storage = .{};
    s_thread_running = false;
}

fn be32(p: [*]const u8) u32 {
    return (@as(u32, p[0]) << 24) | (@as(u32, p[1]) << 16) | (@as(u32, p[2]) << 8) | p[3];
}

fn be16(p: [*]const u8) u16 {
    return (@as(u16, p[0]) << 8) | p[1];
}

fn putBe32(p: [*]u8, v: u32) void {
    p[0] = @truncate(v >> 24);
    p[1] = @truncate(v >> 16);
    p[2] = @truncate(v >> 8);
    p[3] = @truncate(v);
}

fn putLe32(p: [*]u8, v: u32) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> 8);
    p[2] = @truncate(v >> 16);
    p[3] = @truncate(v >> 24);
}

fn sendBulkIn(ep_in: *t.UxSlaveEndpoint, ptr: [*]u8, len: usize) u32 {
    const tr = &ep_in.ux_slave_endpoint_transfer_request;
    tr.ux_slave_transfer_request_data_pointer = ptr;
    tr.ux_slave_transfer_request_current_data_pointer = ptr;
    tr.ux_slave_transfer_request_timeout = t.UX_WAIT_FOREVER;
    return dev._ux_device_stack_transfer_request(tr, len, len);
}

fn recvBulkOut(ep_out: *t.UxSlaveEndpoint, ptr: [*]u8, len: usize) u32 {
    const tr = &ep_out.ux_slave_endpoint_transfer_request;
    tr.ux_slave_transfer_request_data_pointer = ptr;
    tr.ux_slave_transfer_request_current_data_pointer = ptr;
    tr.ux_slave_transfer_request_timeout = t.UX_WAIT_FOREVER;
    return dev._ux_device_stack_transfer_request(tr, len, len);
}

fn sendCsw(ep_in: *t.UxSlaveEndpoint) void {
    s_csw_buf[0] = 'U';
    s_csw_buf[1] = 'S';
    s_csw_buf[2] = 'B';
    s_csw_buf[3] = 'S';
    putLe32(s_csw_buf[4..].ptr, @truncate(s_storage.ux_slave_class_storage_scsi_tag));
    putLe32(s_csw_buf[8..].ptr, @truncate(s_storage.ux_slave_class_storage_csw_residue));
    s_csw_buf[12] = @truncate(s_storage.ux_slave_class_storage_csw_status);
    _ = sendBulkIn(ep_in, &s_csw_buf, k_csw_len);
}

fn handleReadWrite10(ep_in: *t.UxSlaveEndpoint, ep_out: *t.UxSlaveEndpoint, lun_idx: usize, cbw: []u8, is_write: bool) void {
    const lun = &s_storage.ux_slave_class_storage_lun[lun_idx];
    const raw_blk_len = lun.ux_slave_class_storage_media_block_length;
    if (raw_blk_len > k_data_buf_bytes) {
        s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
        return;
    }
    const blk_len: u32 = if (raw_blk_len != 0) @intCast(raw_blk_len) else 512;
    var lba: u32 = be32(cbw[17..].ptr);
    var blocks: u32 = be16(cbw[22..].ptr);
    const last_lba: u64 = lun.ux_slave_class_storage_media_last_lba;
    if (blocks > 0) {
        if (@as(u64, lba) + @as(u64, blocks - 1) > std.math.maxInt(u32) or
            (last_lba > 0 and (@as(u64, lba) > last_lba or @as(u64, blocks - 1) > last_lba - @as(u64, lba))))
        {
            lun.ux_slave_class_storage_request_sense_status = 0x00052100; // ILLEGAL REQUEST / LBA out of range
            s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
            return;
        }
    }
    const max_chunk_blocks: u32 = @as(u32, k_data_buf_bytes) / blk_len;

    if (is_write and lun.ux_slave_class_storage_media_read_only_flag != 0) {
        lun.ux_slave_class_storage_request_sense_status = 0x00072700;
        s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
        return;
    }

    while (blocks > 0) {
        const chunk_blocks = @min(blocks, max_chunk_blocks);
        const bytes: usize = @as(usize, chunk_blocks) * @as(usize, blk_len);
        var media_status: usize = 0;
        if (is_write) {
            if (recvBulkOut(ep_out, &s_data_buf, bytes) != t.UX_SUCCESS) {
                s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
                return;
            }
            const wr = lun.ux_slave_class_storage_media_write orelse {
                s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
                return;
            };
            if (wr(&s_storage, lun_idx, &s_data_buf, chunk_blocks, lba, &media_status) != t.UX_SUCCESS) {
                lun.ux_slave_class_storage_request_sense_status = media_status;
                s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
                return;
            }
        } else {
            const rd = lun.ux_slave_class_storage_media_read orelse {
                s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
                return;
            };
            if (rd(&s_storage, lun_idx, &s_data_buf, chunk_blocks, lba, &media_status) != t.UX_SUCCESS) {
                lun.ux_slave_class_storage_request_sense_status = media_status;
                s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
                return;
            }
            if (sendBulkIn(ep_in, &s_data_buf, bytes) != t.UX_SUCCESS) {
                s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
                return;
            }
        }
        lba +%= chunk_blocks;
        blocks -= chunk_blocks;
        if (s_storage.ux_slave_class_storage_csw_residue >= bytes) {
            s_storage.ux_slave_class_storage_csw_residue -= bytes;
        }
    }
    lun.ux_slave_class_storage_request_sense_status = 0;
    s_storage.ux_slave_class_storage_csw_status = k_csw_passed;
}

pub fn processCbw(ep_in: *t.UxSlaveEndpoint, ep_out: *t.UxSlaveEndpoint, cbw: []u8) void {
    if (cbw.len < k_cbw_len or cbw[0] != 'U' or cbw[1] != 'S' or cbw[2] != 'B' or cbw[3] != 'C') return;
    s_storage.ux_slave_class_storage_scsi_tag = @as(u32, cbw[4]) | (@as(u32, cbw[5]) << 8) | (@as(u32, cbw[6]) << 16) | (@as(u32, cbw[7]) << 24);
    const host_len: usize = @as(u32, cbw[8]) | (@as(u32, cbw[9]) << 8) | (@as(u32, cbw[10]) << 16) | (@as(u32, cbw[11]) << 24);
    s_storage.ux_slave_class_storage_host_length = host_len;
    s_storage.ux_slave_class_storage_cbw_flags = cbw[12];
    const lun_idx: usize = cbw[13] & 0x0F;
    s_storage.ux_slave_class_storage_cbw_lun = @truncate(lun_idx);
    s_storage.ux_slave_class_storage_csw_residue = host_len;
    s_storage.ux_slave_class_storage_csw_status = k_csw_passed;

    if (lun_idx >= s_storage.ux_slave_class_storage_number_lun or lun_idx >= t.UX_MAX_SLAVE_LUN) {
        s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
        sendCsw(ep_in);
        return;
    }

    const lun = &s_storage.ux_slave_class_storage_lun[lun_idx];
    const opcode = cbw[15];
    switch (opcode) {
        0x12 => { // INQUIRY
            ep_in.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &s_data_buf;
            _ = _ux_device_class_storage_inquiry(&s_storage, lun_idx, ep_in, ep_out, cbw[15..].ptr);
        },
        0x00 => { // TEST_UNIT_READY
            var ms: usize = 0;
            if (lun.ux_slave_class_storage_media_status) |fn_st| {
                if (fn_st(&s_storage, lun_idx, lun.ux_slave_class_storage_media_id, &ms) != t.UX_SUCCESS) {
                    lun.ux_slave_class_storage_request_sense_status = ms;
                    s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
                }
            }
        },
        0x03 => { // REQUEST_SENSE
            @memset(s_data_buf[0..18], 0);
            const sense: u32 = @truncate(lun.ux_slave_class_storage_request_sense_status);
            s_data_buf[0] = 0x70;
            s_data_buf[2] = @truncate(sense >> 16);
            s_data_buf[7] = 10;
            s_data_buf[12] = @truncate(sense >> 8);
            s_data_buf[13] = @truncate(sense);
            const n = @min(@as(usize, 18), host_len);
            _ = sendBulkIn(ep_in, &s_data_buf, n);
            s_storage.ux_slave_class_storage_csw_residue -|= n;
        },
        0x25 => { // READ_CAPACITY(10)
            putBe32(s_data_buf[0..].ptr, @truncate(lun.ux_slave_class_storage_media_last_lba));
            putBe32(s_data_buf[4..].ptr, @truncate(lun.ux_slave_class_storage_media_block_length));
            const n = @min(@as(usize, 8), host_len);
            _ = sendBulkIn(ep_in, &s_data_buf, n);
            s_storage.ux_slave_class_storage_csw_residue -|= n;
        },
        0x23 => { // READ_FORMAT_CAPACITIES
            @memset(s_data_buf[0..12], 0);
            s_data_buf[3] = 8;
            putBe32(s_data_buf[4..].ptr, @truncate(lun.ux_slave_class_storage_media_last_lba +% 1));
            putBe32(s_data_buf[8..].ptr, @truncate(lun.ux_slave_class_storage_media_block_length));
            s_data_buf[8] = 0x02;
            const n = @min(@as(usize, 12), host_len);
            _ = sendBulkIn(ep_in, &s_data_buf, n);
            s_storage.ux_slave_class_storage_csw_residue -|= n;
        },
        0x1A => { // MODE_SENSE(6)
            @memset(s_data_buf[0..4], 0);
            s_data_buf[0] = 3;
            s_data_buf[2] = if (lun.ux_slave_class_storage_media_read_only_flag != 0) 0x80 else 0x00;
            const n = @min(@as(usize, 4), host_len);
            _ = sendBulkIn(ep_in, &s_data_buf, n);
            s_storage.ux_slave_class_storage_csw_residue -|= n;
        },
        0x1E => {
            lun.ux_slave_class_storage_prevent_medium_removal = cbw[19] & 0x01;
        },
        0x1B => {
            if (lun.ux_slave_class_storage_media_start_stop) |ss| {
                _ = ss(&s_storage, lun_idx, cbw[19] >> 4, cbw[19] & 1, (cbw[19] >> 1) & 1);
            }
        },
        0x28 => handleReadWrite10(ep_in, ep_out, lun_idx, cbw, false),
        0x2A => handleReadWrite10(ep_in, ep_out, lun_idx, cbw, true),
        0x35 => {
            if (lun.ux_slave_class_storage_media_flush) |fl| {
                var ms: usize = 0;
                _ = fl(&s_storage, lun_idx, 0, 0, &ms);
            }
        },
        else => {
            lun.ux_slave_class_storage_request_sense_status = 0x00052000;
            s_storage.ux_slave_class_storage_csw_status = k_csw_failed;
            if (host_len > 0) {
                if ((cbw[12] & 0x80) != 0) _ = dev._ux_device_stack_endpoint_stall(ep_in) else _ = dev._ux_device_stack_endpoint_stall(ep_out);
            }
        },
    }
    _ = k_csw_phase_error;
    sendCsw(ep_in);
}

fn storageThreadEntry(_: usize) callconv(.c) void {
    while (s_thread_running) {
        const ep_in = s_storage.ux_device_class_storage_ep_in orelse {
            _ = t._tx_thread_sleep(1);
            continue;
        };
        const ep_out = s_storage.ux_device_class_storage_ep_out orelse {
            _ = t._tx_thread_sleep(1);
            continue;
        };
        if (recvBulkOut(ep_out, &s_cbw_buf, k_cbw_len) == t.UX_SUCCESS) {
            processCbw(ep_in, ep_out, &s_cbw_buf);
        }
    }
}

pub export fn _ux_device_class_storage_entry(command: ?*t.UxSlaveClassCommand) callconv(.c) u32 {
    const cmd = command orelse return t.UX_ERROR;
    switch (cmd.ux_slave_class_command_request) {
        t.UX_SLAVE_CLASS_COMMAND_INITIALIZE => {
            s_storage = .{};
            if (cmd.ux_slave_class_command_parameter) |p| {
                const param: *const t.UxSlaveClassStorageParameter = @ptrCast(@alignCast(p));
                s_storage.ux_slave_class_storage_instance_activate = param.ux_slave_class_storage_instance_activate;
                s_storage.ux_slave_class_storage_instance_deactivate = param.ux_slave_class_storage_instance_deactivate;
                s_storage.ux_slave_class_storage_number_lun = @min(param.ux_slave_class_storage_parameter_number_lun, t.UX_MAX_SLAVE_LUN);
                s_storage.ux_slave_class_storage_lun = param.ux_slave_class_storage_parameter_lun;
                s_storage.ux_slave_class_storage_vendor_id = param.ux_slave_class_storage_parameter_vendor_id;
                s_storage.ux_slave_class_storage_product_id = param.ux_slave_class_storage_parameter_product_id;
                s_storage.ux_slave_class_storage_product_rev = param.ux_slave_class_storage_parameter_product_rev;
                s_storage.ux_slave_class_storage_product_serial = param.ux_slave_class_storage_parameter_product_serial;
            }
            if (cmd.ux_slave_class_command_class_ptr) |cls| {
                cls.ux_slave_class_instance = &s_storage;
                s_thread_running = true;
                _ = t._tx_thread_create(&cls.ux_slave_class_thread, &s_thread_name, storageThreadEntry, 0, &s_thread_stack, s_thread_stack.len, t.UX_THREAD_PRIORITY_CLASS, t.UX_THREAD_PRIORITY_CLASS, 0, 1);
            }
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_UNINITIALIZE => {
            s_thread_running = false;
            if (cmd.ux_slave_class_command_class_ptr) |cls| {
                _ = t._tx_thread_terminate(&cls.ux_slave_class_thread);
                _ = t._tx_thread_delete(&cls.ux_slave_class_thread);
            }
            s_storage = .{};
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_ACTIVATE => {
            if (cmd.ux_slave_class_command_interface) |ip| {
                const iface: *t.UxSlaveInterface = @ptrCast(@alignCast(ip));
                s_storage.ux_slave_class_storage_interface = iface;
                iface.ux_slave_interface_class_instance = &s_storage;
                var cur = iface.ux_slave_interface_first_endpoint;
                var ep_steps: usize = 0;
                while (cur) |ep| {
                    if (ep_steps >= 32) break;
                    ep_steps += 1;
                    if ((ep.ux_slave_endpoint_descriptor.bEndpointAddress & 0x80) != 0) {
                        s_storage.ux_device_class_storage_ep_in = ep;
                    } else {
                        s_storage.ux_device_class_storage_ep_out = ep;
                    }
                    cur = ep.ux_slave_endpoint_next_endpoint;
                }
            }
            if (s_storage.ux_slave_class_storage_instance_activate) |act| act(&s_storage);
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_DEACTIVATE => {
            if (s_storage.ux_slave_class_storage_instance_deactivate) |deact| deact(&s_storage);
            s_storage.ux_device_class_storage_ep_in = null;
            s_storage.ux_device_class_storage_ep_out = null;
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_REQUEST => {
            const tr: *t.UxSlaveTransfer = @ptrCast(@alignCast(cmd.ux_slave_class_command_parameter orelse return t.UX_ERROR));
            const slave = sys._ux_system_slave orelse return t.UX_ERROR;
            const setup = &tr.ux_slave_transfer_request_setup;
            const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);
            if (setup[1] == 0xFE) { // GET_MAX_LUN
                const max_lun: u8 = if (s_storage.ux_slave_class_storage_number_lun > 0)
                    @truncate(s_storage.ux_slave_class_storage_number_lun - 1)
                else
                    0;
                return dev.replyEp0In(slave, tr, &[_]u8{max_lun}, w_len);
            }
            if (setup[1] == 0xFF) return t.UX_SUCCESS; // BOT_RESET
            return t.UX_ERROR;
        },
        else => return t.UX_SUCCESS,
    }
}
