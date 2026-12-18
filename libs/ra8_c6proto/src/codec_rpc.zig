//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-schema Protobuf3 encoder and decoder for top-level ESP-Hosted
//! `message Rpc` (`ctrl_cmd`, `ctrl_resp`, `ctrl_event`), plus zero-copy
//! SPI-frame <-> Serial-TLV <-> Rpc packetizers.

const wire = @import("wire.zig");
const schema = @import("schema.zig");
const sub = @import("codec_sub.zig");
const codec_resp = @import("codec_resp.zig");
const codec_event = @import("codec_event.zig");
const spi = @import("spi_frame.zig");

const Encoder = wire.Encoder;
const Decoder = wire.Decoder;
const Error = wire.Error;

pub const FrameRpcError = Error || error{
    FrameTooSmall,
    InvalidSpiFrame,
    BadChecksum,
    NotSerialInterface,
    InvalidTlvEnvelope,
};

// ---------------------------------------------------------------------------
// Request (`ctrl_cmd`) Submessage Encoders / Decoders
// ---------------------------------------------------------------------------

fn encodeEmpty(_: *Encoder, _: void) Error!void {}

fn decodeEmpty(dec: *Decoder) Error!void {
    while (try dec.nextTag()) |tag| {
        try dec.skipField(tag);
    }
}

fn encodeReqSingleInt32(enc: *Encoder, val: i32) Error!void {
    try enc.writeInt32(1, val);
}

