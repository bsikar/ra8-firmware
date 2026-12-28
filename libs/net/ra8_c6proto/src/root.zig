//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party freestanding Zig 0.17.0 ESP-Hosted SPI transport framing and
//! fixed-schema RPC protobuf3 codec (`ra8_c6proto`, RA8FW-1613).
//! Pure-Zig codec modules live in portable `fw_c6link` (`c6proto` module)
//! and are re-exported here alongside RA8-specific `rpc_types`.

pub const c6proto = @import("c6proto");
pub const spi_frame = c6proto.spi_frame;
pub const wire = c6proto.wire;
pub const schema = c6proto.schema;
pub const codec_sub = c6proto.codec_sub;
pub const codec_resp = c6proto.codec_resp;
pub const codec_event = c6proto.codec_event;
pub const codec_rpc = c6proto.codec_rpc;
pub const transport = c6proto.transport;
pub const rpc_types = @import("rpc_types");
pub const tx_types = @import("tx_types");
pub const esp_port = @import("esp_hosted_root.zig");

// Top-level convenience re-exports
pub const Frame = c6proto.Frame;
pub const Header = c6proto.Header;
pub const IfType = c6proto.IfType;
pub const Flags = c6proto.Flags;
pub const ThrottleCmd = c6proto.ThrottleCmd;
pub const SerialTlv = c6proto.SerialTlv;
pub const PrivInit = c6proto.PrivInit;
pub const Reassembler = c6proto.Reassembler;

pub const WireError = c6proto.WireError;
pub const WireType = c6proto.WireType;
pub const Encoder = c6proto.Encoder;
pub const Decoder = c6proto.Decoder;

pub const BoundedBytes = c6proto.BoundedBytes;
pub const BoundedList = c6proto.BoundedList;
pub const RpcType = c6proto.RpcType;
pub const RpcId = c6proto.RpcId;
pub const RpcFeature = c6proto.RpcFeature;
pub const RpcFeatureCommand = c6proto.RpcFeatureCommand;
pub const RpcFeatureOption = c6proto.RpcFeatureOption;
pub const RpcMessage = c6proto.RpcMessage;
pub const RpcPayload = c6proto.RpcPayload;
pub const CtrlCmd = c6proto.CtrlCmd;
pub const CtrlResp = c6proto.CtrlResp;
pub const CtrlEvent = c6proto.CtrlEvent;

pub const encodeRpc = c6proto.encodeRpc;
pub const encodedRpcSize = c6proto.encodedRpcSize;
pub const decodeRpc = c6proto.decodeRpc;
pub const encodeRpcSpiFrame = c6proto.encodeRpcSpiFrame;
pub const decodeRpcSpiFrame = c6proto.decodeRpcSpiFrame;

pub const Transport = c6proto.Transport;
pub const RxEvent = c6proto.RxEvent;
pub const PendingRpc = c6proto.PendingRpc;

comptime {
    _ = c6proto;
}

test {
    _ = c6proto;
}
