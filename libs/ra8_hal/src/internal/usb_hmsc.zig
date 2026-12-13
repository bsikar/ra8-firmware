//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host Mass Storage Class (BBB / SCSI) driver (was ra8_usb_hmsc.c).

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_hw_init_failed: u16 = 0x201;
pub const err_hw_error: u16 = 0x204;
pub const err_null_ptr: u16 = 0x504;

pub const pipe_bulk_in: u8 = 3;
pub const pipe_bulk_out: u8 = 4;

pub const cbw_len: usize = 31;
pub const csw_len: usize = 13;
pub const cdb_max_len: u8 = 16;
pub const cdb6_len: u8 = 6;
pub const cdb10_len: u8 = 10;

pub const cbw_signature: u32 = 0x43425355;
pub const csw_signature: u32 = 0x53425355;

pub const csw_status_passed: u8 = 0x00;
pub const csw_status_failed: u8 = 0x01;
pub const csw_status_phase_error: u8 = 0x02;

pub const inquiry_resp_len: u16 = 36;
pub const read_capacity_resp_len: u16 = 8;
pub const block_size_default: u32 = 512;
pub const max_lun: u8 = 4;

pub const HmscDevice = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    max_lun: u8 = 0,
    interface_number: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

pub const AttachFn = *const fn (?*anyopaque, *const HmscDevice) callconv(.c) void;

pub const HmscState = extern struct {
    initialized: bool = false,
    attached: bool = false,
    speed: u8 = 0,
    attach_cb: ?AttachFn = null,
    attach_ctx: ?*anyopaque = null,
    device: HmscDevice = .{},
    next_cbw_tag: u32 = 0,
};

pub const InquiryResponse = extern struct {
    peripheral_qualifier: u8 = 0,
    peripheral_device_type: u8 = 0,
    removable: u8 = 0,
    version: u8 = 0,
    vendor_id: [8]u8 = @splat(0),
    product_id: [16]u8 = @splat(0),
    product_revision: [4]u8 = @splat(0),
};

fn packU32Le(val: u32, dst: *[4]u8) void {
    dst[0] = @truncate(val);
    dst[1] = @truncate(val >> 8);
    dst[2] = @truncate(val >> 16);
    dst[3] = @truncate(val >> 24);
}

fn unpackU32Le(src: *const [4]u8) u32 {
    return @as(u32, src[0]) |
        (@as(u32, src[1]) << 8) |
        (@as(u32, src[2]) << 16) |
        (@as(u32, src[3]) << 24);
}

fn unpackU32Be(src: *const [4]u8) u32 {
    return (@as(u32, src[0]) << 24) |
        (@as(u32, src[1]) << 16) |
        (@as(u32, src[2]) << 8) |
        @as(u32, src[3]);
}

pub fn buildCbw(
    ops: anytype,
    st: *HmscState,
    target_lun: u8,
    data_transfer_length: u32,
    data_in: bool,
    cdb_opt: ?[*]const u8,
    cdb_len: u8,
    out_cbw_opt: ?[*]u8,
) u16 {
    const cdb = cdb_opt orelse {
        ops.err("build_cbw: cdb");
        return err_null_ptr;
    };
    const out_cbw = out_cbw_opt orelse {
        ops.err("build_cbw: out_cbw");
        return err_null_ptr;
    };
    if (target_lun > 0x0F or cdb_len == 0 or cdb_len > cdb_max_len) return err_invalid_arg;

    @memset(out_cbw[0..cbw_len], 0);
    packU32Le(cbw_signature, out_cbw[0..4]);
    const tag = st.next_cbw_tag;
    st.next_cbw_tag +%= 1;
    packU32Le(tag, out_cbw[4..8]);
    packU32Le(data_transfer_length, out_cbw[8..12]);
    out_cbw[12] = if (data_in) 0x80 else 0x00;
    out_cbw[13] = target_lun & 0x0F;
    out_cbw[14] = cdb_len & 0x1F;
    @memcpy(out_cbw[15..][0..cdb_len], cdb[0..cdb_len]);
    return ok;
}

pub fn decodeCsw(ops: anytype, csw_opt: ?[*]const u8, expected_tag: u32, out_status_opt: ?*u8) u16 {
    const csw = csw_opt orelse {
        ops.err("decode_csw: csw");
        return err_null_ptr;
    };
    const out_status = out_status_opt orelse {
        ops.err("decode_csw: out_status");
        return err_null_ptr;
    };
    if (unpackU32Le(csw[0..4]) != csw_signature) return err_invalid_arg;
    if (unpackU32Le(csw[4..8]) != expected_tag) return err_invalid_arg;
    const status_byte = csw[12];
    if (status_byte != csw_status_passed and status_byte != csw_status_failed and status_byte != csw_status_phase_error) {
        return err_invalid_arg;
    }
    out_status.* = status_byte;
    return ok;
}

