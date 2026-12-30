//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX Bulk-Only Mass Storage (MSC BOT) device class compatibility layer.
//! Delegates SCSI INQUIRY (0x12) to `ux_device_class_storage_inquiry.zig`.

const std = @import("std");
const t = @import("usb_types");
const dev = @import("usb_device.zig");
const inquiry = @import("ux_device_class_storage_inquiry.zig");
const sys = @import("usb_system.zig");

const thread_stack_bytes: usize = 2048;
const data_buf_bytes: usize = 4096;
const cbw_len: usize = 31;
const csw_len: usize = 13;
const csw_passed: u8 = 0x00;
const csw_failed: u8 = 0x01;
const csw_phase_error: u8 = 0x02;

var storage_state: t.UxSlaveClassStorage = .{};
var thread_running: bool = false;
var thread_stack: [thread_stack_bytes]u8 align(8) = @splat(0);
var data_buf: [data_buf_bytes]u8 align(4) = @splat(0);
var cbw_buf: [64]u8 align(4) = @splat(0);
var csw_buf: [csw_len]u8 align(4) = @splat(0);
var thread_name = "ux_msc_bot".*;

pub fn resetState() void {
    storage_state = .{};
    thread_running = false;
}

fn be32(p: []const u8) u32 {
    return std.mem.readInt(u32, p[0..4], .big);
}

fn be16(p: []const u8) u16 {
    return std.mem.readInt(u16, p[0..2], .big);
}

fn putBe32(p: []u8, v: u32) void {
    std.mem.writeInt(u32, p[0..4], v, .big);
}

fn putLe32(p: []u8, v: u32) void {
    std.mem.writeInt(u32, p[0..4], v, .little);
}

fn sendBulkIn(ep_in: *t.UxSlaveEndpoint, buf: []u8) u32 {
    const tr = &ep_in.ux_slave_endpoint_transfer_request;
    tr.ux_slave_transfer_request_data_pointer = buf.ptr;
    tr.ux_slave_transfer_request_current_data_pointer = buf.ptr;
    tr.ux_slave_transfer_request_timeout = t.UX_WAIT_FOREVER;
    return dev.transferRequest(tr, buf.len, buf.len);
}

fn recvBulkOut(ep_out: *t.UxSlaveEndpoint, buf: []u8) u32 {
    const tr = &ep_out.ux_slave_endpoint_transfer_request;
    tr.ux_slave_transfer_request_data_pointer = buf.ptr;
    tr.ux_slave_transfer_request_current_data_pointer = buf.ptr;
    tr.ux_slave_transfer_request_timeout = t.UX_WAIT_FOREVER;
    return dev.transferRequest(tr, buf.len, buf.len);
}

fn sendCsw(ep_in: *t.UxSlaveEndpoint) void {
    csw_buf[0] = 'U';
    csw_buf[1] = 'S';
    csw_buf[2] = 'B';
    csw_buf[3] = 'S';
    putLe32(csw_buf[4..], @truncate(storage_state.ux_slave_class_storage_scsi_tag));
    putLe32(csw_buf[8..], @truncate(storage_state.ux_slave_class_storage_csw_residue));
    csw_buf[12] = @truncate(storage_state.ux_slave_class_storage_csw_status);
    _ = sendBulkIn(ep_in, csw_buf[0..csw_len]);
}

