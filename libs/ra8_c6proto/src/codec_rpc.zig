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
