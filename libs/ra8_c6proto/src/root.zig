//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party freestanding Zig 0.17.0 ESP-Hosted SPI transport framing and
//! fixed-schema RPC protobuf3 codec (`ra8_c6proto`, RA8FW-1613).

pub const spi_frame = @import("spi_frame.zig");
pub const wire = @import("wire.zig");
pub const schema = @import("schema.zig");
pub const codec_sub = @import("codec_sub.zig");
pub const codec_resp = @import("codec_resp.zig");
pub const codec_event = @import("codec_event.zig");
pub const codec_rpc = @import("codec_rpc.zig");
pub const transport = @import("transport.zig");
pub const rpc_types = @import("rpc_types.zig");

// Top-level convenience re-exports
pub const Frame = spi_frame.Frame;
pub const Header = spi_frame.Header;
pub const IfType = spi_frame.IfType;
pub const Flags = spi_frame.Flags;
pub const ThrottleCmd = spi_frame.ThrottleCmd;
pub const SerialTlv = spi_frame.SerialTlv;
pub const PrivInit = spi_frame.PrivInit;
pub const Reassembler = spi_frame.Reassembler;

pub const WireError = wire.Error;
pub const WireType = wire.WireType;
pub const Encoder = wire.Encoder;
pub const Decoder = wire.Decoder;

pub const BoundedBytes = schema.BoundedBytes;
pub const BoundedList = schema.BoundedList;
pub const RpcType = schema.RpcType;
pub const RpcId = schema.RpcId;
pub const RpcFeature = schema.RpcFeature;
pub const RpcFeatureCommand = schema.RpcFeatureCommand;
pub const RpcFeatureOption = schema.RpcFeatureOption;
pub const RpcMessage = schema.RpcMessage;
pub const RpcPayload = schema.RpcPayload;
pub const CtrlCmd = schema.CtrlCmd;
pub const CtrlResp = schema.CtrlResp;
pub const CtrlEvent = schema.CtrlEvent;

pub const encodeRpc = codec_rpc.encodeRpc;
pub const encodedRpcSize = codec_rpc.encodedRpcSize;
pub const decodeRpc = codec_rpc.decodeRpc;
pub const encodeRpcSpiFrame = codec_rpc.encodeRpcSpiFrame;
pub const decodeRpcSpiFrame = codec_rpc.decodeRpcSpiFrame;

pub const Transport = transport.Transport;
pub const RxEvent = transport.RxEvent;
pub const PendingRpc = transport.PendingRpc;

comptime {
    _ = spi_frame;
    _ = wire;
    _ = schema;
    _ = codec_sub;
    _ = codec_rpc;
    _ = transport;
}

// --- tests ---

test {
    _ = spi_frame;
    _ = wire;
    _ = codec_rpc;
}