fn handleReadWrite10(ep_in: *t.UxSlaveEndpoint, ep_out: *t.UxSlaveEndpoint, lun_idx: usize, cbw: []u8, is_write: bool) void {
    const lun = &storage_state.ux_slave_class_storage_lun[lun_idx];
    const raw_blk_len = lun.ux_slave_class_storage_media_block_length;
    if (raw_blk_len > data_buf_bytes) {
        storage_state.ux_slave_class_storage_csw_status = csw_failed;
        return;
    }
    const blk_len: u32 = if (raw_blk_len != 0) @intCast(raw_blk_len) else 512;
    var lba: u32 = be32(cbw[17..]);
    var blocks: u32 = be16(cbw[22..]);
    const last_lba: u64 = lun.ux_slave_class_storage_media_last_lba;
    if (blocks > 0) {
        // Enforce strict capacity bounds even when `last_lba == 0` (single-block or empty media).
        if (@as(u64, lba) + @as(u64, blocks - 1) > std.math.maxInt(u32) or
            @as(u64, lba) > last_lba or
            @as(u64, blocks - 1) > last_lba - @as(u64, lba))
        {
            lun.ux_slave_class_storage_request_sense_status = 0x00052100; // ILLEGAL REQUEST / LBA out of range
            storage_state.ux_slave_class_storage_csw_status = csw_failed;
            return;
        }
        const total_bytes: u64 = @as(u64, blocks) * @as(u64, blk_len);
        if (total_bytes > storage_state.ux_slave_class_storage_host_length) {
            storage_state.ux_slave_class_storage_csw_status = csw_phase_error;
            return;
        }
    }
    const max_chunk_blocks: u32 = @as(u32, data_buf_bytes) / blk_len;

    if (is_write and lun.ux_slave_class_storage_media_read_only_flag != 0) {
        lun.ux_slave_class_storage_request_sense_status = 0x00072700;
        storage_state.ux_slave_class_storage_csw_status = csw_failed;
        return;
    }

    while (blocks > 0) {
        const chunk_blocks = @min(blocks, max_chunk_blocks);
        const bytes: usize = @as(usize, chunk_blocks) * @as(usize, blk_len);
        var media_status: usize = 0;
        if (is_write) {
            if (recvBulkOut(ep_out, data_buf[0..bytes]) != t.UX_SUCCESS) {
                storage_state.ux_slave_class_storage_csw_status = csw_failed;
                return;
            }
            const wr = lun.ux_slave_class_storage_media_write orelse {
                storage_state.ux_slave_class_storage_csw_status = csw_failed;
                return;
            };
            if (wr(&storage_state, lun_idx, &data_buf, chunk_blocks, lba, &media_status) != t.UX_SUCCESS) {
                lun.ux_slave_class_storage_request_sense_status = media_status;
                storage_state.ux_slave_class_storage_csw_status = csw_failed;
                return;
            }
        } else {
            const rd = lun.ux_slave_class_storage_media_read orelse {
                storage_state.ux_slave_class_storage_csw_status = csw_failed;
                return;
            };
            if (rd(&storage_state, lun_idx, &data_buf, chunk_blocks, lba, &media_status) != t.UX_SUCCESS) {
                lun.ux_slave_class_storage_request_sense_status = media_status;
                storage_state.ux_slave_class_storage_csw_status = csw_failed;
                return;
            }
            if (sendBulkIn(ep_in, data_buf[0..bytes]) != t.UX_SUCCESS) {
                storage_state.ux_slave_class_storage_csw_status = csw_failed;
                return;
            }
        }
        lba +%= chunk_blocks;
        blocks -= chunk_blocks;
        if (storage_state.ux_slave_class_storage_csw_residue >= bytes) {
            storage_state.ux_slave_class_storage_csw_residue -= bytes;
        }
    }
    lun.ux_slave_class_storage_request_sense_status = 0;
    storage_state.ux_slave_class_storage_csw_status = csw_passed;
}

