//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP_SERIAL_IF RPC channel: native `ra8_c6proto` request, response decode,
//! and version-lock verdict.

const proto = @import("ra8_c6proto");
const schema = proto.schema;
const codec_rpc = proto.codec_rpc;
const con = @import("c6_fwver_console.zig");
const priv = @import("c6_fwver_priv.zig");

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

const RPC_EP_NAME_RSP = "RPCRsp";
const RPC_EP_NAME_EVT = "RPCEvt";
const k_tlv_t_epname: u8 = 0x01;
const k_tlv_t_data: u8 = 0x02;
const k_tlv_value: usize = 3;
const k_tlv_ep_len: usize = 6;
const k_tlv_overhead: usize = k_tlv_value + k_tlv_ep_len + k_tlv_value;

var s_c6_fwver_rsp = C6FwverRsp{};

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

    const req = schema.RpcMessage.initCmd(k_c6_fwver_rpc_uid, .{ .get_coprocessor_fw_version = {} });
    const proto_len = codec_rpc.encodedRpcSize(&req) catch return k_ra8_err_validation_failed;
    if (cap < proto_len + k_tlv_overhead) return k_ra8_err_invalid_size;

    var at = tlvHead(out, 0, k_tlv_t_epname, k_tlv_ep_len);
    @memcpy(out[at..][0..k_tlv_ep_len], RPC_EP_NAME_RSP);
    at += k_tlv_ep_len;
    at = tlvHead(out, at, k_tlv_t_data, @intCast(proto_len));

    const encoded = codec_rpc.encodeRpc(&req, out[at..cap]) catch return k_ra8_err_validation_failed;
    if (encoded.len != proto_len) return k_ra8_err_validation_failed;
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

fn takeMsg(msg: *const schema.RpcMessage) bool {
    if (msg.msg_type != .resp or msg.msg_id != .resp_get_coprocessor_fw_version) return false;
    const fw = switch (msg.payload) {
        .resp => |r| switch (r) {
            .get_coprocessor_fw_version => |v| v,
            else => return false,
        },
        else => return false,
    };
    s_c6_fwver_rsp.uid = msg.uid;
    s_c6_fwver_rsp.resp = fw.resp;
    s_c6_fwver_rsp.major = fw.major1;
    s_c6_fwver_rsp.minor = fw.minor1;
    s_c6_fwver_rsp.patch = fw.patch1;
    s_c6_fwver_rsp.chip_id = fw.chip_id;
    const src = fw.idf_target.slice();
    const take = @min(src.len, con.k_c6_fwver_text_max);
    @memcpy(s_c6_fwver_rsp.target[0..take], src[0..take]);
    s_c6_fwver_rsp.target_len = @intCast(take);
    s_c6_fwver_rsp.seen = true;
    return true;
}

pub export fn c6_fwver_rpc_consume(if_type: u8, if_num: u8, payload_opt: ?[*]const u8, len: u16) callconv(.c) bool {
    _ = if_num;
    const payload = payload_opt orelse return false;
    if (if_type != ESP_SERIAL_IF or s_c6_fwver_rsp.seen) return false;

    var proto_len: u16 = 0;
    const rpc_bytes = tlvBody(payload, len, &proto_len) orelse {
        con.c6_fwver_puts("c6_fwver: serial frame is not an RPC envelope, len=");
        con.c6_fwver_put_u32(len);
        con.c6_fwver_puts("\r\n");
        return false;
    };
    const msg = codec_rpc.decodeRpc(rpc_bytes[0..proto_len]) catch {
        con.c6_fwver_puts("c6_fwver: protobuf decode refused ");
        con.c6_fwver_put_u32(proto_len);
        con.c6_fwver_puts(" bytes\r\n");
        return false;
    };
    con.c6_fwver_puts("c6_fwver: rpc in type=");
    con.c6_fwver_put_u32(@backingInt(msg.msg_type));
    con.c6_fwver_puts(" id=");
    con.c6_fwver_put_u32(@backingInt(msg.msg_id));
    con.c6_fwver_puts(" uid=");
    con.c6_fwver_put_u32(msg.uid);
    con.c6_fwver_puts(" proto_bytes=");
    con.c6_fwver_put_u32(proto_len);
    con.c6_fwver_puts("\r\n");

    return takeMsg(&msg);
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
