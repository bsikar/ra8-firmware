//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the station scan: `fw_c6link_wifi_scan`.

const std = @import("std");
const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const record = @import("fw_c6link_ap_record.zig");
const rpc_call = @import("fw_c6link_call.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = c6proto.schema;

pub const Id = struct {
    pub const start: u32 = @backingInt(schema.RpcId.req_wifi_scan_start);
    pub const start_resp: u32 = @backingInt(schema.RpcId.resp_wifi_scan_start);
    pub const ap_num: u32 = @backingInt(schema.RpcId.req_wifi_scan_get_ap_num);
    pub const ap_num_resp: u32 = @backingInt(schema.RpcId.resp_wifi_scan_get_ap_num);
    pub const records: u32 = @backingInt(schema.RpcId.req_wifi_scan_get_ap_records);
    pub const records_resp: u32 = @backingInt(schema.RpcId.resp_wifi_scan_get_ap_records);
};

pub const done_rounds: u8 = 8;

const Records = struct {
    out: [*]c.fw_c6link_ap_info_t,
    max: u16,
    count: u16 = 0,
};

fn view(ctx: ?*anyopaque, msg_v: ?*const anyopaque) ?struct { *c.fw_c6link_take_ctx_t, *const schema.RpcMessage } {
    const raw_ctx = ctx orelse return null;
    const raw_msg = msg_v orelse return null;
    return .{ @ptrCast(@alignCast(raw_ctx)), @ptrCast(@alignCast(raw_msg)) };
}

fn takeStart(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take, const msg = view(ctx, msg_v) orelse return Err.null_ptr;
    const body = switch (msg.payload) {
        .resp => |r| switch (r) {
            .wifi_scan_start => |v| v,
            else => return Err.protocol_error,
        },
        else => return Err.protocol_error,
    };
    return c.priv_c6link_resp(take.link, take.rpc_id, body.resp);
}

fn takeNum(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take, const msg = view(ctx, msg_v) orelse return Err.null_ptr;
    const out: *u16 = @ptrCast(@alignCast(take.out orelse return Err.null_ptr));
    const body = switch (msg.payload) {
        .resp => |r| switch (r) {
            .wifi_scan_get_ap_num => |v| v,
            else => return Err.protocol_error,
        },
        else => return Err.protocol_error,
    };
    const reported = c.priv_c6link_resp(take.link, take.rpc_id, body.resp);
    if (reported != Err.ok) return reported;
    if (body.number < 0) return Err.protocol_error;
    out.* = @intCast(@min(body.number, std.math.maxInt(u16)));
    return Err.ok;
}

fn takeRecords(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take, const msg = view(ctx, msg_v) orelse return Err.null_ptr;
    const recs: *Records = @ptrCast(@alignCast(take.out orelse return Err.null_ptr));
    const body = switch (msg.payload) {
        .resp => |r| switch (r) {
            .wifi_scan_get_ap_records => |v| v,
            else => return Err.protocol_error,
        },
        else => return Err.protocol_error,
    };
    const reported = c.priv_c6link_resp(take.link, take.rpc_id, body.resp);
    if (reported != Err.ok) return reported;
    const ap_slice = body.ap_records.slice();
    const n = @min(ap_slice.len, recs.max);
    for (0..n) |i| {
        record.fill(&recs.out[i], &ap_slice[i]);
        recs.count +|= 1;
    }
    return Err.ok;
}

fn call(link: *c.fw_c6link_t, req: *schema.RpcMessage, req_id: u32, resp_id: schema.RpcId, take_fn: c.fw_c6link_take_fn_t, out: ?*anyopaque) c.ra8_err_t {
    var take = c.fw_c6link_take_ctx_t{ .link = link, .out = out, .rpc_id = req_id };
    return rpc_call.call(link, req, resp_id, take_fn, &take);
}

fn start(link: *c.fw_c6link_t) c.ra8_err_t {
    var req = schema.RpcMessage.initCmd(0, .{ .wifi_scan_start = .{
        .block = false,
        .config_set = 0,
    } });
    return call(link, &req, Id.start, .resp_wifi_scan_start, takeStart, null);
}

fn awaitDone(link: *c.fw_c6link_t) c.ra8_err_t {
    var rounds: u8 = 0;
    while (!link.scan_done) : (rounds += 1) {
        if (rounds == done_rounds) {
            link.fault.rpc_id = Id.start;
            link.fault.resp = 0;
            return Err.timeout;
        }
        var stats = std.mem.zeroes(c.fw_c6link_stats_t);
        const pumped = c.priv_c6link_pump(link, @intCast(c.k_ra8_c6link_rpc_transfers), &stats);
        if (pumped != Err.ok and pumped != Err.hw_timeout) return pumped;
    }
    return Err.ok;
}

fn apNum(link: *c.fw_c6link_t, out: *u16) c.ra8_err_t {
    var req = schema.RpcMessage.initCmd(0, .wifi_scan_get_ap_num);
    return call(link, &req, Id.ap_num, .resp_wifi_scan_get_ap_num, takeNum, out);
}

fn fetch(link: *c.fw_c6link_t, recs: *Records) c.ra8_err_t {
    var req = schema.RpcMessage.initCmd(0, .{ .wifi_scan_get_ap_records = .{
        .number = recs.max,
    } });
    return call(link, &req, Id.records, .resp_wifi_scan_get_ap_records, takeRecords, recs);
}

/// `fw_c6link_wifi_scan`: scan, then read up to `max` AP records into `out`.
pub export fn fw_c6link_wifi_scan(
    link: ?*c.fw_c6link_t,
    out: ?[*]c.fw_c6link_ap_info_t,
    max: u16,
    count: ?*u16,
) callconv(.c) c.ra8_err_t {
    const handle = link orelse return Err.null_ptr;
    const records = out orelse return Err.null_ptr;
    const found = count orelse return Err.null_ptr;
    found.* = 0;
    if (max == 0) return Err.invalid_arg;
    if (!handle.open) return Err.not_initialized;
    const dst = records[0..max];
    @memset(dst, std.mem.zeroes(c.fw_c6link_ap_info_t));

    var recs = Records{ .out = records, .max = max };
    const result = run(handle, &recs);
    if (result != Err.ok) {
        @memset(dst, std.mem.zeroes(c.fw_c6link_ap_info_t));
        return result;
    }
    found.* = recs.count;
    return Err.ok;
}

fn run(link: *c.fw_c6link_t, recs: *Records) c.ra8_err_t {
    link.scan_done = false;
    const started = start(link);
    if (started != Err.ok) return started;
    const waited = awaitDone(link);
    if (waited != Err.ok) return waited;
    var announced: u16 = 0;
    const counted = apNum(link, &announced);
    if (counted != Err.ok) return counted;
    recs.max = @min(recs.max, announced);
    if (recs.max == 0) return Err.ok;
    return fetch(link, recs);
}