fn decodeReqSingleInt32(dec: *Decoder) Error!i32 {
    var out: i32 = 0;
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqSetMac(enc: *Encoder, v: anytype) Error!void {
    try enc.writeBytes(1, v.mac.slice());
    try enc.writeInt32(2, v.mode);
}

fn decodeReqSetMac(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "set_mac_address") {
    var out: @FieldType(schema.CtrlCmd, "set_mac_address") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.mac.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.mode = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqOtaWrite(enc: *Encoder, v: anytype) Error!void {
    try enc.writeBytes(1, v.ota_data);
}

fn decodeReqOtaWrite(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "ota_write") {
    var out: @FieldType(schema.CtrlCmd, "ota_write") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                out.ota_data = try dec.readBytes();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqConfigHeartbeat(enc: *Encoder, v: anytype) Error!void {
    try enc.writeBool(1, v.enable);
    try enc.writeInt32(2, v.duration);
}

fn decodeReqConfigHeartbeat(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "config_heartbeat") {
    var out: @FieldType(schema.CtrlCmd, "config_heartbeat") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.enable = try dec.readBool();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.duration = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqWifiInit(enc: *Encoder, v: anytype) Error!void {
    if (v.cfg) |*cfg| try enc.writeSubmessage(1, cfg, sub.encodeWifiInitConfig);
}

fn decodeReqWifiInit(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "wifi_init") {
    var out: @FieldType(schema.CtrlCmd, "wifi_init") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.cfg = try sub.decodeWifiInitConfig(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqWifiSetConfig(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.iface);
    if (v.cfg) |*cfg| try enc.writeSubmessage(2, cfg, sub.encodeWifiConfig);
}

fn decodeReqWifiSetConfig(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "wifi_set_config") {
    var out: @FieldType(schema.CtrlCmd, "wifi_set_config") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.iface = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.cfg = try sub.decodeWifiConfig(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqWifiScanStart(enc: *Encoder, v: anytype) Error!void {
    if (v.config) |*cfg| try enc.writeSubmessage(1, cfg, sub.encodeWifiScanConfig);
    try enc.writeBool(2, v.block);
    try enc.writeInt32(3, v.config_set);
}

fn decodeReqWifiScanStart(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "wifi_scan_start") {
    var out: @FieldType(schema.CtrlCmd, "wifi_scan_start") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.config = try sub.decodeWifiScanConfig(&s);
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.block = try dec.readBool();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.config_set = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqWifiSetChannel(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.primary);
    try enc.writeInt32(2, v.second);
}

fn decodeReqWifiSetChannel(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "wifi_set_channel") {
    var out: @FieldType(schema.CtrlCmd, "wifi_set_channel") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.primary = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.second = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqWifiSetCountry(enc: *Encoder, v: anytype) Error!void {
    if (v.country) |*co| try enc.writeSubmessage(1, co, sub.encodeWifiCountry);
}

fn decodeReqWifiSetCountry(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "wifi_set_country") {
    var out: @FieldType(schema.CtrlCmd, "wifi_set_country") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.country = try sub.decodeWifiCountry(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqFeatureControl(enc: *Encoder, v: anytype) Error!void {
    try enc.writeUint32(1, @backingInt(v.feature));
    try enc.writeUint32(2, @backingInt(v.command));
    try enc.writeUint32(3, @backingInt(v.option));
}

fn decodeReqFeatureControl(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "feature_control") {
    var out: @FieldType(schema.CtrlCmd, "feature_control") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.feature = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.command = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.option = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeReqCustomRpc(enc: *Encoder, v: anytype) Error!void {
    try enc.writeUint32(1, v.custom_msg_id);
    try enc.writeBytes(2, v.data);
}

fn decodeReqCustomRpc(dec: *Decoder) Error!@FieldType(schema.CtrlCmd, "custom_rpc") {
    var out: @FieldType(schema.CtrlCmd, "custom_rpc") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.custom_msg_id = try dec.readUint32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                out.data = try dec.readBytes();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeCmdPayload(enc: *Encoder, cmd: *const schema.CtrlCmd) Error!void {
    switch (cmd.*) {
        .get_mac_address => |v| try enc.writeSubmessage(257, v.mode, encodeReqSingleInt32),
        .set_mac_address => |*v| try enc.writeSubmessage(258, v, encodeReqSetMac),
        .get_wifi_mode => try enc.writeSubmessage(259, {}, encodeEmpty),
        .set_wifi_mode => |v| try enc.writeSubmessage(260, v.mode, encodeReqSingleInt32),
        .ota_activate => try enc.writeSubmessage(266, {}, encodeEmpty),
        .wifi_set_ps => |v| try enc.writeSubmessage(270, v.ps_type, encodeReqSingleInt32),
        .wifi_get_ps => try enc.writeSubmessage(271, {}, encodeEmpty),
        .ota_begin => try enc.writeSubmessage(272, {}, encodeEmpty),
        .ota_write => |*v| try enc.writeSubmessage(273, v, encodeReqOtaWrite),
        .ota_end => try enc.writeSubmessage(274, {}, encodeEmpty),
        .wifi_set_max_tx_power => |v| try enc.writeSubmessage(275, v.power, encodeReqSingleInt32),
        .wifi_get_max_tx_power => try enc.writeSubmessage(276, {}, encodeEmpty),
        .config_heartbeat => |*v| try enc.writeSubmessage(277, v, encodeReqConfigHeartbeat),
        .wifi_init => |*v| try enc.writeSubmessage(278, v, encodeReqWifiInit),
        .wifi_deinit => try enc.writeSubmessage(279, {}, encodeEmpty),
        .wifi_start => try enc.writeSubmessage(280, {}, encodeEmpty),
        .wifi_stop => try enc.writeSubmessage(281, {}, encodeEmpty),
        .wifi_connect => try enc.writeSubmessage(282, {}, encodeEmpty),
        .wifi_disconnect => try enc.writeSubmessage(283, {}, encodeEmpty),
        .wifi_set_config => |*v| try enc.writeSubmessage(284, v, encodeReqWifiSetConfig),
        .wifi_get_config => |v| try enc.writeSubmessage(285, v.iface, encodeReqSingleInt32),
        .wifi_scan_start => |*v| try enc.writeSubmessage(286, v, encodeReqWifiScanStart),
        .wifi_scan_stop => try enc.writeSubmessage(287, {}, encodeEmpty),
        .wifi_scan_get_ap_num => try enc.writeSubmessage(288, {}, encodeEmpty),
        .wifi_scan_get_ap_records => |v| try enc.writeSubmessage(289, v.number, encodeReqSingleInt32),
        .wifi_clear_ap_list => try enc.writeSubmessage(290, {}, encodeEmpty),
        .wifi_sta_get_ap_info => try enc.writeSubmessage(294, {}, encodeEmpty),
        .wifi_set_channel => |*v| try enc.writeSubmessage(301, v, encodeReqWifiSetChannel),
        .wifi_get_channel => try enc.writeSubmessage(302, {}, encodeEmpty),
        .wifi_set_country => |*v| try enc.writeSubmessage(303, v, encodeReqWifiSetCountry),
        .wifi_get_country => try enc.writeSubmessage(304, {}, encodeEmpty),
        .wifi_sta_get_rssi => try enc.writeSubmessage(341, {}, encodeEmpty),
        .get_coprocessor_fw_version => try enc.writeSubmessage(350, {}, encodeEmpty),
        .wifi_scan_get_ap_record => try enc.writeSubmessage(351, {}, encodeEmpty),
        .feature_control => |*v| try enc.writeSubmessage(387, v, encodeReqFeatureControl),
        .custom_rpc => |*v| try enc.writeSubmessage(388, v, encodeReqCustomRpc),
    }
}

fn decodeCmdPayload(field: u29, s: *Decoder) Error!?schema.CtrlCmd {
    return switch (field) {
        257 => .{ .get_mac_address = .{ .mode = try decodeReqSingleInt32(s) } },
        258 => .{ .set_mac_address = try decodeReqSetMac(s) },
        259 => blk: {
            try decodeEmpty(s);
            break :blk .get_wifi_mode;
        },
        260 => .{ .set_wifi_mode = .{ .mode = try decodeReqSingleInt32(s) } },
        266 => blk: {
            try decodeEmpty(s);
            break :blk .ota_activate;
        },
        270 => .{ .wifi_set_ps = .{ .ps_type = try decodeReqSingleInt32(s) } },
        271 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_get_ps;
        },
        272 => blk: {
            try decodeEmpty(s);
            break :blk .ota_begin;
        },
        273 => .{ .ota_write = try decodeReqOtaWrite(s) },
        274 => blk: {
            try decodeEmpty(s);
            break :blk .ota_end;
        },
        275 => .{ .wifi_set_max_tx_power = .{ .power = try decodeReqSingleInt32(s) } },
        276 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_get_max_tx_power;
        },
        277 => .{ .config_heartbeat = try decodeReqConfigHeartbeat(s) },
        278 => .{ .wifi_init = try decodeReqWifiInit(s) },
        279 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_deinit;
        },
        280 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_start;
        },
        281 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_stop;
        },
        282 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_connect;
        },
        283 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_disconnect;
        },
        284 => .{ .wifi_set_config = try decodeReqWifiSetConfig(s) },
        285 => .{ .wifi_get_config = .{ .iface = try decodeReqSingleInt32(s) } },
        286 => .{ .wifi_scan_start = try decodeReqWifiScanStart(s) },
        287 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_scan_stop;
        },
        288 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_scan_get_ap_num;
        },
        289 => .{ .wifi_scan_get_ap_records = .{ .number = try decodeReqSingleInt32(s) } },
        290 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_clear_ap_list;
        },
        294 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_sta_get_ap_info;
        },
        301 => .{ .wifi_set_channel = try decodeReqWifiSetChannel(s) },
        302 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_get_channel;
        },
        303 => .{ .wifi_set_country = try decodeReqWifiSetCountry(s) },
        304 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_get_country;
        },
        341 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_sta_get_rssi;
        },
        350 => blk: {
            try decodeEmpty(s);
            break :blk .get_coprocessor_fw_version;
        },
        351 => blk: {
            try decodeEmpty(s);
            break :blk .wifi_scan_get_ap_record;
        },
        387 => .{ .feature_control = try decodeReqFeatureControl(s) },
        388 => .{ .custom_rpc = try decodeReqCustomRpc(s) },
        else => null,
    };
}

// ---------------------------------------------------------------------------
// Top-Level `message Rpc` Encoder / Decoder
// ---------------------------------------------------------------------------

pub fn encodeRpcInto(enc: *Encoder, msg: *const schema.RpcMessage) Error!void {
    try enc.writeUint32(1, @backingInt(msg.msg_type));
    try enc.writeUint32(2, @backingInt(msg.msg_id));
    try enc.writeUint32(3, msg.uid);

    switch (msg.payload) {
        .none => {},
        .cmd => |*c| try encodeCmdPayload(enc, c),
        .resp => |*r| try codec_resp.encode(enc, r),
        .event => |*e| try codec_event.encode(enc, e),
        .unknown => |u| try enc.writeBytesAlways(u.field_number, u.raw),
    }
}

pub fn encodedRpcSize(msg: *const schema.RpcMessage) Error!usize {
    var sz = Encoder.sizer();
    try encodeRpcInto(&sz, msg);
    return sz.len();
}

