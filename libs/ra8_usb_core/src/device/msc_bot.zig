//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Device Mass Storage Class (MSC) Bulk-Only Transport (BOT / BBB) with
//! SCSI Transparent Command Set over a pluggable zero-alloc `BlockDevice`.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");
const dev_stack = @import("stack.zig");

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;

pub const cbw_signature: u32 = 0x43425355; // "USBC"
pub const csw_signature: u32 = 0x53425355; // "USBS"
pub const cbw_len: usize = 31;
pub const csw_len: usize = 13;

pub const MscRequest = struct {
    pub const bulk_only_reset: u8 = 0xFF;
    pub const get_max_lun: u8 = 0xFE;
};

pub const CswStatus = enum(u8) {
    passed = 0x00,
    failed = 0x01,
    phase_error = 0x02,
};

pub const ScsiOp = struct {
    pub const test_unit_ready: u8 = 0x00;
    pub const request_sense: u8 = 0x03;
    pub const inquiry: u8 = 0x12;
    pub const mode_sense_6: u8 = 0x1A;
    pub const start_stop_unit: u8 = 0x1B;
    pub const prevent_allow_removal: u8 = 0x1E;
    pub const read_format_capacities: u8 = 0x23;
    pub const read_capacity_10: u8 = 0x25;
    pub const read_10: u8 = 0x28;
    pub const write_10: u8 = 0x2A;
    pub const verify_10: u8 = 0x2F;
};

/// Command Block Wrapper (31 bytes).
pub const Cbw = struct {
    tag: u32,
    data_transfer_length: u32,
    flags: u8,
    lun: u8,
    cb_len: u8,
    cb: [16]u8,

    pub fn isIn(self: Cbw) bool {
        return (self.flags & 0x80) != 0;
    }

    pub fn decode(bytes: []const u8) UsbError!Cbw {
        if (bytes.len != cbw_len) return error.ProtocolError;
        const sig = std.mem.readInt(u32, bytes[0..4], .little);
        if (sig != cbw_signature) return error.ProtocolError;
        const lun = bytes[13];
        const cb_len = bytes[14];
        if (lun > 15 or cb_len == 0 or cb_len > 16) return error.ProtocolError;
        var cb: [16]u8 = @splat(0);
        @memcpy(&cb, bytes[15..31]);
        return .{
            .tag = std.mem.readInt(u32, bytes[4..8], .little),
            .data_transfer_length = std.mem.readInt(u32, bytes[8..12], .little),
            .flags = bytes[12],
            .lun = lun,
            .cb_len = cb_len,
            .cb = cb,
        };
    }

    pub fn encode(self: Cbw, out: *[cbw_len]u8) void {
        std.mem.writeInt(u32, out[0..4], cbw_signature, .little);
        std.mem.writeInt(u32, out[4..8], self.tag, .little);
        std.mem.writeInt(u32, out[8..12], self.data_transfer_length, .little);
        out[12] = self.flags;
        out[13] = self.lun;
        out[14] = self.cb_len;
        @memcpy(out[15..31], &self.cb);
    }
};

/// Command Status Wrapper (13 bytes).
pub const Csw = struct {
    tag: u32,
    data_residue: u32,
    status: CswStatus,

    pub fn encode(self: Csw, out: *[csw_len]u8) void {
        std.mem.writeInt(u32, out[0..4], csw_signature, .little);
        std.mem.writeInt(u32, out[4..8], self.tag, .little);
        std.mem.writeInt(u32, out[8..12], self.data_residue, .little);
        out[12] = @backingInt(self.status);
    }

    pub fn decode(bytes: []const u8) UsbError!Csw {
        if (bytes.len != csw_len) return error.ProtocolError;
        if (std.mem.readInt(u32, bytes[0..4], .little) != csw_signature) return error.ProtocolError;
        const raw_st = bytes[12];
        if (raw_st > 2) return error.ProtocolError;
        return .{
            .tag = std.mem.readInt(u32, bytes[4..8], .little),
            .data_residue = std.mem.readInt(u32, bytes[8..12], .little),
            .status = @fromBackingInt(@intCast(raw_st)),
        };
    }
};

