//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-schema Protobuf3 encoders and decoders for ESP-Hosted `ctrl_resp`
//! (`Resp_*`) response payloads.

const wire = @import("wire.zig");
const schema = @import("schema.zig");
const sub = @import("codec_sub.zig");

const Encoder = wire.Encoder;
const Decoder = wire.Decoder;
const Error = wire.Error;

pub fn encodeStatusOnly(enc: *Encoder, v: *const schema.StatusOnly) Error!void {
    try enc.writeInt32(1, v.resp);
}

pub fn decodeStatusOnly(dec: *Decoder) Error!schema.StatusOnly {
    var out: schema.StatusOnly = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeTwoInt32(enc: *Encoder, pair: [2]i32) Error!void {
    try enc.writeInt32(1, pair[0]);
    try enc.writeInt32(2, pair[1]);
}

pub fn decodeTwoInt32(dec: *Decoder) Error![2]i32 {
    var out: [2]i32 = .{ 0, 0 };
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out[0] = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out[1] = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeGetMac(enc: *Encoder, v: anytype) Error!void {
    try enc.writeBytes(1, v.mac.slice());
    try enc.writeInt32(2, v.resp);
}

fn decodeGetMac(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "get_mac_address") {
    var out: @FieldType(schema.CtrlResp, "get_mac_address") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.mac.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeWifiGetConfig(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeInt32(2, v.iface);
    if (v.cfg) |*cfg| try enc.writeSubmessage(3, cfg, sub.encodeWifiConfig);
}

fn decodeWifiGetConfig(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "wifi_get_config") {
    var out: @FieldType(schema.CtrlResp, "wifi_get_config") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.iface = try dec.readInt32();
            },
            3 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.cfg = try sub.decodeWifiConfig(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeScanRecords(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeInt32(2, v.number);
    for (v.ap_records.slice()) |*rec| {
        try enc.writeSubmessage(3, rec, sub.encodeWifiApRecord);
    }
}

fn decodeScanRecords(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "wifi_scan_get_ap_records") {
    var out: @FieldType(schema.CtrlResp, "wifi_scan_get_ap_records") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.number = try dec.readInt32();
            },
            3 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                const rec = try sub.decodeWifiApRecord(&s);
                _ = out.ap_records.append(rec);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeApRecord(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    if (v.ap_record) |*rec| try enc.writeSubmessage(2, rec, sub.encodeWifiApRecord);
}

fn decodeApRecord(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "wifi_sta_get_ap_info") {
    var out: @FieldType(schema.CtrlResp, "wifi_sta_get_ap_info") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.ap_record = try sub.decodeWifiApRecord(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeGetChannel(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeInt32(2, v.primary);
    try enc.writeInt32(3, v.second);
}

fn decodeGetChannel(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "wifi_get_channel") {
    var out: @FieldType(schema.CtrlResp, "wifi_get_channel") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.primary = try dec.readInt32();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.second = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeGetCountry(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    if (v.country) |*co| try enc.writeSubmessage(2, co, sub.encodeWifiCountry);
}

fn decodeGetCountry(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "wifi_get_country") {
    var out: @FieldType(schema.CtrlResp, "wifi_get_country") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.country = try sub.decodeWifiCountry(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeFwVersion(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeUint32(2, v.major1);
    try enc.writeUint32(3, v.minor1);
    try enc.writeUint32(4, v.patch1);
    try enc.writeInt32(5, v.revision);
    try enc.writeInt32(6, v.prerelease);
    try enc.writeInt32(7, v.build);
    try enc.writeUint32(8, v.chip_id);
    try enc.writeBytes(9, v.idf_target.slice());
}

fn decodeFwVersion(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "get_coprocessor_fw_version") {
    var out: @FieldType(schema.CtrlResp, "get_coprocessor_fw_version") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.major1 = try dec.readUint32();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.minor1 = try dec.readUint32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.patch1 = try dec.readUint32();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.revision = try dec.readInt32();
            },
            6 => {
                try Decoder.expectWireType(tag, .varint);
                out.prerelease = try dec.readInt32();
            },
            7 => {
                try Decoder.expectWireType(tag, .varint);
                out.build = try dec.readInt32();
            },
            8 => {
                try Decoder.expectWireType(tag, .varint);
                out.chip_id = try dec.readUint32();
            },
            9 => {
                try Decoder.expectWireType(tag, .len);
                try out.idf_target.copyFrom(try dec.readBytes());
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeFeatureControl(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeUint32(2, @backingInt(v.feature));
    try enc.writeUint32(3, @backingInt(v.command));
    try enc.writeUint32(4, @backingInt(v.option));
}

fn decodeFeatureControl(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "feature_control") {
    var out: @FieldType(schema.CtrlResp, "feature_control") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.feature = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.command = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.option = @fromBackingInt(@intCast(try dec.readUint32()));
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeCustomRpc(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeUint32(2, v.custom_msg_id);
    try enc.writeBytes(3, v.data);
}

fn decodeCustomRpc(dec: *Decoder) Error!@FieldType(schema.CtrlResp, "custom_rpc") {
    var out: @FieldType(schema.CtrlResp, "custom_rpc") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.custom_msg_id = try dec.readUint32();
            },
            3 => {
                try Decoder.expectWireType(tag, .len);
                out.data = try dec.readBytes();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encode(enc: *Encoder, resp: *const schema.CtrlResp) Error!void {
    switch (resp.*) {
        .get_mac_address => |*v| try enc.writeSubmessage(513, v, encodeGetMac),
        .set_mac_address => |*v| try enc.writeSubmessage(514, v, encodeStatusOnly),
        .get_wifi_mode => |v| try enc.writeSubmessage(515, .{ v.mode, v.resp }, encodeTwoInt32),
        .set_wifi_mode => |*v| try enc.writeSubmessage(516, v, encodeStatusOnly),
        .ota_activate => |*v| try enc.writeSubmessage(522, v, encodeStatusOnly),
        .wifi_set_ps => |*v| try enc.writeSubmessage(526, v, encodeStatusOnly),
        .wifi_get_ps => |v| try enc.writeSubmessage(527, .{ v.resp, v.ps_type }, encodeTwoInt32),
        .ota_begin => |*v| try enc.writeSubmessage(528, v, encodeStatusOnly),
        .ota_write => |*v| try enc.writeSubmessage(529, v, encodeStatusOnly),
        .ota_end => |*v| try enc.writeSubmessage(530, v, encodeStatusOnly),
        .wifi_set_max_tx_power => |*v| try enc.writeSubmessage(531, v, encodeStatusOnly),
        .wifi_get_max_tx_power => |v| try enc.writeSubmessage(532, .{ v.power, v.resp }, encodeTwoInt32),
        .config_heartbeat => |*v| try enc.writeSubmessage(533, v, encodeStatusOnly),
        .wifi_init => |*v| try enc.writeSubmessage(534, v, encodeStatusOnly),
        .wifi_deinit => |*v| try enc.writeSubmessage(535, v, encodeStatusOnly),
        .wifi_start => |*v| try enc.writeSubmessage(536, v, encodeStatusOnly),
        .wifi_stop => |*v| try enc.writeSubmessage(537, v, encodeStatusOnly),
        .wifi_connect => |*v| try enc.writeSubmessage(538, v, encodeStatusOnly),
        .wifi_disconnect => |*v| try enc.writeSubmessage(539, v, encodeStatusOnly),
        .wifi_set_config => |*v| try enc.writeSubmessage(540, v, encodeStatusOnly),
        .wifi_get_config => |*v| try enc.writeSubmessage(541, v, encodeWifiGetConfig),
        .wifi_scan_start => |*v| try enc.writeSubmessage(542, v, encodeStatusOnly),
        .wifi_scan_stop => |*v| try enc.writeSubmessage(543, v, encodeStatusOnly),
        .wifi_scan_get_ap_num => |v| try enc.writeSubmessage(544, .{ v.resp, v.number }, encodeTwoInt32),
        .wifi_scan_get_ap_records => |*v| try enc.writeSubmessage(545, v, encodeScanRecords),
        .wifi_clear_ap_list => |*v| try enc.writeSubmessage(546, v, encodeStatusOnly),
        .wifi_sta_get_ap_info => |*v| try enc.writeSubmessage(550, v, encodeApRecord),
        .wifi_set_channel => |*v| try enc.writeSubmessage(557, v, encodeStatusOnly),
        .wifi_get_channel => |*v| try enc.writeSubmessage(558, v, encodeGetChannel),
        .wifi_set_country => |*v| try enc.writeSubmessage(559, v, encodeStatusOnly),
        .wifi_get_country => |*v| try enc.writeSubmessage(560, v, encodeGetCountry),
        .wifi_sta_get_rssi => |v| try enc.writeSubmessage(597, .{ v.resp, v.rssi }, encodeTwoInt32),
        .get_coprocessor_fw_version => |*v| try enc.writeSubmessage(606, v, encodeFwVersion),
        .wifi_scan_get_ap_record => |*v| try enc.writeSubmessage(607, v, encodeApRecord),
        .feature_control => |*v| try enc.writeSubmessage(643, v, encodeFeatureControl),
        .custom_rpc => |*v| try enc.writeSubmessage(644, v, encodeCustomRpc),
    }
}

pub fn decode(field: u29, s: *Decoder) Error!?schema.CtrlResp {
    return switch (field) {
        513 => .{ .get_mac_address = try decodeGetMac(s) },
        514 => .{ .set_mac_address = try decodeStatusOnly(s) },
        515 => blk: {
            const p = try decodeTwoInt32(s);
            break :blk .{ .get_wifi_mode = .{ .mode = p[0], .resp = p[1] } };
        },
        516 => .{ .set_wifi_mode = try decodeStatusOnly(s) },
        522 => .{ .ota_activate = try decodeStatusOnly(s) },
        526 => .{ .wifi_set_ps = try decodeStatusOnly(s) },
        527 => blk: {
            const p = try decodeTwoInt32(s);
            break :blk .{ .wifi_get_ps = .{ .resp = p[0], .ps_type = p[1] } };
        },
        528 => .{ .ota_begin = try decodeStatusOnly(s) },
        529 => .{ .ota_write = try decodeStatusOnly(s) },
        530 => .{ .ota_end = try decodeStatusOnly(s) },
        531 => .{ .wifi_set_max_tx_power = try decodeStatusOnly(s) },
        532 => blk: {
            const p = try decodeTwoInt32(s);
            break :blk .{ .wifi_get_max_tx_power = .{ .power = p[0], .resp = p[1] } };
        },
        533 => .{ .config_heartbeat = try decodeStatusOnly(s) },
        534 => .{ .wifi_init = try decodeStatusOnly(s) },
        535 => .{ .wifi_deinit = try decodeStatusOnly(s) },
        536 => .{ .wifi_start = try decodeStatusOnly(s) },
        537 => .{ .wifi_stop = try decodeStatusOnly(s) },
        538 => .{ .wifi_connect = try decodeStatusOnly(s) },
        539 => .{ .wifi_disconnect = try decodeStatusOnly(s) },
        540 => .{ .wifi_set_config = try decodeStatusOnly(s) },
        541 => .{ .wifi_get_config = try decodeWifiGetConfig(s) },
        542 => .{ .wifi_scan_start = try decodeStatusOnly(s) },
        543 => .{ .wifi_scan_stop = try decodeStatusOnly(s) },
        544 => blk: {
            const p = try decodeTwoInt32(s);
            break :blk .{ .wifi_scan_get_ap_num = .{ .resp = p[0], .number = p[1] } };
        },
        545 => .{ .wifi_scan_get_ap_records = try decodeScanRecords(s) },
        546 => .{ .wifi_clear_ap_list = try decodeStatusOnly(s) },
        550 => .{ .wifi_sta_get_ap_info = try decodeApRecord(s) },
        557 => .{ .wifi_set_channel = try decodeStatusOnly(s) },
        558 => .{ .wifi_get_channel = try decodeGetChannel(s) },
        559 => .{ .wifi_set_country = try decodeStatusOnly(s) },
        560 => .{ .wifi_get_country = try decodeGetCountry(s) },
        597 => blk: {
            const p = try decodeTwoInt32(s);
            break :blk .{ .wifi_sta_get_rssi = .{ .resp = p[0], .rssi = p[1] } };
        },
        606 => .{ .get_coprocessor_fw_version = try decodeFwVersion(s) },
        607 => blk: {
            const r = try decodeApRecord(s);
            break :blk .{ .wifi_scan_get_ap_record = .{ .resp = r.resp, .ap_record = r.ap_record } };
        },
        643 => .{ .feature_control = try decodeFeatureControl(s) },
        644 => .{ .custom_rpc = try decodeCustomRpc(s) },
        else => null,
    };
}