pub fn init(ops: anytype, st: *HmscState, speed: u8) u16 {
    if (speed != 0 and speed != 1) return err_invalid_arg;
    const usb_err = ops.hostInit(speed);
    if (usb_err != ok) {
        ops.errVal("ra8_usb_host_init failed", usb_err);
        return err_hw_init_failed;
    }
    st.speed = speed;
    st.attached = false;
    st.attach_cb = null;
    st.attach_ctx = null;
    st.device = .{};
    st.next_cbw_tag = 1;
    st.initialized = true;
    ops.infoVal("host-MSC ready", speed);
    return ok;
}

pub fn close(ops: anytype, st: *HmscState) u16 {
    if (!st.initialized) return err_invalid_state;
    _ = ops.hostSetUact(st.speed, false);
    const err = ops.hostDeinit(st.speed);
    st.initialized = false;
    st.attached = false;
    st.attach_cb = null;
    st.attach_ctx = null;
    return err;
}

pub fn attachCallback(st: *HmscState, on_attach: ?AttachFn, ctx: ?*anyopaque) u16 {
    if (!st.initialized) return err_invalid_state;
    st.attach_cb = on_attach;
    st.attach_ctx = ctx;
    return ok;
}

fn checkReady(st: *const HmscState, target_lun: u8) u16 {
    if (!st.initialized or !st.attached) return err_invalid_state;
    if (target_lun > max_lun) return err_invalid_arg;
    return ok;
}

fn issueCbw(ops: anytype, st: *HmscState, target_lun: u8, xfer_len: u32, data_in: bool, cdb: [*]const u8, cdb_len: u8, out_tag: *u32) u16 {
    var cbw: [cbw_len]u8 = @splat(0);
    const err = buildCbw(ops, st, target_lun, xfer_len, data_in, cdb, cdb_len, &cbw);
    if (err != ok) return err;
    out_tag.* = unpackU32Le(cbw[4..8]);
    return ops.bulkOut(st.speed, pipe_bulk_out, &cbw, cbw_len);
}

fn readCsw(ops: anytype, st: *const HmscState, expected_tag: u32) u16 {
    var csw: [csw_len]u8 = @splat(0);
    var len: u16 = csw_len;
    var err = ops.bulkIn(st.speed, pipe_bulk_in, &csw, len, &len);
    if (err != ok) return err;
    if (len != csw_len) return err_hw_error;
    var status: u8 = csw_status_phase_error;
    err = decodeCsw(ops, &csw, expected_tag, &status);
    if (err != ok) return err;
    if (status != csw_status_passed) return err_hw_error;
    return ok;
}

fn runDataIn(ops: anytype, st: *HmscState, target_lun: u8, cdb: [*]const u8, cdb_len: u8, out_buf: [*]u8, inout_len: *u16) u16 {
    var tag: u32 = 0;
    const cbw_err = issueCbw(ops, st, target_lun, inout_len.*, true, cdb, cdb_len, &tag);
    if (cbw_err != ok) return cbw_err;
    const cap = inout_len.*;
    const derr = ops.bulkIn(st.speed, pipe_bulk_in, out_buf, cap, inout_len);
    if (derr != ok) return derr;
    return readCsw(ops, st, tag);
}

fn runDataOut(ops: anytype, st: *HmscState, target_lun: u8, cdb: [*]const u8, cdb_len: u8, in_buf: [*]const u8, push_len: u16) u16 {
    var tag: u32 = 0;
    const cbw_err = issueCbw(ops, st, target_lun, push_len, false, cdb, cdb_len, &tag);
    if (cbw_err != ok) return cbw_err;

    var mps = st.device.bulk_out_max_packet;
    if (mps == 0) mps = if (st.speed == 1) 512 else 64;

    var offset: u16 = 0;
    while (offset < push_len) {
        const chunk = @min(push_len - offset, mps);
        const werr = ops.bulkOut(st.speed, pipe_bulk_out, in_buf + offset, chunk);
        if (werr != ok) return werr;
        offset += chunk;
    }
    return readCsw(ops, st, tag);
}