/// Pluggable storage backing store for `MscBotDevice`.
pub const BlockDevice = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        blockCount: *const fn (ctx: *anyopaque) u32,
        blockSize: *const fn (ctx: *anyopaque) u32,
        isReady: *const fn (ctx: *anyopaque) bool,
        isWriteProtected: *const fn (ctx: *anyopaque) bool,
        readBlock: *const fn (ctx: *anyopaque, lba: u32, out: []u8) UsbError!void,
        writeBlock: *const fn (ctx: *anyopaque, lba: u32, data: []const u8) UsbError!void,
    };

    pub fn blockCount(self: BlockDevice) u32 {
        return self.vtable.blockCount(self.ptr);
    }
    pub fn blockSize(self: BlockDevice) u32 {
        return self.vtable.blockSize(self.ptr);
    }
    pub fn isReady(self: BlockDevice) bool {
        return self.vtable.isReady(self.ptr);
    }
    pub fn isWriteProtected(self: BlockDevice) bool {
        return self.vtable.isWriteProtected(self.ptr);
    }
    pub fn readBlock(self: BlockDevice, lba: u32, out: []u8) UsbError!void {
        return self.vtable.readBlock(self.ptr, lba, out);
    }
    pub fn writeBlock(self: BlockDevice, lba: u32, data: []const u8) UsbError!void {
        return self.vtable.writeBlock(self.ptr, lba, data);
    }
};

/// Fixed-size in-memory RAM disk implementing `BlockDevice` (zero heap alloc).
pub fn RamDisk(comptime num_blocks: u32, comptime blk_size: u32) type {
    return struct {
        const Self = @This();
        storage: [num_blocks * blk_size]u8 = @splat(0),
        ready: bool = true,
        write_protected: bool = false,

        pub fn blockDevice(self: *Self) BlockDevice {
            return .{ .ptr = self, .vtable = &vtable };
        }

        const vtable = BlockDevice.VTable{
            .blockCount = vtBlockCount,
            .blockSize = vtBlockSize,
            .isReady = vtIsReady,
            .isWriteProtected = vtIsWriteProtected,
            .readBlock = vtReadBlock,
            .writeBlock = vtWriteBlock,
        };

        fn fromCtx(ctx: *anyopaque) *Self {
            return @ptrCast(@alignCast(ctx));
        }
        fn vtBlockCount(_: *anyopaque) u32 {
            return num_blocks;
        }
        fn vtBlockSize(_: *anyopaque) u32 {
            return blk_size;
        }
        fn vtIsReady(ctx: *anyopaque) bool {
            return fromCtx(ctx).ready;
        }
        fn vtIsWriteProtected(ctx: *anyopaque) bool {
            return fromCtx(ctx).write_protected;
        }
        fn vtReadBlock(ctx: *anyopaque, lba: u32, out: []u8) UsbError!void {
            const self = fromCtx(ctx);
            if (!self.ready) return error.InvalidState;
            if (lba >= num_blocks or out.len < blk_size) return error.InvalidArg;
            const off: usize = @as(usize, lba) * blk_size;
            @memcpy(out[0..blk_size], self.storage[off .. off + blk_size]);
        }
        fn vtWriteBlock(ctx: *anyopaque, lba: u32, data: []const u8) UsbError!void {
            const self = fromCtx(ctx);
            if (!self.ready or self.write_protected) return error.InvalidState;
            if (lba >= num_blocks or data.len < blk_size) return error.InvalidArg;
            const off: usize = @as(usize, lba) * blk_size;
            @memcpy(self.storage[off .. off + blk_size], data[0..blk_size]);
        }
    };
}

pub const MscConfig = struct {
    iface_num: u8 = 0,
    ep_in: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),
    ep_out: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .out),
    bulk_mps: u16 = 64,
    vendor_id_str: [8]u8 = "RA8     ".*,
    product_id_str: [16]u8 = "RA8 Zig MSC     ".*,
    revision_str: [4]u8 = "0001".*,
};

