//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP_SERIAL_IF RPC channel: request, response decode, and version-lock verdict.

const con = @import("c6_fwver_console.zig");
const priv = @import("c6_fwver_priv.zig");

const HostedConfig = extern struct {
    funcs: [*]const u8,
};

const ProtobufCAllocator = extern struct {
    alloc: *const fn (?*anyopaque, usize) callconv(.c) ?*anyopaque,
    free: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void,
    allocator_data: ?*anyopaque = null,
};

const Rpc = extern struct {
    raw: [32]u8 align(4) = @splat(0),
};

const RpcReqGetCoprocessorFwVersion = extern struct {
    raw: [12]u8 align(4) = @splat(0),
};

const C6FwverRsp = struct {
    uid: u32 = 0,
    resp: i32 = 0,
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [con.k_c6_fwver_text_max]u8 = @splat(0),
    target_len: u8 = 0,
    seen: bool = false,
};

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_validation_failed: u16 = 0x501;
const k_ra8_err_null_ptr: u16 = 0x504;

const k_c6_fwver_rpc_uid: u32 = 1;
const ESP_SERIAL_IF: u8 = 3;
const ESP_PRIV_FIRMWARE_CHIP_ESP32C6: u32 = 0x0D;
const ESP_HOSTED_VERSION_MAJOR_1: u32 = 2;
const ESP_HOSTED_VERSION_MINOR_1: u32 = 12;
const ESP_HOSTED_VERSION_PATCH_1: u32 = 11;

const RPC_TYPE__Req: i32 = 1;
const RPC_TYPE__Resp: i32 = 2;
const RPC_ID__Req_GetCoprocessorFwVersion: i32 = 350;
const RPC_ID__Resp_GetCoprocessorFwVersion: i32 = 606;
const RPC__PAYLOAD_REQ_GET_COPROCESSOR_FWVERSION: u32 = 350;
const RPC__PAYLOAD_RESP_GET_COPROCESSOR_FWVERSION: u32 = 606;

const RPC_EP_NAME_RSP = "RPCRsp";
const RPC_EP_NAME_EVT = "RPCEvt";
const k_tlv_t_epname: u8 = 0x01;
const k_tlv_t_data: u8 = 0x02;
const k_tlv_value: usize = 3;
const k_tlv_ep_len: usize = 6;
const k_tlv_overhead: usize = k_tlv_value + k_tlv_ep_len + k_tlv_value;

extern var g_h: HostedConfig;
extern fn rpc__req__get_coprocessor_fw_version__init(message: *RpcReqGetCoprocessorFwVersion) callconv(.c) void;
extern fn rpc__init(message: *Rpc) callconv(.c) void;
extern fn rpc__get_packed_size(message: *const Rpc) callconv(.c) usize;
extern fn rpc__pack(message: *const Rpc, out: [*]u8) callconv(.c) usize;
extern fn rpc__unpack(allocator: *ProtobufCAllocator, len: usize, data: [*]const u8) callconv(.c) ?[*]const u8;
extern fn rpc__free_unpacked(message: [*]const u8, allocator: *ProtobufCAllocator) callconv(.c) void;

var s_c6_fwver_rsp = C6FwverRsp{};

fn readT(comptime T: type, base: [*]const u8, off: usize) T {
    return @as(*align(1) const T, @ptrCast(base + off)).*;
}

fn writeT(comptime T: type, base: [*]u8, off: usize, val: T) void {
    @as(*align(1) T, @ptrCast(base + off)).* = val;
}