pub fn encodeRpc(msg: *const schema.RpcMessage, out: []u8) Error![]u8 {
    var enc = Encoder.init(out);
    try encodeRpcInto(&enc, msg);
    return out[0..enc.len()];
}

pub fn decodeRpc(data: []const u8) Error!schema.RpcMessage {
    var dec = Decoder.init(data);
    var out: schema.RpcMessage = .{};

    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.msg_type = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.msg_id = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.uid = try dec.readUint32();
            },
            else => {
                if (tag.wire_type == .len and tag.field_number >= 257 and tag.field_number <= 790) {
                    var sub_dec = try dec.subDecoder();
                    if (try decodeCmdPayload(tag.field_number, &sub_dec)) |cmd| {
                        out.payload = .{ .cmd = cmd };
                    } else if (try codec_resp.decode(tag.field_number, &sub_dec)) |resp| {
                        out.payload = .{ .resp = resp };
                    } else if (try codec_event.decode(tag.field_number, &sub_dec)) |ev| {
                        out.payload = .{ .event = ev };
                    } else {
                        out.payload = .{ .unknown = .{
                            .field_number = tag.field_number,
                            .raw = sub_dec.buf,
                        } };
                    }
                } else {
                    try dec.skipField(tag);
                }
            },
        }
    }
    return out;
}

// ---------------------------------------------------------------------------
// End-to-End SPI Frame <-> Serial TLV <-> Rpc Protobuf Helpers
// ---------------------------------------------------------------------------

/// Encode an `RpcMessage` directly into an outbound SPI transaction buffer
/// (`12-byte esp_payload_header + 12-byte Serial TLV + protobuf body`),
/// zero-padding trailing bytes and computing the 16-bit header checksum.
/// Returns the total active frame span (`12 + tlv_len`).
pub fn encodeRpcSpiFrame(
    msg: *const schema.RpcMessage,
    tx_buf: []u8,
    seq_num: u16,
    flags: u8,
) FrameRpcError!usize {
    const hdr_total: usize = @as(usize, spi.Frame.header_bytes) + @as(usize, spi.SerialTlv.overhead);
    if (tx_buf.len < hdr_total) return error.FrameTooSmall;

    const max_proto: usize = @min(
        tx_buf.len - hdr_total,
        @as(usize, spi.Frame.max_payload) - @as(usize, spi.SerialTlv.overhead),
    );
    const body_slice = try encodeRpc(msg, tx_buf[hdr_total .. hdr_total + max_proto]);
    if (body_slice.len == 0) return error.InvalidTlvEnvelope;

    const ep: spi.SerialTlv.Endpoint = if (msg.msg_type == .event) .evt else .rsp;
    const proto_len: u16 = @intCast(body_slice.len);
    _ = spi.SerialTlv.open(tx_buf[spi.Frame.header_bytes..], ep, proto_len) orelse return error.FrameTooSmall;

    const tlv_len: u16 = proto_len + spi.SerialTlv.overhead;
    if (!spi.sealStaged(tx_buf, .{
        .if_type = .serial,
        .if_num = 0,
        .flags = flags,
        .seq_num = seq_num,
    }, tlv_len)) {
        return error.FrameTooSmall;
    }
    return @as(usize, spi.Frame.header_bytes) + @as(usize, tlv_len);
}

/// Decode a received SPI transaction buffer carrying an ESP-Hosted serial RPC
/// frame (verifies SPI header, checksum, `ESP_SERIAL_IF`, TLV envelope, and
/// protobuf `Rpc` message). Zero heap allocations.
pub fn decodeRpcSpiFrame(rx_buf: []const u8) FrameRpcError!schema.RpcMessage {
    const view = switch (spi.classify(rx_buf)) {
        .data => |v| v,
        .bad_checksum => return error.BadChecksum,
        .idle, .malformed, .priv_init => return error.InvalidSpiFrame,
    };
    if (view.header.if_type != .serial) return error.NotSerialInterface;

    const payload = view.payload(rx_buf);
    const tlv = spi.SerialTlv.decode(payload) orelse return error.InvalidTlvEnvelope;
    return decodeRpc(tlv.body);
}

// --- tests ---

const std = @import("std");
const testing = std.testing;
const transport = @import("transport.zig");

fn roundTrip(msg: *const schema.RpcMessage) !schema.RpcMessage {
    var buf: [2048]u8 = undefined;
    const expected_len = try encodedRpcSize(msg);
    const encoded = try encodeRpc(msg, &buf);
    try testing.expectEqual(expected_len, encoded.len);
    return try decodeRpc(encoded);
}

