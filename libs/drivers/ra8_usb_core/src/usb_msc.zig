//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig Bulk-Only Mass Storage (MSC BOT) device class runtime.
//! Delegates SCSI INQUIRY (0x12) to `msc_inquiry.zig`.

const std = @import("std");
const t = @import("usb_types");
const dev = @import("usb_device.zig");
const inquiry = @import("msc_inquiry.zig");
const sys = @import("usb_system.zig");

const thread_stack_bytes: usize = 2048;
const data_buf_bytes: usize = 4096;
const cbw_len: usize = 31;
const csw_len: usize = 13;
const csw_passed: u8 = 0x00;
const csw_failed: u8 = 0x01;
const csw_phase_error: u8 = 0x02;

var storage_state: t.StorageInstance = .{};
var thread_running: bool = false;
var thread_stack: [thread_stack_bytes]u8 align(8) = @splat(0);
var data_buf: [data_buf_bytes]u8 align(4) = @splat(0);
var cbw_buf: [64]u8 align(4) = @splat(0);
var csw_buf: [csw_len]u8 align(4) = @splat(0);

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

fn sendBulkIn(ep_in: *t.Endpoint, buf: []u8) u32 {
    const tr = &ep_in.transfer_request;
    tr.data_ptr = buf.ptr;
    tr.current_data_ptr = buf.ptr;
    tr.timeout = t.wait_forever;
    return dev.transferRequest(tr, buf.len, buf.len);
}

fn recvBulkOut(ep_out: *t.Endpoint, buf: []u8) u32 {
    const tr = &ep_out.transfer_request;
    tr.data_ptr = buf.ptr;
    tr.current_data_ptr = buf.ptr;
    tr.timeout = t.wait_forever;
    return dev.transferRequest(tr, buf.len, buf.len);
}

fn sendCsw(ep_in: *t.Endpoint) void {
    csw_buf[0] = 'U';
    csw_buf[1] = 'S';
    csw_buf[2] = 'B';
    csw_buf[3] = 'S';
    putLe32(csw_buf[4..], @truncate(storage_state.scsi_tag));
    putLe32(csw_buf[8..], @truncate(storage_state.csw_residue));
    csw_buf[12] = @truncate(storage_state.csw_status);
    _ = sendBulkIn(ep_in, csw_buf[0..csw_len]);
}

fn handleReadWrite10(ep_in: *t.Endpoint, ep_out: *t.Endpoint, lun_idx: usize, cbw: []u8, is_write: bool) void {
    const lun = &storage_state.lun[lun_idx];
    const raw_blk_len = lun.block_length;
    if (raw_blk_len > data_buf_bytes) {
        storage_state.csw_status = csw_failed;
        return;
    }
    const blk_len: u32 = if (raw_blk_len != 0) @intCast(raw_blk_len) else 512;
    var lba: u32 = be32(cbw[17..]);
    var blocks: u32 = be16(cbw[22..]);
    const last_lba: u64 = lun.last_lba;
    if (blocks > 0) {
        // Enforce strict capacity bounds even when `last_lba == 0` (single-block or empty media).
        if (@as(u64, lba) + @as(u64, blocks - 1) > std.math.maxInt(u32) or
            @as(u64, lba) > last_lba or
            @as(u64, blocks - 1) > last_lba - @as(u64, lba))
        {
            lun.request_sense_status = 0x00052100; // ILLEGAL REQUEST / LBA out of range
            storage_state.csw_status = csw_failed;
            return;
        }
        const total_bytes: u64 = @as(u64, blocks) * @as(u64, blk_len);
        if (total_bytes > storage_state.host_len) {
            storage_state.csw_status = csw_phase_error;
            return;
        }
    }
    const max_chunk_blocks: u32 = @as(u32, data_buf_bytes) / blk_len;

    if (is_write and lun.read_only_flag != 0) {
        lun.request_sense_status = 0x00072700;
        storage_state.csw_status = csw_failed;
        return;
    }

    while (blocks > 0) {
        const chunk_blocks = @min(blocks, max_chunk_blocks);
        const bytes: usize = @as(usize, chunk_blocks) * @as(usize, blk_len);
        var media_status: u32 = 0;
        if (is_write) {
            if (recvBulkOut(ep_out, data_buf[0..bytes]) != t.status_ok) {
                storage_state.csw_status = csw_failed;
                return;
            }
            const wr = lun.media_write orelse {
                storage_state.csw_status = csw_failed;
                return;
            };
            if (wr(&storage_state, @intCast(lun_idx), &data_buf, chunk_blocks, lba, &media_status) != t.status_ok) {
                lun.request_sense_status = media_status;
                storage_state.csw_status = csw_failed;
                return;
            }
        } else {
            const rd = lun.media_read orelse {
                storage_state.csw_status = csw_failed;
                return;
            };
            if (rd(&storage_state, @intCast(lun_idx), &data_buf, chunk_blocks, lba, &media_status) != t.status_ok) {
                lun.request_sense_status = media_status;
                storage_state.csw_status = csw_failed;
                return;
            }
            if (sendBulkIn(ep_in, data_buf[0..bytes]) != t.status_ok) {
                storage_state.csw_status = csw_failed;
                return;
            }
        }
        lba +%= chunk_blocks;
        blocks -= chunk_blocks;
        if (storage_state.csw_residue >= bytes) {
            storage_state.csw_residue -= bytes;
        }
    }
    lun.request_sense_status = 0;
    storage_state.csw_status = csw_passed;
}