pub fn inquiry(ops: anytype, st: *HmscState, target_lun: u8, resp_opt: ?*InquiryResponse) u16 {
    const resp = resp_opt orelse {
        ops.err("inquiry: response");
        return err_null_ptr;
    };
    const ready_err = checkReady(st, target_lun);
    if (ready_err != ok) return ready_err;

    var cdb: [cdb_max_len]u8 = @splat(0);
    cdb[0] = 0x12;
    cdb[4] = inquiry_resp_len;

    var raw: [inquiry_resp_len]u8 = @splat(0);
    var got_len: u16 = inquiry_resp_len;
    const err = runDataIn(ops, st, target_lun, &cdb, cdb6_len, &raw, &got_len);
    if (err != ok) return err;

    resp.* = .{
        .peripheral_qualifier = raw[0] >> 5,
        .peripheral_device_type = raw[0] & 0x1F,
        .removable = (raw[1] >> 7) & 1,
        .version = raw[2],
    };
    @memcpy(&resp.vendor_id, raw[8..16]);
    @memcpy(&resp.product_id, raw[16..32]);
    @memcpy(&resp.product_revision, raw[32..36]);
    return ok;
}

pub fn readCapacity(ops: anytype, st: *HmscState, target_lun: u8, count_opt: ?*u32, size_opt: ?*u32) u16 {
    const block_count = count_opt orelse {
        ops.err("read_capacity: block_count");
        return err_null_ptr;
    };
    const block_size = size_opt orelse {
        ops.err("read_capacity: block_size");
        return err_null_ptr;
    };
    const ready_err = checkReady(st, target_lun);
    if (ready_err != ok) return ready_err;

    var cdb: [cdb_max_len]u8 = @splat(0);
    cdb[0] = 0x25;

    var raw: [read_capacity_resp_len]u8 = @splat(0);
    var got_len: u16 = read_capacity_resp_len;
    const err = runDataIn(ops, st, target_lun, &cdb, cdb10_len, &raw, &got_len);
    if (err != ok) return err;

    const last_lba = unpackU32Be(raw[0..4]);
    const blk = unpackU32Be(raw[4..8]);
    block_count.* = last_lba +% 1;
    block_size.* = if (blk == 0) block_size_default else blk;
    return ok;
}

fn buildRw10Cdb(opcode: u8, lba: u32, block_count: u16, cdb: *[cdb_max_len]u8) void {
    cdb.* = @splat(0);
    cdb[0] = opcode;
    cdb[2] = @truncate(lba >> 24);
    cdb[3] = @truncate(lba >> 16);
    cdb[4] = @truncate(lba >> 8);
    cdb[5] = @truncate(lba);
    cdb[7] = @truncate(block_count >> 8);
    cdb[8] = @truncate(block_count);
}

pub fn read10(ops: anytype, st: *HmscState, target_lun: u8, lba: u32, block_count: u16, buf_opt: ?[*]u8) u16 {
    const out_buf = buf_opt orelse {
        ops.err("read10: out_buf");
        return err_null_ptr;
    };
    if (block_count == 0) return err_invalid_arg;
    const ready_err = checkReady(st, target_lun);
    if (ready_err != ok) return ready_err;

    var cdb: [cdb_max_len]u8 = @splat(0);
    buildRw10Cdb(0x28, lba, block_count, &cdb);
    const xfer_len: u32 = @as(u32, block_count) * block_size_default;
    var got_len: u16 = if (xfer_len > 0xFFFF) 0xFFFF else @intCast(xfer_len);
    return runDataIn(ops, st, target_lun, &cdb, cdb10_len, out_buf, &got_len);
}

pub fn write10(ops: anytype, st: *HmscState, target_lun: u8, lba: u32, block_count: u16, buf_opt: ?[*]const u8) u16 {
    const in_buf = buf_opt orelse {
        ops.err("write10: in_buf");
        return err_null_ptr;
    };
    if (block_count == 0) return err_invalid_arg;
    const ready_err = checkReady(st, target_lun);
    if (ready_err != ok) return ready_err;

    var cdb: [cdb_max_len]u8 = @splat(0);
    buildRw10Cdb(0x2A, lba, block_count, &cdb);
    const xfer_len: u32 = @as(u32, block_count) * block_size_default;
    const push_len: u16 = if (xfer_len > 0xFFFF) 0xFFFF else @intCast(xfer_len);
    return runDataOut(ops, st, target_lun, &cdb, cdb10_len, in_buf, push_len);
}