fn poolAlloc(allocator_data: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque {
    _ = allocator_data;
    const MallocFn = *const fn (usize) callconv(.c) ?*anyopaque;
    const f: MallocFn = @as(*const MallocFn, @ptrCast(@alignCast(&g_h.funcs[8]))).*;
    return f(size);
}

fn poolFree(allocator_data: ?*anyopaque, ptr: ?*anyopaque) callconv(.c) void {
    _ = allocator_data;
    if (ptr) |p| {
        const FreeFn = *const fn (?*anyopaque) callconv(.c) void;
        const f: FreeFn = @as(*const FreeFn, @ptrCast(@alignCast(&g_h.funcs[16]))).*;
        f(p);
    }
}

var s_c6_fwver_allocator = ProtobufCAllocator{
    .alloc = poolAlloc,
    .free = poolFree,
    .allocator_data = null,
};

fn tlvHead(out: [*]u8, at: usize, typ: u8, len: u16) usize {
    out[at] = typ;
    out[at + 1] = @truncate(len);
    out[at + 2] = @truncate(len >> 8);
    return at + k_tlv_value;
}

pub export fn c6_fwver_rpc_request(out_opt: ?[*]u8, cap: u16, out_len_opt: ?*u16) callconv(.c) u16 {
    const out = out_opt orelse return k_ra8_err_null_ptr;
    const out_len = out_len_opt orelse return k_ra8_err_null_ptr;
    out_len.* = 0;

    var body = RpcReqGetCoprocessorFwVersion{};
    rpc__req__get_coprocessor_fw_version__init(&body);

    var req = Rpc{};
    rpc__init(&req);
    writeT(i32, &req.raw, 12, RPC_TYPE__Req);
    writeT(i32, &req.raw, 16, RPC_ID__Req_GetCoprocessorFwVersion);
    writeT(u32, &req.raw, 20, k_c6_fwver_rpc_uid);
    writeT(u32, &req.raw, 24, RPC__PAYLOAD_REQ_GET_COPROCESSOR_FWVERSION);
    writeT(usize, &req.raw, 28, @intFromPtr(&body));

    const proto_len = rpc__get_packed_size(&req);
    if (cap < proto_len + k_tlv_overhead) return k_ra8_err_invalid_size;

    var at = tlvHead(out, 0, k_tlv_t_epname, k_tlv_ep_len);
    @memcpy(out[at..][0..k_tlv_ep_len], RPC_EP_NAME_RSP);
    at += k_tlv_ep_len;
    at = tlvHead(out, at, k_tlv_t_data, @intCast(proto_len));

    if (rpc__pack(&req, out + at) != proto_len) return k_ra8_err_validation_failed;
    out_len.* = @intCast(at + proto_len);
    return k_ra8_ok;
}

fn tlvBody(payload: [*]const u8, len: u16, proto_len: *u16) ?[*]const u8 {
    proto_len.* = 0;
    const data_tag = k_tlv_value + k_tlv_ep_len;
    if (len < k_tlv_overhead or payload[0] != k_tlv_t_epname or payload[data_tag] != k_tlv_t_data) return null;
    const seen_ep: u16 = @as(u16, payload[1]) | (@as(u16, payload[2]) << 8);
    if (seen_ep != k_tlv_ep_len) return null;
    for (0..k_tlv_ep_len) |i| {
        const g = payload[k_tlv_value + i];
        if (g != RPC_EP_NAME_RSP[i] and g != RPC_EP_NAME_EVT[i]) return null;
    }
    const body_len: u16 = @as(u16, payload[data_tag + 1]) | (@as(u16, payload[data_tag + 2]) << 8);
    if (body_len == 0 or @as(u32, body_len) + k_tlv_overhead > len) return null;
    proto_len.* = body_len;
    return payload + k_tlv_overhead;
}

fn takeMsg(msg: [*]const u8) bool {
    const msg_type = readT(i32, msg, 12);
    const msg_id = readT(i32, msg, 16);
    const uid = readT(u32, msg, 20);
    const payload_case = readT(u32, msg, 24);
    const body_addr = readT(usize, msg, 28);
    if (msg_type != RPC_TYPE__Resp or msg_id != RPC_ID__Resp_GetCoprocessorFwVersion or
        payload_case != RPC__PAYLOAD_RESP_GET_COPROCESSOR_FWVERSION or body_addr == 0)
    {
        return false;
    }
    const body: [*]const u8 = @ptrFromInt(body_addr);
    s_c6_fwver_rsp.uid = uid;
    s_c6_fwver_rsp.resp = readT(i32, body, 12);
    s_c6_fwver_rsp.major = readT(u32, body, 16);
    s_c6_fwver_rsp.minor = readT(u32, body, 20);
    s_c6_fwver_rsp.patch = readT(u32, body, 24);
    s_c6_fwver_rsp.chip_id = readT(u32, body, 40);
    const target_len = readT(usize, body, 44);
    const target_ptr = readT(usize, body, 48);
    s_c6_fwver_rsp.target_len = 0;
    if (target_ptr != 0) {
        const src: [*]const u8 = @ptrFromInt(target_ptr);
        const take = @min(target_len, con.k_c6_fwver_text_max);
        @memcpy(s_c6_fwver_rsp.target[0..take], src[0..take]);
        s_c6_fwver_rsp.target_len = @intCast(take);
    }
    s_c6_fwver_rsp.seen = true;
    return true;
}

pub export fn c6_fwver_rpc_consume(if_type: u8, if_num: u8, payload_opt: ?[*]const u8, len: u16) callconv(.c) bool {
    _ = if_num;
    const payload = payload_opt orelse return false;
    if (if_type != ESP_SERIAL_IF or s_c6_fwver_rsp.seen) return false;

    var proto_len: u16 = 0;
    const proto = tlvBody(payload, len, &proto_len) orelse {
        con.c6_fwver_puts("c6_fwver: serial frame is not an RPC envelope, len=");
        con.c6_fwver_put_u32(len);
        con.c6_fwver_puts("\r\n");
        return false;
    };
    const msg = rpc__unpack(&s_c6_fwver_allocator, proto_len, proto) orelse {
        con.c6_fwver_puts("c6_fwver: protobuf decode refused ");
        con.c6_fwver_put_u32(proto_len);
        con.c6_fwver_puts(" bytes\r\n");
        return false;
    };
    con.c6_fwver_puts("c6_fwver: rpc in type=");
    con.c6_fwver_put_u32(@bitCast(readT(i32, msg, 12)));
    con.c6_fwver_puts(" id=");
    con.c6_fwver_put_u32(@bitCast(readT(i32, msg, 16)));
    con.c6_fwver_puts(" uid=");
    con.c6_fwver_put_u32(readT(u32, msg, 20));
    con.c6_fwver_puts(" proto_bytes=");
    con.c6_fwver_put_u32(proto_len);
    con.c6_fwver_puts("\r\n");

    const matched = takeMsg(msg);
    rpc__free_unpacked(msg, &s_c6_fwver_allocator);
    return matched;
}

fn printCrosscheck() void {
    const seen = priv.c6_fwver_priv_init_version();
    con.c6_fwver_puts("c6_fwver: crosscheck priv_init_event=");
    if (seen == 0) {
        con.c6_fwver_puts("absent -- either the co-processor has not been power-cycled since its last drain, or no tolerably-checksummed bootup INIT event arrived\r\n");
        return;
    }
    const maj = (seen >> 16) & 0xFF;
    const min = (seen >> 8) & 0xFF;
    const pat = seen & 0xFF;
    con.c6_fwver_put_u32(maj);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(min);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(pat);
    const agrees = maj == s_c6_fwver_rsp.major and min == s_c6_fwver_rsp.minor and pat == s_c6_fwver_rsp.patch;
    con.c6_fwver_puts(if (agrees) " agrees with the RPC answer\r\n" else " DISAGREES with the RPC answer\r\n");
}

pub export fn c6_fwver_rpc_report() callconv(.c) bool {
    con.c6_fwver_puts("c6_fwver: expect uid=");
    con.c6_fwver_put_u32(k_c6_fwver_rpc_uid);
    con.c6_fwver_puts(" resp=0 fw=");
    con.c6_fwver_put_u32(ESP_HOSTED_VERSION_MAJOR_1);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(ESP_HOSTED_VERSION_MINOR_1);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(ESP_HOSTED_VERSION_PATCH_1);
    con.c6_fwver_puts(" (the vendored host driver's own version) chip_id=0x");
    con.c6_fwver_put_hex(ESP_PRIV_FIRMWARE_CHIP_ESP32C6, con.k_c6_fwver_hex_byte);
    con.c6_fwver_puts("\r\n");

    if (!s_c6_fwver_rsp.seen) {
        con.c6_fwver_puts("c6_fwver: FAIL no RPC response decoded\r\n");
        printCrosscheck();
        return false;
    }
    con.c6_fwver_puts("c6_fwver: rsp uid=");
    con.c6_fwver_put_u32(s_c6_fwver_rsp.uid);
    con.c6_fwver_puts(" resp=");
    con.c6_fwver_put_i32(s_c6_fwver_rsp.resp);
    con.c6_fwver_puts(" fw=");
    con.c6_fwver_put_u32(s_c6_fwver_rsp.major);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(s_c6_fwver_rsp.minor);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(s_c6_fwver_rsp.patch);
    con.c6_fwver_puts(" chip_id=0x");
    con.c6_fwver_put_hex(s_c6_fwver_rsp.chip_id, con.k_c6_fwver_hex_byte);
    con.c6_fwver_puts(" idf_target=");
    con.c6_fwver_put_text(&s_c6_fwver_rsp.target, s_c6_fwver_rsp.target_len);
    con.c6_fwver_puts("\r\n");
    printCrosscheck();

    if (s_c6_fwver_rsp.uid != k_c6_fwver_rpc_uid) {
        con.c6_fwver_puts("c6_fwver: FAIL response UID mismatch\r\n");
        return false;
    }
    if (s_c6_fwver_rsp.resp != 0) {
        con.c6_fwver_puts("c6_fwver: FAIL co-processor reported an error result\r\n");
        return false;
    }
    if (s_c6_fwver_rsp.major != ESP_HOSTED_VERSION_MAJOR_1 or
        s_c6_fwver_rsp.minor != ESP_HOSTED_VERSION_MINOR_1 or
        s_c6_fwver_rsp.patch != ESP_HOSTED_VERSION_PATCH_1)
    {
        con.c6_fwver_puts("c6_fwver: FAIL co-processor firmware version is not the one this host was built against\r\n");
        return false;
    }
    if (s_c6_fwver_rsp.chip_id != ESP_PRIV_FIRMWARE_CHIP_ESP32C6) {
        con.c6_fwver_puts("c6_fwver: FAIL the answering co-processor is not an ESP32-C6\r\n");
        return false;
    }
    con.c6_fwver_puts("c6_fwver: PASS esp-hosted RPC round-trip, co-processor firmware ");
    con.c6_fwver_put_u32(s_c6_fwver_rsp.major);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(s_c6_fwver_rsp.minor);
    con.c6_fwver_puts(".");
    con.c6_fwver_put_u32(s_c6_fwver_rsp.patch);
    con.c6_fwver_puts("\r\n");
    return true;
}

pub export fn c6_fwver_dispatch(if_type: u8, if_num: u8, payload: ?[*]const u8, len: u16) callconv(.c) bool {
    con.c6_fwver_puts("c6_fwver: frame if_type=");
    con.c6_fwver_put_u32(if_type);
    con.c6_fwver_puts(" if_num=");
    con.c6_fwver_put_u32(if_num);
    con.c6_fwver_puts(" len=");
    con.c6_fwver_put_u32(len);
    con.c6_fwver_puts("\r\n");
    if (if_type == 5) return priv.c6_fwver_priv_consume(if_type, if_num, payload, len);
    if (if_type == ESP_SERIAL_IF) return c6_fwver_rpc_consume(if_type, if_num, payload, len);
    con.c6_fwver_puts("c6_fwver: frame on an interface this app does not use\r\n");
    return false;
}