pub fn processCbw(ep_in: *t.Endpoint, ep_out: *t.Endpoint, cbw: []u8) void {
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

    storage_state.scsi_tag = @as(u32, cbw[4]) | (@as(u32, cbw[5]) << 8) | (@as(u32, cbw[6]) << 16) | (@as(u32, cbw[7]) << 24);
    const host_len: usize = @as(u32, cbw[8]) | (@as(u32, cbw[9]) << 8) | (@as(u32, cbw[10]) << 16) | (@as(u32, cbw[11]) << 24);
    storage_state.host_len = host_len;
    storage_state.cbw_flags = cbw_flags;
    const lun_idx: usize = cbw_lun_raw & 0x0F;
    storage_state.cbw_lun = @truncate(lun_idx);
    storage_state.csw_residue = host_len;
    storage_state.csw_status = csw_passed;

    if (lun_idx >= storage_state.number_lun or lun_idx >= t.max_storage_lun) {
        storage_state.csw_status = csw_failed;
        sendCsw(ep_in);
        return;
    }

    const dir_in = (cbw_flags & 0x80) != 0;
    const lun = &storage_state.lun[lun_idx];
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
        storage_state.csw_status = csw_phase_error;
        if (host_len > 0) {
            if (dir_in) _ = dev.endpointStall(ep_in) else _ = dev.endpointStall(ep_out);
        }
        sendCsw(ep_in);
        return;
    }

    switch (opcode) {
        0x12 => { // INQUIRY
            ep_in.transfer_request.data_ptr = &data_buf;
            _ = inquiry.handleInquiry(&storage_state, @intCast(lun_idx), ep_in, ep_out, cbw[15..], .{ .stall = dev.endpointStall, .transfer = dev.transferRequest });
        },
        0x00 => { // TEST_UNIT_READY
            var ms: u32 = 0;
            if (lun.media_status) |fn_st| {
                if (fn_st(&storage_state, @intCast(lun_idx), lun.media_id, &ms) != t.status_ok) {
                    lun.request_sense_status = ms;
                    storage_state.csw_status = csw_failed;
                }
            }
        },
        0x03 => { // REQUEST_SENSE
            @memset(data_buf[0..18], 0);
            const sense: u32 = @truncate(lun.request_sense_status);
            data_buf[0] = 0x70;
            data_buf[2] = @truncate(sense >> 16);
            data_buf[7] = 10;
            data_buf[12] = @truncate(sense >> 8);
            data_buf[13] = @truncate(sense);
            const n = @min(@as(usize, 18), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.csw_residue -|= n;
        },
        0x25 => { // READ_CAPACITY(10)
            putBe32(data_buf[0..], @truncate(lun.last_lba));
            putBe32(data_buf[4..], @truncate(lun.block_length));
            const n = @min(@as(usize, 8), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.csw_residue -|= n;
        },
        0x23 => { // READ_FORMAT_CAPACITIES
            @memset(data_buf[0..12], 0);
            data_buf[3] = 8;
            putBe32(data_buf[4..], @truncate(lun.last_lba +% 1));
            putBe32(data_buf[8..], @truncate(lun.block_length));
            data_buf[8] = 0x02;
            const n = @min(@as(usize, 12), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.csw_residue -|= n;
        },
        0x1A => { // MODE_SENSE(6)
            @memset(data_buf[0..4], 0);
            data_buf[0] = 3;
            data_buf[2] = if (lun.read_only_flag != 0) 0x80 else 0x00;
            const n = @min(@as(usize, 4), host_len);
            _ = sendBulkIn(ep_in, data_buf[0..n]);
            storage_state.csw_residue -|= n;
        },
        0x1E => {
            lun.prevent_medium_removal = cbw[19] & 0x01;
        },
        0x1B => {
            if (lun.media_start_stop) |ss| {
                _ = ss(&storage_state, @intCast(lun_idx), cbw[19] >> 4, cbw[19] & 1, (cbw[19] >> 1) & 1);
            }
        },
        0x28 => handleReadWrite10(ep_in, ep_out, lun_idx, cbw, false),
        0x2A => handleReadWrite10(ep_in, ep_out, lun_idx, cbw, true),
        0x35 => {
            if (lun.media_flush) |fl| {
                var ms: u32 = 0;
                _ = fl(&storage_state, @intCast(lun_idx), 0, 0, &ms);
            }
        },
        else => {
            lun.request_sense_status = 0x00052000;
            storage_state.csw_status = csw_failed;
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
        const ep_in = storage_state.ep_in orelse {
            _ = t.threadSleep(1);
            continue;
        };
        const ep_out = storage_state.ep_out orelse {
            _ = t.threadSleep(1);
            continue;
        };
        if (recvBulkOut(ep_out, cbw_buf[0..cbw_len]) == t.status_ok) {
            const actual = ep_out.transfer_request.actual_len;
            processCbw(ep_in, ep_out, cbw_buf[0..@min(actual, cbw_buf.len)]);
        }
    }
}

pub fn storageClassEntry(command: ?*t.ClassCommand) u32 {
    const cmd = command orelse return t.status_error;
    switch (cmd.request) {
        t.class_cmd_initialize => {
            storage_state = .{};
            if (cmd.parameter) |p| {
                const param: *const t.StorageConfig = @ptrCast(@alignCast(p));
                storage_state.activate = param.activate;
                storage_state.deactivate = param.deactivate;
                storage_state.number_lun = @min(param.number_lun, @as(u32, t.max_storage_lun));
                storage_state.lun = param.lun;
                storage_state.vendor_id = param.vendor_id;
                storage_state.product_id = param.product_id;
                storage_state.product_rev = param.product_rev;
                storage_state.product_serial = param.product_serial;
            }
            if (cmd.class_ptr) |cls| {
                cls.instance = &storage_state;
                thread_running = true;
                _ = t.threadCreate(&cls.thread, "usb_msc_bot", storageThreadEntry, 0, &thread_stack, t.class_thread_priority);
            }
            return t.status_ok;
        },
        t.class_cmd_uninitialize => {
            thread_running = false;
            if (cmd.class_ptr) |cls| {
                _ = t.threadTerminate(&cls.thread);
            }
            storage_state = .{};
            return t.status_ok;
        },
        t.class_cmd_activate => {
            if (cmd.interface) |ip| {
                const iface: *t.Interface = @ptrCast(@alignCast(ip));
                storage_state.interface = iface;
                iface.class_instance = &storage_state;
                var cur = iface.first_endpoint;
                var ep_steps: usize = 0;
                while (cur) |ep| {
                    if (ep_steps >= 32) break;
                    ep_steps += 1;
                    if ((ep.descriptor.bEndpointAddress & 0x80) != 0) {
                        storage_state.ep_in = ep;
                    } else {
                        storage_state.ep_out = ep;
                    }
                    cur = ep.next_endpoint;
                }
            }
            if (storage_state.activate) |act| act(&storage_state);
            return t.status_ok;
        },
        t.class_cmd_deactivate => {
            if (storage_state.deactivate) |deact| deact(&storage_state);
            storage_state.ep_in = null;
            storage_state.ep_out = null;
            return t.status_ok;
        },
        t.class_cmd_request => {
            const tr: *t.Transfer = @ptrCast(@alignCast(cmd.parameter orelse return t.status_error));
            const slave = sys.system_device orelse return t.status_error;
            const setup = &tr.setup;
            const w_len = @as(u16, setup[6]) | (@as(u16, setup[7]) << 8);
            if (setup[1] == 0xFE) { // GET_MAX_LUN
                const max_lun: u8 = if (storage_state.number_lun > 0)
                    @truncate(storage_state.number_lun - 1)
                else
                    0;
                return dev.replyEp0In(slave, tr, &[_]u8{max_lun}, w_len);
            }
            if (setup[1] == 0xFF) return t.status_ok; // BOT_RESET
            return t.status_error;
        },
        else => return t.status_ok,
    }
}

test "usb_msc processCbw enforces exact 31-byte CBW, valid cb_len, direction flags, and last_lba==0 bounds" {
    resetState();
    storage_state.number_lun = 1;
    storage_state.lun[0].block_length = 512;
    storage_state.lun[0].last_lba = 0;

    var ep_in: t.Endpoint = .{};
    var ep_out: t.Endpoint = .{};

    // 1. Short CBW (< 31 bytes) must be rejected without touching scsi_tag.
    var short_cbw: [20]u8 = @splat(0);
    @memcpy(short_cbw[0..4], "USBC");
    short_cbw[4] = 0xAA;
    storage_state.scsi_tag = 0x1234;
    processCbw(&ep_in, &ep_out, &short_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.scsi_tag);

    // 2. Invalid cb_len == 0 or cb_len > 16 must be rejected.
    var bad_len_cbw: [31]u8 = @splat(0);
    @memcpy(bad_len_cbw[0..4], "USBC");
    bad_len_cbw[4] = 0x55;
    bad_len_cbw[14] = 0; // cb_len == 0
    processCbw(&ep_in, &ep_out, &bad_len_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.scsi_tag);

    bad_len_cbw[14] = 17; // cb_len == 17 > 16
    processCbw(&ep_in, &ep_out, &bad_len_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.scsi_tag);

    // 3. Reserved bmCBWFlags bit must be rejected.
    var bad_flags_cbw: [31]u8 = @splat(0);
    @memcpy(bad_flags_cbw[0..4], "USBC");
    bad_flags_cbw[12] = 0x01; // reserved bit set
    bad_flags_cbw[14] = 10;
    processCbw(&ep_in, &ep_out, &bad_flags_cbw);
    try std.testing.expectEqual(@as(usize, 0x1234), storage_state.scsi_tag);

    // 4. READ(10) with OUT direction flag fails with phase error.
    var bad_dir_cbw: [31]u8 = @splat(0);
    @memcpy(bad_dir_cbw[0..4], "USBC");
    bad_dir_cbw[4] = 0x01;
    putLe32(bad_dir_cbw[8..], 512);
    bad_dir_cbw[12] = 0x00; // OUT, invalid for READ(10)
    bad_dir_cbw[14] = 10;
    bad_dir_cbw[15] = 0x28; // READ(10)
    processCbw(&ep_in, &ep_out, &bad_dir_cbw);
    try std.testing.expectEqual(csw_phase_error, storage_state.csw_status);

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
    try std.testing.expectEqual(csw_failed, storage_state.csw_status);
    try std.testing.expectEqual(@as(u32, 0x00052100), storage_state.lun[0].request_sense_status);
}