test "golden protobuf wire bytes match pinned esp_hosted_rpc.pb-c.c + protobuf-c byte-for-byte" {
    var buf: [256]u8 = undefined;

    // 1) Req_WifiStart (msg_type=Req, msg_id=280, uid=1, empty oneof)
    {
        const msg = schema.RpcMessage.initCmd(1, .wifi_start);
        const golden = [_]u8{
            0x08, 0x01, 0x10, 0x98, 0x02, 0x18, 0x01, 0xc2, 0x11, 0x00,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqual(schema.RpcId.req_wifi_start, dec.msg_id);
        try testing.expectEqual(@as(u32, 1), dec.uid);
    }

    // 2) Req_SetWifiMode (msg_type=Req, msg_id=260, uid=2, mode=1)
    {
        const msg = schema.RpcMessage.initCmd(2, .{ .set_wifi_mode = .{ .mode = 1 } });
        const golden = [_]u8{
            0x08, 0x01, 0x10, 0x84, 0x02, 0x18, 0x02, 0xa2, 0x10, 0x02, 0x08, 0x01,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqual(@as(i32, 1), dec.payload.cmd.set_wifi_mode.mode);
    }

    // 3) Req_WifiInit (nested submessage + u64 feature_caps + bool + int32)
    {
        const msg = schema.RpcMessage.initCmd(10, .{
            .wifi_init = .{ .cfg = .{
                .static_rx_buf_num = 10,
                .dynamic_rx_buf_num = 32,
                .feature_caps = 0x1122334455667788,
                .sta_disconnected_pm = true,
                .magic = 0x1F2F3F4F,
            } },
        });
        const golden = [_]u8{
            0x08, 0x01, 0x10, 0x96, 0x02, 0x18, 0x0a, 0xb2, 0x11, 0x1b, 0x0a, 0x19,
            0x08, 0x0a, 0x10, 0x20, 0x88, 0x01, 0x88, 0xef, 0x99, 0xab, 0xc5, 0xe8,
            0x8c, 0x91, 0x11, 0x90, 0x01, 0x01, 0xa0, 0x01, 0xcf, 0xfe, 0xbc, 0xf9,
            0x01,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqual(@as(u64, 0x1122334455667788), dec.payload.cmd.wifi_init.cfg.?.feature_caps);
        try testing.expect(dec.payload.cmd.wifi_init.cfg.?.sta_disconnected_pm);
        try testing.expectEqual(@as(i32, 0x1F2F3F4F), dec.payload.cmd.wifi_init.cfg.?.magic);
    }

    // 4) Req_WifiSetConfig (4-level deep nested STA config with negative RSSI -80)
    {
        const msg = schema.RpcMessage.initCmd(11, .{
            .wifi_set_config = .{
                .iface = 0,
                .cfg = .{ .sta = .{
                    .ssid = try schema.BoundedBytes(33).fromSlice("RA8-Lab"),
                    .password = try schema.BoundedBytes(65).fromSlice("pass1234"),
                    .bssid_set = true,
                    .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xAA, 0xBB, 0xCC, 0x11, 0x22, 0x33 }),
                    .channel = 6,
                    .threshold = .{ .rssi = -80, .authmode = 3 },
                    .pmf_cfg = .{ .capable = true, .required = false },
                } },
            },
        });
        const golden = [_]u8{
            0x08, 0x01, 0x10, 0x9c, 0x02, 0x18, 0x0b, 0xe2, 0x11, 0x36, 0x12, 0x34,
            0x12, 0x32, 0x0a, 0x07, 0x52, 0x41, 0x38, 0x2d, 0x4c, 0x61, 0x62, 0x12,
            0x08, 0x70, 0x61, 0x73, 0x73, 0x31, 0x32, 0x33, 0x34, 0x20, 0x01, 0x2a,
            0x06, 0xaa, 0xbb, 0xcc, 0x11, 0x22, 0x33, 0x30, 0x06, 0x4a, 0x0d, 0x08,
            0xb0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01, 0x10, 0x03,
            0x52, 0x02, 0x08, 0x01,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqual(@as(i32, -80), dec.payload.cmd.wifi_set_config.cfg.?.sta.threshold.?.rssi);
        try testing.expectEqualSlices(u8, "RA8-Lab", dec.payload.cmd.wifi_set_config.cfg.?.sta.ssid.slice());
    }

    // 5) Req_FeatureControl (Bluetooth BT_Init)
    {
        const msg = schema.RpcMessage.initCmd(13, .{
            .feature_control = .{
                .feature = .bluetooth,
                .command = .bt_init,
                .option = .none,
            },
        });
        const golden = [_]u8{
            0x08, 0x01, 0x10, 0x83, 0x03, 0x18, 0x0d, 0x9a, 0x18, 0x04, 0x08, 0x01,
            0x10, 0x01,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqual(schema.RpcFeature.bluetooth, dec.payload.cmd.feature_control.feature);
    }

    // 6) Resp_GetCoprocessorFwVersion
    {
        const msg = schema.RpcMessage.initResp(21, .{
            .get_coprocessor_fw_version = .{
                .resp = 0,
                .major1 = 2,
                .minor1 = 12,
                .patch1 = 11,
                .chip_id = 13,
                .idf_target = try schema.BoundedBytes(16).fromSlice("esp32c6"),
            },
        });
        const golden = [_]u8{
            0x08, 0x02, 0x10, 0xde, 0x04, 0x18, 0x15, 0xf2, 0x25, 0x11, 0x10, 0x02,
            0x18, 0x0c, 0x20, 0x0b, 0x40, 0x0d, 0x4a, 0x07, 0x65, 0x73, 0x70, 0x33,
            0x32, 0x63, 0x36,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqualSlices(u8, "esp32c6", dec.payload.resp.get_coprocessor_fw_version.idf_target.slice());
    }

    // 7) Resp_WifiStaGetRssi (-65)
    {
        const msg = schema.RpcMessage.initResp(9, .{ .wifi_sta_get_rssi = .{ .resp = 0, .rssi = -65 } });
        const golden = [_]u8{
            0x08, 0x02, 0x10, 0xd5, 0x04, 0x18, 0x09, 0xaa, 0x25, 0x0b, 0x10, 0xbf,
            0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqual(@as(i32, -65), dec.payload.resp.wifi_sta_get_rssi.rssi);
    }

    // 8) Event_StaDisconnected (uid=0, reason=201, rssi=-90)
    {
        const msg = schema.RpcMessage.initEvent(0, .{
            .sta_disconnected = .{ .resp = 0, .sta_disconnected = .{
                .ssid = try schema.BoundedBytes(33).fromSlice("HomeNet"),
                .ssid_len = 7,
                .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01 }),
                .reason = 201,
                .rssi = -90,
            } },
        });
        const golden = [_]u8{
            0x08, 0x03, 0x10, 0x88, 0x06, 0xc2, 0x30, 0x23, 0x12, 0x21, 0x0a, 0x07,
            0x48, 0x6f, 0x6d, 0x65, 0x4e, 0x65, 0x74, 0x10, 0x07, 0x1a, 0x06, 0xde,
            0xad, 0xbe, 0xef, 0x00, 0x01, 0x20, 0xc9, 0x01, 0x28, 0xa6, 0xff, 0xff,
            0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01,
        };
        try testing.expectEqualSlices(u8, &golden, try encodeRpc(&msg, &buf));
        const dec = try decodeRpc(&golden);
        try testing.expectEqual(@as(i32, -90), dec.payload.event.sta_disconnected.sta_disconnected.?.rssi);
        try testing.expectEqual(@as(u32, 201), dec.payload.event.sta_disconnected.sta_disconnected.?.reason);
    }
}

test "all bare ctrl_cmd and status-only ctrl_resp round-trip" {
    const bare_cmds = [_]schema.CtrlCmd{
        .get_wifi_mode,
        .ota_activate,
        .wifi_get_ps,
        .ota_begin,
        .ota_end,
        .wifi_get_max_tx_power,
        .wifi_deinit,
        .wifi_start,
        .wifi_stop,
        .wifi_connect,
        .wifi_disconnect,
        .wifi_scan_stop,
        .wifi_scan_get_ap_num,
        .wifi_clear_ap_list,
        .wifi_sta_get_ap_info,
        .wifi_get_channel,
        .wifi_get_country,
        .wifi_sta_get_rssi,
        .get_coprocessor_fw_version,
        .wifi_scan_get_ap_record,
    };
    for (bare_cmds, 1..) |cmd, idx| {
        const msg = schema.RpcMessage.initCmd(@intCast(idx), cmd);
        const got = try roundTrip(&msg);
        try testing.expectEqual(msg.msg_type, got.msg_type);
        try testing.expectEqual(msg.msg_id, got.msg_id);
        try testing.expectEqual(msg.uid, got.uid);
        try testing.expectEqual(std.meta.activeTag(cmd), std.meta.activeTag(got.payload.cmd));
        try testing.expect(schema.respIdForReq(msg.msg_id) != null);
    }

    const status_resps = [_]schema.CtrlResp{
        .{ .set_mac_address = .{ .resp = 0 } },
        .{ .set_wifi_mode = .{ .resp = -1 } },
        .{ .ota_activate = .{ .resp = 0 } },
        .{ .wifi_set_ps = .{ .resp = 0 } },
        .{ .ota_begin = .{ .resp = 0 } },
        .{ .ota_write = .{ .resp = -259 } },
        .{ .ota_end = .{ .resp = 0 } },
        .{ .wifi_set_max_tx_power = .{ .resp = 0 } },
        .{ .config_heartbeat = .{ .resp = 0 } },
        .{ .wifi_init = .{ .resp = 0 } },
        .{ .wifi_deinit = .{ .resp = 0 } },
        .{ .wifi_start = .{ .resp = 0 } },
        .{ .wifi_stop = .{ .resp = 0 } },
        .{ .wifi_connect = .{ .resp = -12 } },
        .{ .wifi_disconnect = .{ .resp = 0 } },
        .{ .wifi_set_config = .{ .resp = 0 } },
        .{ .wifi_scan_start = .{ .resp = 0 } },
        .{ .wifi_scan_stop = .{ .resp = 0 } },
        .{ .wifi_clear_ap_list = .{ .resp = 0 } },
        .{ .wifi_set_channel = .{ .resp = 0 } },
        .{ .wifi_set_country = .{ .resp = 0 } },
    };
    for (status_resps, 100..) |resp, idx| {
        const msg = schema.RpcMessage.initResp(@intCast(idx), resp);
        const got = try roundTrip(&msg);
        try testing.expectEqual(msg.msg_id, got.msg_id);
        try testing.expectEqual(resp.status(), got.payload.resp.status());
    }
}

test "nested Wi-Fi init, STA/AP config, scan config, and feature control round-trip" {
    // 1) WifiInit with all 24 fields populated
    const init_msg = schema.RpcMessage.initCmd(10, .{
        .wifi_init = .{ .cfg = .{
            .static_rx_buf_num = 10,
            .dynamic_rx_buf_num = 32,
            .tx_buf_type = 1,
            .static_tx_buf_num = 0,
            .dynamic_tx_buf_num = 32,
            .cache_tx_buf_num = 4,
            .csi_enable = 1,
            .ampdu_rx_enable = 1,
            .ampdu_tx_enable = 1,
            .amsdu_tx_enable = 0,
            .nvs_enable = 1,
            .nano_enable = 0,
            .rx_ba_win = 6,
            .wifi_task_core_id = 0,
            .beacon_max_len = 752,
            .mgmt_sbuf_num = 32,
            .feature_caps = 0xDEAD_BEEF_1234_5678,
            .sta_disconnected_pm = true,
            .espnow_max_encrypt_num = 7,
            .magic = 0x1F2F3F4F,
            .rx_mgmt_buf_type = 1,
            .rx_mgmt_buf_num = 5,
            .tx_hetb_queue_num = 2,
            .dump_hesigb_enable = 1,
        } },
    });
    const got_init = try roundTrip(&init_msg);
    try testing.expectEqual(init_msg.payload.cmd.wifi_init.cfg.?, got_init.payload.cmd.wifi_init.cfg.?);

    // 2) WifiSetConfig (STA)
    const sta_msg = schema.RpcMessage.initCmd(11, .{
        .wifi_set_config = .{
            .iface = 0,
            .cfg = .{ .sta = .{
                .ssid = try schema.BoundedBytes(33).fromSlice("LabWiFi-5G"),
                .password = try schema.BoundedBytes(65).fromSlice("hunter2-secret-pass"),
                .scan_method = 1,
                .bssid_set = true,
                .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xAA, 0xBB, 0xCC, 0x11, 0x22, 0x33 }),
                .channel = 6,
                .listen_interval = 3,
                .sort_method = 1,
                .threshold = .{ .rssi = -85, .authmode = 3, .rssi_5g_adjustment = 5 },
                .pmf_cfg = .{ .capable = true, .required = false },
                .bitmask = 0x05,
                .sae_pwe_h2e = 2,
                .failure_retry_cnt = 4,
                .he_bitmask = 0x11,
                .sae_h2e_identifier = try schema.BoundedBytes(32).fromSlice("h2e-id"),
                .sae_pk_mode = 1,
            } },
        },
    });
    const got_sta = try roundTrip(&sta_msg);
    const decoded_sta = got_sta.payload.cmd.wifi_set_config.cfg.?.sta;
    try testing.expectEqualSlices(u8, "LabWiFi-5G", decoded_sta.ssid.slice());
    try testing.expectEqualSlices(u8, "hunter2-secret-pass", decoded_sta.password.slice());
    try testing.expectEqual(@as(i32, -85), decoded_sta.threshold.?.rssi);
    try testing.expect(decoded_sta.pmf_cfg.?.capable);
    try testing.expectEqualSlices(u8, "h2e-id", decoded_sta.sae_h2e_identifier.slice());

    // 3) WifiGetConfig response (AP)
    const ap_resp = schema.RpcMessage.initResp(12, .{
        .wifi_get_config = .{
            .resp = 0,
            .iface = 1,
            .cfg = .{ .ap = .{
                .ssid = try schema.BoundedBytes(33).fromSlice("RA8-SoftAP"),
                .ssid_len = 10,
                .channel = 11,
                .authmode = 3,
                .max_connection = 4,
                .beacon_interval = 100,
                .ftm_responder = true,
                .bss_max_idle_cfg = .{ .period = 30, .protected_keep_alive = true },
                .gtk_rekey_interval = 600,
            } },
        },
    });
    const got_ap = try roundTrip(&ap_resp);
    try testing.expectEqualSlices(u8, "RA8-SoftAP", got_ap.payload.resp.wifi_get_config.cfg.?.ap.ssid.slice());
    try testing.expectEqual(@as(u32, 30), got_ap.payload.resp.wifi_get_config.cfg.?.ap.bss_max_idle_cfg.?.period);

    // 4) FeatureControl (BLE init/enable)
    const bt_req = schema.RpcMessage.initCmd(13, .{
        .feature_control = .{
            .feature = .bluetooth,
            .command = .bt_init,
            .option = .bt_deinit_release_memory,
        },
    });
    const got_bt = try roundTrip(&bt_req);
    try testing.expectEqual(schema.RpcFeature.bluetooth, got_bt.payload.cmd.feature_control.feature);
    try testing.expectEqual(schema.RpcFeatureCommand.bt_init, got_bt.payload.cmd.feature_control.command);
    try testing.expectEqual(schema.RpcFeatureOption.bt_deinit_release_memory, got_bt.payload.cmd.feature_control.option);
}

test "scan AP records response, firmware version, and all ctrl_event variants round-trip" {
    // 1) Scan AP records
    var scan_resp: schema.CtrlResp = .{ .wifi_scan_get_ap_records = .{ .resp = 0, .number = 2 } };
    _ = scan_resp.wifi_scan_get_ap_records.ap_records.append(.{
        .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 1, 2, 3, 4, 5, 6 }),
        .ssid = try schema.BoundedBytes(33).fromSlice("AP-One"),
        .primary = 1,
        .rssi = -48,
        .authmode = 3,
        .country = .{ .cc = try schema.BoundedBytes(4).fromSlice("US"), .schan = 1, .nchan = 11, .max_tx_power = 20 },
        .he_ap = .{ .bitmask = 0x3F, .bssid_index = 2 },
    });
    _ = scan_resp.wifi_scan_get_ap_records.ap_records.append(.{
        .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 6, 5, 4, 3, 2, 1 }),
        .ssid = try schema.BoundedBytes(33).fromSlice("AP-Two"),
        .primary = 11,
        .rssi = -79,
        .authmode = 6,
    });
    const scan_msg = schema.RpcMessage.initResp(20, scan_resp);
    const got_scan = try roundTrip(&scan_msg);
    const recs = got_scan.payload.resp.wifi_scan_get_ap_records.ap_records.slice();
    try testing.expectEqual(@as(usize, 2), recs.len);
    try testing.expectEqualSlices(u8, "AP-One", recs[0].ssid.slice());
    try testing.expectEqual(@as(i32, -48), recs[0].rssi);
    try testing.expectEqualSlices(u8, "US", recs[0].country.?.cc.slice());
    try testing.expectEqualSlices(u8, "AP-Two", recs[1].ssid.slice());

    // 2) Coprocessor FW Version
    const fw_msg = schema.RpcMessage.initResp(21, .{
        .get_coprocessor_fw_version = .{
            .resp = 0,
            .major1 = 2,
            .minor1 = 12,
            .patch1 = 11,
            .revision = 1,
            .chip_id = 13,
            .idf_target = try schema.BoundedBytes(16).fromSlice("esp32c6"),
        },
    });
    const got_fw = try roundTrip(&fw_msg);
    try testing.expectEqual(@as(u32, 2), got_fw.payload.resp.get_coprocessor_fw_version.major1);
    try testing.expectEqualSlices(u8, "esp32c6", got_fw.payload.resp.get_coprocessor_fw_version.idf_target.slice());

    // 3) Events
    const events = [_]schema.CtrlEvent{
        .{ .esp_init = .{ .init_data = "boot", .cp_reset_reason = 3 } },
        .{ .heartbeat = .{ .hb_num = 77 } },
        .{ .ap_sta_connected = .{ .resp = 0, .mac = try schema.BoundedBytes(18).fromSlice(&[_]u8{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 }), .aid = 1, .is_mesh_child = false } },
        .{ .ap_sta_disconnected = .{ .resp = 0, .mac = try schema.BoundedBytes(18).fromSlice(&[_]u8{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 }), .aid = 1, .reason = 8 } },
        .{ .wifi_event_no_args = .{ .resp = 0, .event_id = 2 } },
        .{ .sta_scan_done = .{ .resp = 0, .scan_done = .{ .status = 0, .number = 5, .scan_id = 2 } } },
        .{ .sta_connected = .{ .resp = 0, .sta_connected = .{
            .ssid = try schema.BoundedBytes(33).fromSlice("HomeNet"),
            .ssid_len = 7,
            .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01 }),
            .channel = 6,
            .authmode = 3,
            .aid = 2,
        } } },
        .{ .sta_disconnected = .{ .resp = 0, .sta_disconnected = .{
            .ssid = try schema.BoundedBytes(33).fromSlice("HomeNet"),
            .ssid_len = 7,
            .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01 }),
            .reason = 201,
            .rssi = -90,
        } } },
        .{ .dhcp_dns_status = .{
            .iface = 0,
            .net_link_up = 1,
            .dhcp_up = 1,
            .dhcp_ip = try schema.BoundedBytes(16).fromSlice("192.168.1.42"),
            .dhcp_nm = try schema.BoundedBytes(16).fromSlice("255.255.255.0"),
            .dhcp_gw = try schema.BoundedBytes(16).fromSlice("192.168.1.1"),
            .dns_up = 1,
            .dns_ip = try schema.BoundedBytes(16).fromSlice("1.1.1.1"),
            .dns_type = 0,
            .resp = 0,
        } },
        .{ .custom_rpc = .{ .resp = 0, .custom_event_id = 9001, .data = "custom-bytes" } },
    };
    for (events, 30..) |ev, idx| {
        const msg = schema.RpcMessage.initEvent(@intCast(idx), ev);
        const got = try roundTrip(&msg);
        try testing.expectEqual(schema.RpcType.event, got.msg_type);
        try testing.expectEqual(ev.rpcId(), got.msg_id);
        try testing.expectEqual(std.meta.activeTag(ev), std.meta.activeTag(got.payload.event));
    }
}