pub fn processCbw(ep_in: *t.UxSlaveEndpoint, ep_out: *t.UxSlaveEndpoint, cbw: []u8) void {
    // USB MSC BOT Â§6.2.1: CBW MUST be exactly 31 bytes with valid signature,
    // zero reserved bits in bmCBWFlags/bCBWLUN/bCBWCBLength, and cb_len in 1..16.
    if (cbw.len != cbw_len or cbw[0] != 'U' or cbw[1] != 'S' or cbw[2] != 'B' or cbw[3] != 'C') {
        _ = dev.endpointStall(ep_in);
        _ = dev.endpointStall(ep_out);
        return;
    }
    const cbw_flags = cbw[12];
    const cbw_lun_raw = cbw[13];
    const cb_len_raw = cbw[14];
    const cb_len: u8 = cb_len_raw & 0x1F;
    if ((cbw_flags & 0x7F) != 0 or (cbw_lun_raw & 0xF0) != 0 or (cb_len_raw & 0xE0) != 0 or cb_len == 0 or cb_len > 16) {
        _ = dev.endpointStall(ep_in);
        _ = dev.endpointStall(ep_out);
        return;
    }

    storage_state.ux_slave_class_storage_scsi_tag = @as(u32, cbw[4]) | (@as(u32, cbw[5]) << 8) | (@as(u32, cbw[6]) << 16) | (@as(u32, cbw[7]) << 24);
    const host_len: usize = @as(u32, cbw[8]) | (@as(u32, cbw[9]) << 8) | (@as(u32, cbw[10]) << 16) | (@as(u32, cbw[11]) << 24);
    storage_state.ux_slave_class_storage_host_length = host_len;
    storage_state.ux_slave_class_storage_cbw_flags = cbw_flags;
    const lun_idx: usize = cbw_lun_raw & 0x0F;
    storage_state.ux_slave_class_storage_cbw_lun = @truncate(lun_idx);
    storage_state.ux_slave_class_storage_csw_residue = host_len;
    storage_state.ux_slave_class_storage_csw_status = csw_passed;

    if (lun_idx >= storage_state.ux_slave_class_storage_number_lun or lun_idx >= t.UX_MAX_SLAVE_LUN) {
        storage_state.ux_slave_class_storage_csw_status = csw_failed;
        sendCsw(ep_in);
        return;
    }

    const dir_in = (cbw_flags & 0x80) != 0;
    const lun = &storage_state.ux_slave_class_storage_lun[lun_idx];
    const opcode = cbw[15];

    // Enforce command-specific minimum CDB length and data transfer direction.
    const dir_or_len_bad: bool = switch (opcode) {
        0x12, 0x03, 0x1A => cb_len < 6 or (host_len > 0 and !dir_in),
        0x25, 0x23 => cb_len < 10 or (host_len > 0 and !dir_in),
        0x28 => cb_len < 10 or (host_len > 0 and !dir_in),
        0x2A => cb_len < 10 or (host_len > 0 and dir_in),
        0x1E, 0x1B => cb_len < 6,
        else => false,
    };
    if (dir_or_len_bad) {
        storage_state.ux_slave_class_storage_csw_status = csw_phase_error;
        if (host_len > 0) {
            if (dir_in) _ = dev.endpointStall(ep_in) else _ = dev.endpointStall(ep_out);
        }
        sendCsw(ep_in);
        return;
    }

    switch (opcode) {
        0x12 => { // INQUIRY
            ep_in.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &data_buf;
            _ = inquiry.handleInquiry(&storage_state, lun_idx, ep_in, ep_out, cbw[15..], .{ .stall = dev.endpointStall, .transfer = dev.transferRequest });
        },
        0x00 => { // TEST_UNIT_READY
            var ms: usize = 0;
            if (lun.ux_slave_class_storage_media_status) |fn_st| {
                if (fn_st(&storage_state, lun_idx, lun.ux_slave_class_storage_media_id, &ms) != t.UX_SUCCESS) {
                    lun.ux_slave_class_storage_request_sense_status = ms;
                    storage_state.ux_slave_class_storage_csw_status = csw_failed;
                }
            }
        },
        0x03 => { // REQUEST_SENSE
            @memset(data_buf[0..18], 0);
            const sense: u32 = @truncate(lun.ux_slave_class_storage_request_sense_status);
            data_buf[0] = 0x70;
            data_buf[2] = @truncate(sense >> 16);
            data_buf[7] = 10;
            data_buf[12] = @truncate(sense >> 8);
            data_buf[13] = @truncate(sense);
            const n = @min(@as(usize, 18), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.ux_slave_class_storage_csw_residue -|= n;
        },
        0x25 => { // READ_CAPACITY(10)
            putBe32(data_buf[0..], @truncate(lun.ux_slave_class_storage_media_last_lba));
            putBe32(data_buf[4..], @truncate(lun.ux_slave_class_storage_media_block_length));
            const n = @min(@as(usize, 8), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.ux_slave_class_storage_csw_residue -|= n;
        },
        0x23 => { // READ_FORMAT_CAPACITIES
            @memset(data_buf[0..12], 0);
            data_buf[3] = 8;
            putBe32(data_buf[4..], @truncate(lun.ux_slave_class_storage_media_last_lba +% 1));
            putBe32(data_buf[8..], @truncate(lun.ux_slave_class_storage_media_block_length));
            data_buf[8] = 0x02;
            const n = @min(@as(usize, 12), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.ux_slave_class_storage_csw_residue -|= n;
        },
        0x1A => { // MODE_SENSE(6)
            @memset(data_buf[0..4], 0);
            data_buf[0] = 3;
            data_buf[2] = if (lun.ux_slave_class_storage_media_read_only_flag != 0) 0x80 else 0x00;
            const n = @min(@as(usize, 4), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.ux_slave_class_storage_csw_residue -|= n;
        },
        0x1E => {
            lun.ux_slave_class_storage_prevent_medium_removal = cbw[19] & 0x01;
        },
        0x1B => {
            if (lun.ux_slave_class_storage_media_start_stop) |ss| {
                _ = ss(&storage_state, lun_idx, cbw[19] >> 4, cbw[19] & 1, (cbw[19] >> 1) & 1);
            }
        },
        0x28 => handleReadWrite10(ep_in, ep_out, lun_idx, cbw, false),
        0x2A => handleReadWrite10(ep_in, ep_out, lun_idx, cbw, true),
        0x35 => {
            if (lun.ux_slave_class_storage_media_flush) |fl| {
                var ms: usize = 0;
                _ = fl(&storage_state, lun_idx, 0, 0, &ms);
            }
        },
        else => {
            lun.ux_slave_class_storage_request_sense_status = 0x00052000;
            storage_state.ux_slave_class_storage_csw_status = csw_failed;
            if (host_len > 0) {
                if ((cbw[12] & 0x80) != 0) _ = dev.endpointStall(ep_in) else _ = dev.endpointStall(ep_out);
            }
        },
    }
    _ = csw_phase_error;
    sendCsw(ep_in);
}

fn storageThreadEntry(_: usize) void {
    while (thread_running) {
        const ep_in = storage_state.ux_device_class_storage_ep_in orelse {
            _ = t._tx_thread_sleep(1);
            continue;
        };
        const ep_out = storage_state.ux_device_class_storage_ep_out orelse {
            _ = t._tx_thread_sleep(1);
            continue;
        };
        if (recvBulkOut(ep_out, cbw_buf[0..cbw_len]) == t.UX_SUCCESS) {
            const actual = ep_out.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_actual_length;
            processCbw(ep_in, ep_out, cbw_buf[0..@min(actual, cbw_buf.len)]);
        }
    }
}

pub fn _ux_device_class_storage_entry(command: ?*t.UxSlaveClassCommand) u32 {
    const cmd = command orelse return t.UX_ERROR;
    switch (cmd.ux_slave_class_command_request) {
        t.UX_SLAVE_CLASS_COMMAND_INITIALIZE => {
            storage_state = .{};
            if (cmd.ux_slave_class_command_parameter) |p| {
                const param: *const t.UxSlaveClassStorageParameter = @ptrCast(@alignCast(p));
                storage_state.ux_slave_class_storage_instance_activate = param.ux_slave_class_storage_instance_activate;
                storage_state.ux_slave_class_storage_instance_deactivate = param.ux_slave_class_storage_instance_deactivate;
                storage_state.ux_slave_class_storage_number_lun = @min(param.ux_slave_class_storage_parameter_number_lun, t.UX_MAX_SLAVE_LUN);
                storage_state.ux_slave_class_storage_lun = param.ux_slave_class_storage_parameter_lun;
                storage_state.ux_slave_class_storage_vendor_id = param.ux_slave_class_storage_parameter_vendor_id;
                storage_state.ux_slave_class_storage_product_id = param.ux_slave_class_storage_parameter_product_id;
                storage_state.ux_slave_class_storage_product_rev = param.ux_slave_class_storage_parameter_product_rev;
                storage_state.ux_slave_class_storage_product_serial = param.ux_slave_class_storage_parameter_product_serial;
            }
            if (cmd.ux_slave_class_command_class_ptr) |cls| {
                cls.ux_slave_class_instance = &storage_state;
                thread_running = true;
                _ = t._tx_thread_create(&cls.ux_slave_class_thread, &thread_name, storageThreadEntry, 0, &thread_stack, thread_stack.len, t.UX_THREAD_PRIORITY_CLASS, t.UX_THREAD_PRIORITY_CLASS, 0, 1);
            }
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_UNINITIALIZE => {
            thread_running = false;
            if (cmd.ux_slave_class_command_class_ptr) |cls| {
                _ = t._tx_thread_terminate(&cls.ux_slave_class_thread);
                _ = t._tx_thread_delete(&cls.ux_slave_class_thread);
            }
            storage_state = .{};
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_ACTIVATE => {
            if (cmd.ux_slave_class_command_interface) |ip| {
                const iface: *t.UxSlaveInterface = @ptrCast(@alignCast(ip));
                storage_state.ux_slave_class_storage_interface = iface;
                iface.ux_slave_interface_class_instance = &storage_state;
                var cur = iface.ux_slave_interface_first_endpoint;
                var ep_steps: usize = 0;
                while (cur) |ep| {
                    if (ep_steps >= 32) break;
                    ep_steps += 1;
                    if ((ep.ux_slave_endpoint_descriptor.bEndpointAddress & 0x80) != 0) {
                        storage_state.ux_device_class_storage_ep_in = ep;
                    } else {
                        storage_state.ux_device_class_storage_ep_out = ep;
                    }
                    cur = ep.ux_slave_endpoint_next_endpoint;
                }
            }
            if (storage_state.ux_slave_class_storage_instance_activate) |act| act(&storage_state);
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_DEACTIVATE => {
            if (storage_state.ux_slave_class_storage_instance_deactivate) |deact| deact(&storage_state);
            storage_state.ux_device_class_storage_ep_in = null;
            storage_state.ux_device_class_storage_ep_out = null;
            return t.UX_SUCCESS;
        },
        t.UX_SLAVE_CLASS_COMMAND_REQUEST => {
            const tr: *t.UxSlaveTransfer = @ptrCast(@alignCast(cmd.ux_slave_class_command_parameter orelse return t.UX_ERROR));
            const slave = sys.system_slave orelse return t.UX_ERROR;
            const setup = &tr.ux_slave_transfer_request_setup;
            const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);
            if (setup[1] == 0xFE) { // GET_MAX_LUN
                const max_lun: u8 = if (storage_state.ux_slave_class_storage_number_lun > 0)
                    @truncate(storage_state.ux_slave_class_storage_number_lun - 1)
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

test "usb_msc processCbw enforces exact 31-byte CBW, valid cb_len, direction flags, and last_lba==0 bounds" {
    resetState();
    storage_state.ux_slave_class_storage_number_lun = 1;
    storage_state.ux_slave_class_storage_lun[0].ux_slave_class_storage_media_block_length = 512;
    storage_state.ux_slave_class_storage_lun[0].ux_slave_class_storage_media_last_lba = 0;

    var ep_in: t.UxSlaveEndpoint = .{};
    var ep_out: t.UxSlaveEndpoint = .{};

    // 1. Short CBW (< 31 bytes) must be rejected without touching scsi_tag.
    var short_cbw: [20]u8 = @splat(0);
    @memcpy(short_cbw[0..4], "USBC");
    short_cbw[4] = 0xAA;
    storage_state.ux_slave_class_storage_scsi_tag = 0x1234;
    processCbw(&ep_in, &ep_out, &short_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.ux_slave_class_storage_scsi_tag);

    // 2. Invalid cb_len == 0 or cb_len > 16 must be rejected.
    var bad_len_cbw: [31]u8 = @splat(0);
    @memcpy(bad_len_cbw[0..4], "USBC");
    bad_len_cbw[4] = 0x55;
    bad_len_cbw[14] = 0; // cb_len == 0
    processCbw(&ep_in, &ep_out, &bad_len_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.ux_slave_class_storage_scsi_tag);

    bad_len_cbw[14] = 17; // cb_len == 17 > 16
    processCbw(&ep_in, &ep_out, &bad_len_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.ux_slave_class_storage_scsi_tag);

    // 3. Reserved bmCBWFlags bit must be rejected.
    var bad_flags_cbw: [31]u8 = @splat(0);
    @memcpy(bad_flags_cbw[0..4], "USBC");
    bad_flags_cbw[12] = 0x01; // reserved bit set
    bad_flags_cbw[14] = 10;
    processCbw(&ep_in, &ep_out, &bad_flags_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.ux_slave_class_storage_scsi_tag);

    // 4. READ(10) with OUT direction flag fails with phase error.
    var bad_dir_cbw: [31]u8 = @splat(0);
    @memcpy(bad_dir_cbw[0..4], "USBC");
    bad_dir_cbw[4] = 0x01;
    putLe32(bad_dir_cbw[8..], 512);
    bad_dir_cbw[12] = 0x00; // OUT, invalid for READ(10)
    bad_dir_cbw[14] = 10;
    bad_dir_cbw[15] = 0x28; // READ(10)
    processCbw(&ep_in, &ep_out, &bad_dir_cbw);
    try std.testing.expectEqual(csw_phase_error, storage_state.ux_slave_class_storage_csw_status);

    // 5. READ(10) to LBA 1 when last_lba == 0 MUST fail with LBA out of range (not bypass check).
    var oob_cbw: [31]u8 = @splat(0);
    @memcpy(oob_cbw[0..4], "USBC");
    oob_cbw[4] = 0x02;
    putLe32(oob_cbw[8..], 512);
    oob_cbw[12] = 0x80; // IN
    oob_cbw[14] = 10;
    oob_cbw[15] = 0x28; // READ(10)
    putBe32(oob_cbw[17..], 1); // LBA 1 > last_lba 0
    oob_cbw[23] = 1; // 1 block
    processCbw(&ep_in, &ep_out, &oob_cbw);
    try std.testing.expectEqual(csw_failed, storage_state.ux_slave_class_storage_csw_status);
    try std.testing.expectEqual(@as(usize, 0x00052100), storage_state.ux_slave_class_storage_lun[0].ux_slave_class_storage_request_sense_status);
}
