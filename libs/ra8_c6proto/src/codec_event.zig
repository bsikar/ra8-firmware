//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-schema Protobuf3 encoders and decoders for ESP-Hosted `ctrl_event`
//! (`Event_*`) notification payloads.

const wire = @import("wire.zig");
const schema = @import("schema.zig");
const sub = @import("codec_sub.zig");
const codec_resp = @import("codec_resp.zig");

const Encoder = wire.Encoder;
const Decoder = wire.Decoder;
const Error = wire.Error;

fn encodeSingleInt32(enc: *Encoder, val: i32) Error!void {
    try enc.writeInt32(1, val);
}

fn decodeSingleInt32(dec: *Decoder) Error!i32 {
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

fn encodeEspInit(enc: *Encoder, v: anytype) Error!void {
    try enc.writeBytes(1, v.init_data);
    try enc.writeUint32(2, v.cp_reset_reason);
}

fn decodeEspInit(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "esp_init") {
    var out: @FieldType(schema.CtrlEvent, "esp_init") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                out.init_data = try dec.readBytes();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.cp_reset_reason = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeApStaConnected(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeBytes(2, v.mac.slice());
    try enc.writeUint32(3, v.aid);
    try enc.writeBool(4, v.is_mesh_child);
}

fn decodeApStaConnected(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "ap_sta_connected") {
    var out: @FieldType(schema.CtrlEvent, "ap_sta_connected") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                try out.mac.copyFrom(try dec.readBytes());
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.aid = try dec.readUint32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.is_mesh_child = try dec.readBool();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeApStaDisconnected(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeBytes(2, v.mac.slice());
    try enc.writeUint32(3, v.aid);
    try enc.writeBool(4, v.is_mesh_child);
    try enc.writeUint32(5, v.reason);
}

fn decodeApStaDisconnected(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "ap_sta_disconnected") {
    var out: @FieldType(schema.CtrlEvent, "ap_sta_disconnected") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                try out.mac.copyFrom(try dec.readBytes());
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.aid = try dec.readUint32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.is_mesh_child = try dec.readBool();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.reason = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeScanDone(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    if (v.scan_done) |*sd| try enc.writeSubmessage(2, sd, sub.encodeEventStaScanDone);
}

fn decodeScanDone(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "sta_scan_done") {
    var out: @FieldType(schema.CtrlEvent, "sta_scan_done") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.scan_done = try sub.decodeEventStaScanDone(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeStaConn(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    if (v.sta_connected) |*sc| try enc.writeSubmessage(2, sc, sub.encodeEventStaConnected);
}

fn decodeStaConn(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "sta_connected") {
    var out: @FieldType(schema.CtrlEvent, "sta_connected") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.sta_connected = try sub.decodeEventStaConnected(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeStaDisc(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    if (v.sta_disconnected) |*sd| try enc.writeSubmessage(2, sd, sub.encodeEventStaDisconnected);
}

fn decodeStaDisc(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "sta_disconnected") {
    var out: @FieldType(schema.CtrlEvent, "sta_disconnected") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                var s = try dec.subDecoder();
                out.sta_disconnected = try sub.decodeEventStaDisconnected(&s);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeDhcpDns(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.iface);
    try enc.writeInt32(2, v.net_link_up);
    try enc.writeInt32(3, v.dhcp_up);
    try enc.writeBytes(4, v.dhcp_ip.slice());
    try enc.writeBytes(5, v.dhcp_nm.slice());
    try enc.writeBytes(6, v.dhcp_gw.slice());
    try enc.writeInt32(7, v.dns_up);
    try enc.writeBytes(8, v.dns_ip.slice());
    try enc.writeInt32(9, v.dns_type);
    try enc.writeInt32(10, v.resp);
}

fn decodeDhcpDns(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "dhcp_dns_status") {
    var out: @FieldType(schema.CtrlEvent, "dhcp_dns_status") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.iface = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.net_link_up = try dec.readInt32();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.dhcp_up = try dec.readInt32();
            },
            4 => {
                try Decoder.expectWireType(tag, .len);
                try out.dhcp_ip.copyFrom(try dec.readBytes());
            },
            5 => {
                try Decoder.expectWireType(tag, .len);
                try out.dhcp_nm.copyFrom(try dec.readBytes());
            },
            6 => {
                try Decoder.expectWireType(tag, .len);
                try out.dhcp_gw.copyFrom(try dec.readBytes());
            },
            7 => {
                try Decoder.expectWireType(tag, .varint);
                out.dns_up = try dec.readInt32();
            },
            8 => {
                try Decoder.expectWireType(tag, .len);
                try out.dns_ip.copyFrom(try dec.readBytes());
            },
            9 => {
                try Decoder.expectWireType(tag, .varint);
                out.dns_type = try dec.readInt32();
            },
            10 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

fn encodeCustomRpc(enc: *Encoder, v: anytype) Error!void {
    try enc.writeInt32(1, v.resp);
    try enc.writeUint32(2, v.custom_event_id);
    try enc.writeBytes(3, v.data);
}

fn decodeCustomRpc(dec: *Decoder) Error!@FieldType(schema.CtrlEvent, "custom_rpc") {
    var out: @FieldType(schema.CtrlEvent, "custom_rpc") = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.resp = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.custom_event_id = try dec.readUint32();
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

pub fn encode(enc: *Encoder, ev: *const schema.CtrlEvent) Error!void {
    switch (ev.*) {
        .esp_init => |*v| try enc.writeSubmessage(769, v, encodeEspInit),
        .heartbeat => |v| try enc.writeSubmessage(770, v.hb_num, encodeSingleInt32),
        .ap_sta_connected => |*v| try enc.writeSubmessage(771, v, encodeApStaConnected),
        .ap_sta_disconnected => |*v| try enc.writeSubmessage(772, v, encodeApStaDisconnected),
        .wifi_event_no_args => |v| try enc.writeSubmessage(773, .{ v.resp, v.event_id }, codec_resp.encodeTwoInt32),
        .sta_scan_done => |*v| try enc.writeSubmessage(774, v, encodeScanDone),
        .sta_connected => |*v| try enc.writeSubmessage(775, v, encodeStaConn),
        .sta_disconnected => |*v| try enc.writeSubmessage(776, v, encodeStaDisc),
        .dhcp_dns_status => |*v| try enc.writeSubmessage(777, v, encodeDhcpDns),
        .custom_rpc => |*v| try enc.writeSubmessage(788, v, encodeCustomRpc),
    }
}

pub fn decode(field: u29, s: *Decoder) Error!?schema.CtrlEvent {
    return switch (field) {
        769 => .{ .esp_init = try decodeEspInit(s) },
        770 => .{ .heartbeat = .{ .hb_num = try decodeSingleInt32(s) } },
        771 => .{ .ap_sta_connected = try decodeApStaConnected(s) },
        772 => .{ .ap_sta_disconnected = try decodeApStaDisconnected(s) },
        773 => blk: {
            const p = try codec_resp.decodeTwoInt32(s);
            break :blk .{ .wifi_event_no_args = .{ .resp = p[0], .event_id = p[1] } };
        },
        774 => .{ .sta_scan_done = try decodeScanDone(s) },
        775 => .{ .sta_connected = try decodeStaConn(s) },
        776 => .{ .sta_disconnected = try decodeStaDisc(s) },
        777 => .{ .dhcp_dns_status = try decodeDhcpDns(s) },
        788 => .{ .custom_rpc = try decodeCustomRpc(s) },
        else => null,
    };
}