const BotPhase = enum {
    wait_cbw,
    data_in_buf,
    read_blocks,
    write_blocks,
    send_csw,
    wait_reset_recovery,
};

/// Zero-allocation USB MSC BOT Device driver.
pub const MscBotDevice = struct {
    pub const max_sector_size: usize = 512;

    cfg: MscConfig,
    disk: BlockDevice,
    configured: bool = false,
    phase: BotPhase = .wait_cbw,

    cbw_buf: [64]u8 = @splat(0),
    csw_buf: [csw_len]u8 = @splat(0),
    sector_buf: [max_sector_size]u8 = @splat(0),

    cur_tag: u32 = 0,
    cur_residue: u32 = 0,
    cur_status: CswStatus = .passed,
    buf_offset: usize = 0,
    buf_len: usize = 0,

    xfer_lba: u32 = 0,
    xfer_blocks_left: u32 = 0,
    sector_offset: usize = 0,

    sense_key: u8 = 0,
    sense_asc: u8 = 0,
    sense_ascq: u8 = 0,

    pub fn init(cfg: MscConfig, disk: BlockDevice) MscBotDevice {
        return .{ .cfg = cfg, .disk = disk };
    }

    pub fn classDriver(self: *MscBotDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn writeDescriptors(self: *const MscBotDevice, w: *desc.DescWriter) UsbError!void {
        try w.writeInterface(.{
            .interface_number = self.cfg.iface_num,
            .num_endpoints = 2,
            .interface_class = ch9.ClassCode.mass_storage,
            .interface_subclass = 0x06, // SCSI transparent
            .interface_protocol = 0x50, // Bulk-Only Transport
        });
        try w.writeEndpoint(.{
            .address = self.cfg.ep_in,
            .attributes = @backingInt(ch9.TransferType.bulk),
            .max_packet_size = self.cfg.bulk_mps,
            .interval = 0,
        });
        try w.writeEndpoint(.{
            .address = self.cfg.ep_out,
            .attributes = @backingInt(ch9.TransferType.bulk),
            .max_packet_size = self.cfg.bulk_mps,
            .interval = 0,
        });
    }

    fn setSense(self: *MscBotDevice, key: u8, asc: u8, ascq: u8) void {
        self.sense_key = key;
        self.sense_asc = asc;
        self.sense_ascq = ascq;
    }

    fn armCbw(self: *MscBotDevice, dcd: Dcd) void {
        self.phase = .wait_cbw;
        const mps: usize = @min(@as(usize, self.cfg.bulk_mps), self.cbw_buf.len);
        dcd.queueOut(self.cfg.ep_out, self.cbw_buf[0..mps]) catch {};
    }

    fn sendCsw(self: *MscBotDevice, dcd: Dcd) void {
        self.phase = .send_csw;
        const csw = Csw{
            .tag = self.cur_tag,
            .data_residue = self.cur_residue,
            .status = self.cur_status,
        };
        csw.encode(&self.csw_buf);
        dcd.queueIn(self.cfg.ep_in, &self.csw_buf) catch {};
    }

    fn failCommand(self: *MscBotDevice, dcd: Dcd, key: u8, asc: u8, ascq: u8, cbw: Cbw) void {
        self.setSense(key, asc, ascq);
        self.cur_status = .failed;
        self.cur_residue = cbw.data_transfer_length;
        if (cbw.data_transfer_length > 0) {
            if (cbw.isIn()) {
                dcd.stallEndpoint(self.cfg.ep_in) catch {};
            } else {
                dcd.stallEndpoint(self.cfg.ep_out) catch {};
            }
        }
        self.sendCsw(dcd);
    }

    fn phaseError(self: *MscBotDevice, dcd: Dcd, cbw: Cbw) void {
        self.cur_status = .phase_error;
        self.cur_residue = cbw.data_transfer_length;
        if (cbw.data_transfer_length > 0) {
            if (cbw.isIn()) {
                dcd.stallEndpoint(self.cfg.ep_in) catch {};
            } else {
                dcd.stallEndpoint(self.cfg.ep_out) catch {};
            }
        }
        self.sendCsw(dcd);
    }

    fn startBufIn(self: *MscBotDevice, dcd: Dcd, cbw: Cbw, len: usize) void {
        const send_len = @min(len, cbw.data_transfer_length);
        self.buf_offset = 0;
        self.buf_len = send_len;
        self.cur_residue = cbw.data_transfer_length - @as(u32, @intCast(send_len));
        self.cur_status = .passed;
        if (send_len == 0) {
            self.sendCsw(dcd);
            return;
        }
        self.phase = .data_in_buf;
        self.pumpBufIn(dcd);
    }

    fn pumpBufIn(self: *MscBotDevice, dcd: Dcd) void {
        if (self.buf_offset >= self.buf_len) {
            self.sendCsw(dcd);
            return;
        }
        const rem = self.buf_len - self.buf_offset;
        const chunk = @min(rem, @as(usize, self.cfg.bulk_mps));
        const slice = self.sector_buf[self.buf_offset .. self.buf_offset + chunk];
        self.buf_offset += chunk;
        dcd.queueIn(self.cfg.ep_in, slice) catch {};
    }

    fn handleCbw(self: *MscBotDevice, dcd: Dcd, raw: []const u8) void {
        const cbw = Cbw.decode(raw) catch {
            // USB MSC BOT 6.6.1: invalid CBW -> stall both bulk endpoints until BOT reset.
            self.phase = .wait_reset_recovery;
            dcd.stallEndpoint(self.cfg.ep_in) catch {};
            dcd.stallEndpoint(self.cfg.ep_out) catch {};
            return;
        };

        self.cur_tag = cbw.tag;
        self.cur_residue = 0;
        self.cur_status = .passed;

        if (cbw.lun != 0) {
            self.failCommand(dcd, 0x05, 0x25, 0x00, cbw); // Logical unit not supported
            return;
        }

        const op = cbw.cb[0];
        const min_cb_len: u8 = switch (op) {
            ScsiOp.test_unit_ready,
            ScsiOp.inquiry,
            ScsiOp.request_sense,
            ScsiOp.mode_sense_6,
            ScsiOp.start_stop_unit,
            ScsiOp.prevent_allow_removal,
            => 6,
            ScsiOp.read_capacity_10,
            ScsiOp.read_format_capacities,
            ScsiOp.verify_10,
            ScsiOp.read_10,
            ScsiOp.write_10,
            => 10,
            else => 1,
        };
        if (cbw.cb_len < min_cb_len) {
            self.failCommand(dcd, 0x05, 0x24, 0x00, cbw);
            return;
        }
        // USB MSC BOT §6.7 direction & transfer length checks for key commands.
        const need_data_in = (op == ScsiOp.inquiry or op == ScsiOp.request_sense or op == ScsiOp.read_capacity_10 or op == ScsiOp.read_format_capacities or op == ScsiOp.mode_sense_6 or op == ScsiOp.read_10);
        const need_data_out = (op == ScsiOp.write_10);
        if ((need_data_in and cbw.data_transfer_length > 0 and !cbw.isIn()) or
            (need_data_out and cbw.data_transfer_length > 0 and cbw.isIn()) or
            ((op == ScsiOp.test_unit_ready or op == ScsiOp.verify_10 or op == ScsiOp.prevent_allow_removal) and cbw.data_transfer_length != 0))
        {
            self.cur_status = .phase_error;
            self.cur_residue = cbw.data_transfer_length;
            self.sendCsw(dcd);
            return;
        }
        switch (op) {
            ScsiOp.test_unit_ready => {
                if (!self.disk.isReady()) {
                    self.failCommand(dcd, 0x02, 0x3A, 0x00, cbw); // Medium not present
                } else {
                    self.setSense(0, 0, 0);
                    self.sendCsw(dcd);
                }
            },
            ScsiOp.inquiry => {
                @memset(self.sector_buf[0..36], 0);
                self.sector_buf[0] = 0x00; // Direct-access block device
                self.sector_buf[1] = 0x80; // Removable
                self.sector_buf[2] = 0x04; // SPC-2
                self.sector_buf[3] = 0x02; // Response data format
                self.sector_buf[4] = 31; // Additional length
                @memcpy(self.sector_buf[8..16], &self.cfg.vendor_id_str);
                @memcpy(self.sector_buf[16..32], &self.cfg.product_id_str);
                @memcpy(self.sector_buf[32..36], &self.cfg.revision_str);
                self.setSense(0, 0, 0);
                self.startBufIn(dcd, cbw, 36);
            },
            ScsiOp.request_sense => {
                @memset(self.sector_buf[0..18], 0);
                self.sector_buf[0] = 0x70; // Current errors
                self.sector_buf[2] = self.sense_key;
                self.sector_buf[7] = 10; // Additional sense length
                self.sector_buf[12] = self.sense_asc;
                self.sector_buf[13] = self.sense_ascq;
                self.setSense(0, 0, 0);
                self.startBufIn(dcd, cbw, 18);
            },
            ScsiOp.read_capacity_10 => {
                if (!self.disk.isReady() or self.disk.blockCount() == 0) {
                    self.failCommand(dcd, 0x02, 0x3A, 0x00, cbw);
                    return;
                }
                const last_lba = self.disk.blockCount() - 1;
                std.mem.writeInt(u32, self.sector_buf[0..4], last_lba, .big);
                std.mem.writeInt(u32, self.sector_buf[4..8], self.disk.blockSize(), .big);
                self.setSense(0, 0, 0);
                self.startBufIn(dcd, cbw, 8);
            },
            ScsiOp.read_format_capacities => {
                @memset(self.sector_buf[0..12], 0);
                self.sector_buf[3] = 8;
                std.mem.writeInt(u32, self.sector_buf[4..8], self.disk.blockCount(), .big);
                self.sector_buf[8] = 0x02; // Formatted media
                const bs = self.disk.blockSize();
                self.sector_buf[9] = @truncate(bs >> 16);
                self.sector_buf[10] = @truncate(bs >> 8);
                self.sector_buf[11] = @truncate(bs);
                self.setSense(0, 0, 0);
                self.startBufIn(dcd, cbw, 12);
            },
            ScsiOp.mode_sense_6 => {
                self.sector_buf[0] = 3;
                self.sector_buf[1] = 0;
                self.sector_buf[2] = if (self.disk.isWriteProtected()) 0x80 else 0x00;
                self.sector_buf[3] = 0;
                self.setSense(0, 0, 0);
                self.startBufIn(dcd, cbw, 4);
            },
            ScsiOp.start_stop_unit, ScsiOp.prevent_allow_removal, ScsiOp.verify_10 => {
                self.setSense(0, 0, 0);
                self.sendCsw(dcd);
            },
            ScsiOp.read_10 => {
                const lba = std.mem.readInt(u32, cbw.cb[2..6], .big);
                const count = std.mem.readInt(u16, cbw.cb[7..9], .big);
                if (count == 0) {
                    if (cbw.data_transfer_length != 0) {
                        self.phaseError(dcd, cbw);
                    } else {
                        self.setSense(0, 0, 0);
                        self.sendCsw(dcd);
                    }
                    return;
                }
                const bs_r: usize = self.disk.blockSize();
                if (bs_r == 0 or bs_r > self.sector_buf.len or self.cfg.bulk_mps == 0) {
                    self.cur_status = .failed;
                    self.cur_residue = cbw.data_transfer_length;
                    self.sendCsw(dcd);
                    return;
                }
                const expected_r = @as(u64, count) * @as(u64, bs_r);
                if (!cbw.isIn() or cbw.data_transfer_length != expected_r) {
                    self.cur_status = .phase_error;
                    self.cur_residue = cbw.data_transfer_length;
                    self.sendCsw(dcd);
                    return;
                }
                if (!self.disk.isReady() or @as(u64, lba) + count > self.disk.blockCount()) {
                    self.failCommand(dcd, 0x05, 0x21, 0x00, cbw); // LBA out of range
                    return;
                }
                self.xfer_lba = lba;
                self.xfer_blocks_left = count;
                self.sector_offset = 0;
                self.phase = .read_blocks;
                self.setSense(0, 0, 0);
                self.pumpReadBlock(dcd);
            },
            ScsiOp.write_10 => {
                const lba = std.mem.readInt(u32, cbw.cb[2..6], .big);
                const count = std.mem.readInt(u16, cbw.cb[7..9], .big);
                if (count == 0) {
                    if (cbw.data_transfer_length != 0) {
                        self.phaseError(dcd, cbw);
                    } else {
                        self.setSense(0, 0, 0);
                        self.sendCsw(dcd);
                    }
                    return;
                }
                if (self.disk.isWriteProtected()) {
                    self.failCommand(dcd, 0x07, 0x27, 0x00, cbw); // Data protect
                    return;
                }
                const bs_w: usize = self.disk.blockSize();
                if (bs_w == 0 or bs_w > self.sector_buf.len or self.cfg.bulk_mps == 0) {
                    self.cur_status = .failed;
                    self.cur_residue = cbw.data_transfer_length;
                    self.sendCsw(dcd);
                    return;
                }
                const expected_w = @as(u64, count) * @as(u64, bs_w);
                if (cbw.isIn() or cbw.data_transfer_length != expected_w) {
                    self.cur_status = .phase_error;
                    self.cur_residue = cbw.data_transfer_length;
                    self.sendCsw(dcd);
                    return;
                }
                if (!self.disk.isReady() or @as(u64, lba) + count > self.disk.blockCount()) {
                    self.failCommand(dcd, 0x05, 0x21, 0x00, cbw); // LBA out of range
                    return;
                }
                self.xfer_lba = lba;
                self.xfer_blocks_left = count;
                self.sector_offset = 0;
                self.phase = .write_blocks;
                self.setSense(0, 0, 0);
                self.armWriteChunk(dcd);
            },
            else => {
                self.failCommand(dcd, 0x05, 0x20, 0x00, cbw); // Invalid command op code
            },
        }
    }

    fn pumpReadBlock(self: *MscBotDevice, dcd: Dcd) void {
        const bs: usize = self.disk.blockSize();
        if (bs == 0 or bs > self.sector_buf.len or self.cfg.bulk_mps == 0 or self.sector_offset >= bs) {
            self.cur_status = .failed;
            self.sendCsw(dcd);
            return;
        }
        if (self.sector_offset == 0) {
            if (self.xfer_blocks_left == 0) {
                self.sendCsw(dcd);
                return;
            }
            self.disk.readBlock(self.xfer_lba, self.sector_buf[0..bs]) catch {
                self.setSense(0x03, 0x11, 0x00); // Unrecovered read error
                self.cur_status = .failed;
                self.cur_residue = self.xfer_blocks_left * @as(u32, @intCast(bs));
                self.sendCsw(dcd);
                return;
            };
        }
        const rem = bs - self.sector_offset;
        const chunk = @min(rem, @as(usize, self.cfg.bulk_mps));
        const slice = self.sector_buf[self.sector_offset .. self.sector_offset + chunk];
        self.sector_offset += chunk;
        if (self.sector_offset >= bs) {
            self.sector_offset = 0;
            self.xfer_lba += 1;
            self.xfer_blocks_left -= 1;
        }
        dcd.queueIn(self.cfg.ep_in, slice) catch {};
    }

    fn armWriteChunk(self: *MscBotDevice, dcd: Dcd) void {
        const bs: usize = self.disk.blockSize();
        if (bs == 0 or bs > self.sector_buf.len or self.cfg.bulk_mps == 0 or self.sector_offset >= bs) {
            self.cur_status = .failed;
            self.sendCsw(dcd);
            return;
        }
        const rem = bs - self.sector_offset;
        const chunk = @min(rem, @as(usize, self.cfg.bulk_mps));
        dcd.queueOut(self.cfg.ep_out, self.sector_buf[self.sector_offset .. self.sector_offset + chunk]) catch {};
    }

    const vtable = dev_stack.ClassDriver.VTable{
        .onConfigure = vtOnConfigure,
        .onDeconfigure = vtOnDeconfigure,
        .onReset = vtOnReset,
        .onSetInterface = vtOnSetInterface,
        .onControlSetup = vtOnControlSetup,
        .onControlOutData = vtOnControlOutData,
        .onXferComplete = vtOnXferComplete,
    };

    fn fromCtx(ctx: *anyopaque) *MscBotDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(ctx: *anyopaque, dcd: Dcd, _: u8) UsbError!void {
        const self = fromCtx(ctx);
        self.configured = true;
        self.armCbw(dcd);
    }

    fn vtOnDeconfigure(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.phase = .wait_cbw;
    }

    fn vtOnReset(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.phase = .wait_cbw;
        self.setSense(0, 0, 0);
    }

    fn vtOnSetInterface(_: *anyopaque, _: Dcd, _: u8, _: u8) UsbError!bool {
        return false;
    }

    fn vtOnControlSetup(
        ctx: *anyopaque,
        dcd: Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        const self = fromCtx(ctx);
        if (setup.requestType() != .class or setup.recipient() != .interface) return .unhandled;
        if (setup.w_index != self.cfg.iface_num) return .unhandled;

        switch (setup.b_request) {
            MscRequest.get_max_lun => {
                if (setup.direction() != .in or setup.w_value != 0 or setup.w_length < 1 or resp_buf.len < 1) return .stall;
                resp_buf[0] = 0; // Single LUN (0)
                return .{ .send_in = resp_buf[0..1] };
            },
            MscRequest.bulk_only_reset => {
                if (setup.direction() != .out or setup.w_value != 0 or setup.w_length != 0) return .stall;
                self.setSense(0, 0, 0);
                self.armCbw(dcd);
                return .ack;
            },
            else => return .stall,
        }
    }

    fn vtOnControlOutData(_: *anyopaque, _: Dcd, _: ch9.SetupPacket, _: []const u8) dev_stack.ControlOutResult {
        return .stall;
    }

    fn vtOnXferComplete(
        ctx: *anyopaque,
        dcd: Dcd,
        ep_addr: ch9.EndpointAddr,
        status: ch9.XferStatus,
        bytes: usize,
    ) void {
        const self = fromCtx(ctx);
        if (status != .ok) return;

        switch (self.phase) {
            .wait_cbw => {
                if (ep_addr.raw == self.cfg.ep_out.raw) {
                    self.handleCbw(dcd, self.cbw_buf[0..@min(bytes, self.cbw_buf.len)]);
                }
            },
            .data_in_buf => {
                if (ep_addr.raw == self.cfg.ep_in.raw) self.pumpBufIn(dcd);
            },
            .read_blocks => {
                if (ep_addr.raw == self.cfg.ep_in.raw) self.pumpReadBlock(dcd);
            },
            .write_blocks => {
                if (ep_addr.raw == self.cfg.ep_out.raw) {
                    const bs: usize = self.disk.blockSize();
                    if (bs == 0 or bs > self.sector_buf.len) {
                        self.cur_status = .failed;
                        self.sendCsw(dcd);
                        return;
                    }
                    self.sector_offset += bytes;
                    if (self.sector_offset >= bs) {
                        self.disk.writeBlock(self.xfer_lba, self.sector_buf[0..bs]) catch {
                            self.setSense(0x03, 0x0C, 0x00); // Write error
                            self.cur_status = .failed;
                            self.cur_residue = self.xfer_blocks_left * @as(u32, @intCast(bs));
                            self.sendCsw(dcd);
                            return;
                        };
                        self.sector_offset = 0;
                        self.xfer_lba += 1;
                        self.xfer_blocks_left -= 1;
                        if (self.xfer_blocks_left == 0) {
                            self.sendCsw(dcd);
                            return;
                        }
                    }
                    self.armWriteChunk(dcd);
                }
            },
            .send_csw => {
                if (ep_addr.raw == self.cfg.ep_in.raw) {
                    self.armCbw(dcd);
                }
            },
            .wait_reset_recovery => {},
        }
    }
};