test "forward compatibility: unknown fields skipped and unknown oneof captured" {
    var buf: [128]u8 = undefined;
    var enc = wire.Encoder.init(&buf);
    try enc.writeUint32(1, @backingInt(schema.RpcType.resp));
    try enc.writeUint32(2, 650); // unmodelled Resp_GpioInputEnable
    try enc.writeUint32(3, 55);
    try enc.writeFixed64(99, 0xCAFEBABE12345678); // unknown top-level field
    try enc.writeBytesAlways(650, &[_]u8{ 0x08, 0x00 });

    const decoded = try decodeRpc(enc.written());
    try testing.expectEqual(@as(u32, 55), decoded.uid);
    try testing.expectEqual(@as(u32, 650), @backingInt(decoded.msg_id));
    try testing.expectEqual(@as(u29, 650), decoded.payload.unknown.field_number);
    try testing.expectEqualSlices(u8, &[_]u8{ 0x08, 0x00 }, decoded.payload.unknown.raw);
}

test "end-to-end Transport loopback: caps, RPC UID match, throttle, HCI, and fragmented RPC" {
    var host = transport.Transport.init();
    var slave = transport.Transport.init();
    var wire_buf: [spi.Frame.bytes]u8 = undefined;

    // 1) Host -> Slave capabilities announcement
    const caps_span = host.prepareCapsInitTx(&wire_buf, .{}) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(usize, spi.Frame.header_bytes + 17), caps_span);
    switch (slave.processRxFrame(&wire_buf)) {
        .priv_init => |pi| {
            try testing.expect(!pi.had_ra8fw276_quirk);
            try testing.expectEqual(@as(?u8, spi.PrivInit.chip_esp32c6), pi.caps.chip_id);
        },
        else => return error.TestUnexpectedResult,
    }

    // 2) Host -> Slave RPC request with armed PendingRpc
    const uid = host.allocateUid();
    const req = schema.RpcMessage.initCmd(uid, .{ .get_mac_address = .{ .mode = 0 } });
    _ = try host.prepareRpcTx(&wire_buf, &req, true);
    try testing.expect(host.pending.armed);

    const slave_rx = slave.processRxFrame(&wire_buf);
    try testing.expectEqual(schema.RpcId.req_get_mac_address, slave_rx.rpc.message.msg_id);

    // 3) Unsolicited event does NOT disarm pending RPC
    const ev = schema.RpcMessage.initEvent(0, .{ .heartbeat = .{ .hb_num = 1 } });
    _ = try slave.prepareRpcTx(&wire_buf, &ev, false);
    const host_ev = host.processRxFrame(&wire_buf);
    try testing.expectEqual(spi.SerialTlv.Endpoint.evt, host_ev.rpc.endpoint);
    try testing.expect(!host_ev.rpc.matched_pending);
    try testing.expect(host.pending.armed);

    // 4) Matching response disarms pending RPC
    const resp = schema.RpcMessage.initResp(uid, .{
        .get_mac_address = .{
            .mac = try schema.BoundedBytes(18).fromSlice(&[_]u8{ 0x24, 0xEC, 0x4A, 0x01, 0x02, 0x03 }),
            .resp = 0,
        },
    });
    _ = try slave.prepareRpcTx(&wire_buf, &resp, false);
    const host_resp = host.processRxFrame(&wire_buf);
    try testing.expect(host_resp.rpc.matched_pending);
    try testing.expect(!host.pending.armed);
    try testing.expectEqualSlices(
        u8,
        &[_]u8{ 0x24, 0xEC, 0x4A, 0x01, 0x02, 0x03 },
        host_resp.rpc.message.payload.resp.get_mac_address.mac.slice(),
    );

    // 5) Throttle flow-control ON/OFF blocks Ethernet TX
    var eth_pkt = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x08, 0x06 };
    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .sta, .throttle_cmd = .on }, &eth_pkt));
    _ = host.processRxFrame(&wire_buf);
    try testing.expect(host.wifi_tx_throttled);
    try testing.expect(host.prepareEthTx(&wire_buf, .sta, 0, &eth_pkt, true) == null);

    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .sta, .throttle_cmd = .off }, &eth_pkt));
    _ = host.processRxFrame(&wire_buf);
    try testing.expect(!host.wifi_tx_throttled);
    try testing.expect(host.prepareEthTx(&wire_buf, .sta, 0, &eth_pkt, true) != null);

    // 6) HCI H4 packet preserves pkt_type
    const hci_cmd = [_]u8{ 0x03, 0x0C, 0x00 }; // HCI_Reset
    _ = host.prepareHciTx(&wire_buf, 0x01, &hci_cmd) orelse return error.TestUnexpectedResult;
    const hci_rx = slave.processRxFrame(&wire_buf).hci;
    try testing.expectEqual(@as(u8, 0x01), hci_rx.pkt_type);
    try testing.expectEqualSlices(u8, &hci_cmd, hci_rx.data);

    // 7) Fragmented SPI RPC across 2 fragments
    const big_custom = schema.RpcMessage.initCmd(99, .{
        .custom_rpc = .{ .custom_msg_id = 7, .data = "0123456789abcdef0123456789abcdef" },
    });
    var proto_buf: [128]u8 = undefined;
    var tlv_buf: [160]u8 = undefined;
    const proto_bytes = try encodeRpc(&big_custom, &proto_buf);
    const tlv_bytes = spi.SerialTlv.encode(&tlv_buf, .rsp, proto_bytes) orelse return error.TestUnexpectedResult;
    const split = tlv_bytes.len / 2;

    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .serial, .flags = spi.Flags.more_fragment }, tlv_bytes[0..split]));
    try testing.expectEqual(transport.RxEvent.fragment_pending, slave.processRxFrame(&wire_buf));
    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .serial, .flags = spi.Flags.none }, tlv_bytes[split..]));
    const reasm_rpc = slave.processRxFrame(&wire_buf).rpc;
    try testing.expectEqual(@as(u32, 99), reasm_rpc.message.uid);
    try testing.expectEqualSlices(u8, "0123456789abcdef0123456789abcdef", reasm_rpc.message.payload.cmd.custom_rpc.data);
}

test "remaining ctrl_cmd and ctrl_resp variants, scan record truncation, and SPI frame RPC errors" {
    // 1) Remaining parameterized CtrlCmds
    const extra_cmds = [_]schema.CtrlCmd{
        .{ .set_mac_address = .{ .mac = try schema.BoundedBytes(18).fromSlice(&[_]u8{ 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC }), .mode = 0 } },
        .{ .wifi_set_ps = .{ .ps_type = 1 } },
        .{ .ota_write = .{ .ota_data = "ota-chunk-payload-bytes" } },
        .{ .wifi_set_max_tx_power = .{ .power = 60 } },
        .{ .config_heartbeat = .{ .enable = true, .duration = 20 } },
        .{ .wifi_get_config = .{ .iface = 1 } },
        .{ .wifi_scan_start = .{
            .config = .{
                .ssid = try schema.BoundedBytes(33).fromSlice("ScanTarget"),
                .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF }),
                .channel = 6,
                .show_hidden = true,
                .scan_type = 1,
                .scan_time = .{ .active = .{ .min = 50, .max = 120 }, .passive = 300 },
                .home_chan_dwell_time = 30,
                .channel_bitmap = .{ .ghz_2_channels = 0x3FFF, .ghz_5_channels = 0 },
            },
            .block = true,
            .config_set = 1,
        } },
        .{ .wifi_scan_get_ap_records = .{ .number = 8 } },
        .{ .wifi_set_channel = .{ .primary = 6, .second = 1 } },
        .{ .wifi_set_country = .{ .country = .{ .cc = try schema.BoundedBytes(4).fromSlice("JP"), .schan = 1, .nchan = 14, .max_tx_power = 20, .policy = 1 } } },
        .{ .custom_rpc = .{ .custom_msg_id = 42, .data = "req-data" } },
    };
    for (extra_cmds, 200..) |cmd, idx| {
        const msg = schema.RpcMessage.initCmd(@intCast(idx), cmd);
        const got = try roundTrip(&msg);
        try testing.expectEqual(msg.msg_id, got.msg_id);
        try testing.expectEqual(std.meta.activeTag(cmd), std.meta.activeTag(got.payload.cmd));
    }

    // 2) Remaining parameterized CtrlResps
    const ap_rec: schema.WifiApRecord = .{
        .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 }),
        .ssid = try schema.BoundedBytes(33).fromSlice("AssocAP"),
        .primary = 11,
        .rssi = -52,
        .authmode = 3,
        .bandwidth = 2,
    };
    const extra_resps = [_]schema.CtrlResp{
        .{ .get_wifi_mode = .{ .mode = 1, .resp = 0 } },
        .{ .wifi_get_ps = .{ .resp = 0, .ps_type = 2 } },
        .{ .wifi_get_max_tx_power = .{ .power = 78, .resp = 0 } },
        .{ .wifi_scan_get_ap_num = .{ .resp = 0, .number = 12 } },
        .{ .wifi_sta_get_ap_info = .{ .resp = 0, .ap_record = ap_rec } },
        .{ .wifi_get_channel = .{ .resp = 0, .primary = 6, .second = 2 } },
        .{ .wifi_get_country = .{ .resp = 0, .country = .{ .cc = try schema.BoundedBytes(4).fromSlice("US"), .schan = 1, .nchan = 11, .max_tx_power = 20 } } },
        .{ .wifi_scan_get_ap_record = .{ .resp = 0, .ap_record = ap_rec } },
        .{ .feature_control = .{ .resp = 0, .feature = .bluetooth, .command = .bt_enable, .option = .none } },
        .{ .custom_rpc = .{ .resp = 0, .custom_msg_id = 42, .data = "resp-data" } },
    };
    for (extra_resps, 300..) |resp, idx| {
        const msg = schema.RpcMessage.initResp(@intCast(idx), resp);
        const got = try roundTrip(&msg);
        try testing.expectEqual(msg.msg_id, got.msg_id);
        try testing.expectEqual(std.meta.activeTag(resp), std.meta.activeTag(got.payload.resp));
    }

    // 3) BoundedList truncation when > max_scan_ap_records (20 records -> 16 stored, 4 truncated)
    {
        var raw_buf: [1024]u8 = undefined;
        var enc = wire.Encoder.init(&raw_buf);
        try enc.writeUint32(1, @backingInt(schema.RpcType.resp));
        try enc.writeUint32(2, @backingInt(schema.RpcId.resp_wifi_scan_get_ap_records));
        try enc.writeUint32(3, 500);
        // Build inner Resp_WifiScanGetApRecords with 20 repeated ap_records
        var inner_buf: [768]u8 = undefined;
        var inner = wire.Encoder.init(&inner_buf);
        try inner.writeInt32(2, 20);
        for (0..20) |i| {
            const rec: schema.WifiApRecord = .{ .primary = @intCast((i % 13) + 1), .rssi = -50 - @as(i32, @intCast(i)) };
            try inner.writeSubmessage(3, &rec, sub.encodeWifiApRecord);
        }
        try enc.writeBytesAlways(545, inner.written());

        const decoded = try decodeRpc(enc.written());
        const scan_list = decoded.payload.resp.wifi_scan_get_ap_records.ap_records;
        try testing.expectEqual(schema.max_scan_ap_records, scan_list.len);
        try testing.expectEqual(@as(u32, 4), scan_list.truncated_count);
    }

    // 4) Direct encodeRpcSpiFrame / decodeRpcSpiFrame round-trip + error paths
    {
        var spi_buf: [spi.Frame.bytes]u8 = undefined;
        const msg = schema.RpcMessage.initCmd(77, .wifi_connect);
        const span = try encodeRpcSpiFrame(&msg, &spi_buf, 5, spi.Flags.none);
        try testing.expect(span > spi.Frame.header_bytes + spi.SerialTlv.overhead);

        const decoded = try decodeRpcSpiFrame(&spi_buf);
        try testing.expectEqual(@as(u32, 77), decoded.uid);
        try testing.expectEqual(schema.RpcId.req_wifi_connect, decoded.msg_id);

        // Corrupt checksum -> BadChecksum
        spi_buf[spi.Frame.header_bytes] ^= 0xFF;
        try testing.expectError(error.BadChecksum, decodeRpcSpiFrame(&spi_buf));

        // Idle filler -> InvalidSpiFrame
        spi.writeFiller(&spi_buf);
        try testing.expectError(error.InvalidSpiFrame, decodeRpcSpiFrame(&spi_buf));

        // Non-serial interface -> NotSerialInterface
        try testing.expect(spi.packFrame(&spi_buf, .{ .if_type = .sta }, "eth-frame"));
        try testing.expectError(error.NotSerialInterface, decodeRpcSpiFrame(&spi_buf));

        // Bad TLV envelope on serial interface -> InvalidTlvEnvelope
        try testing.expect(spi.packFrame(&spi_buf, .{ .if_type = .serial }, "not-a-tlv-envelope"));
        try testing.expectError(error.InvalidTlvEnvelope, decodeRpcSpiFrame(&spi_buf));

        // Too small TX buffer -> FrameTooSmall
        var tiny: [16]u8 = undefined;
        try testing.expectError(error.FrameTooSmall, encodeRpcSpiFrame(&msg, &tiny, 0, 0));
    }
}
