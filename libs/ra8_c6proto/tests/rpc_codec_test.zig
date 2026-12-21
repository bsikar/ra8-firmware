//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native `ra8_c6proto` RPC encode/decode round-trip and malformed-input
//! regression tests (replacing retired `rpc_compat.zig` inline tests).

const std = @import("std");
const proto = @import("ra8_c6proto");
const schema = proto.schema;
const codec_rpc = proto.codec_rpc;

test "native codec_rpc get_coprocessor_fw_version round-trip" {
    const req = schema.RpcMessage.initCmd(42, .{ .get_coprocessor_fw_version = {} });
    const sz = try codec_rpc.encodedRpcSize(&req);
    try std.testing.expect(sz > 0);

    var wire_buf: [128]u8 = undefined;
    const encoded = try codec_rpc.encodeRpc(&req, &wire_buf);
    try std.testing.expectEqual(sz, encoded.len);

    const decoded = try codec_rpc.decodeRpc(encoded);
    try std.testing.expectEqual(schema.RpcType.req, decoded.msg_type);
    try std.testing.expectEqual(schema.RpcId.req_get_coprocessor_fw_version, decoded.msg_id);
    try std.testing.expectEqual(@as(u32, 42), decoded.uid);
}

test "native codec_rpc malformed varint and empty payload regressions" {
    // Truncated 5-byte varint tag must fail cleanly instead of UB/panic.
    const k_tag5_cont = [_]u8{ 0x88, 0x80, 0x80, 0x80, 0xC0 };
    try std.testing.expectError(error.UnexpectedEof, codec_rpc.decodeRpc(&k_tag5_cont));

    // Oversized 5-byte varint tag (> u32 max) is rejected cleanly.
    const k_tag5_fin = [_]u8{ 0x88, 0x80, 0x80, 0x80, 0x40, 0x00 };
    try std.testing.expectError(error.InvalidFieldNumber, codec_rpc.decodeRpc(&k_tag5_fin));

    // Empty message decodes to default RpcMessage.
    const empty = try codec_rpc.decodeRpc(&.{});
    try std.testing.expectEqual(schema.RpcType.invalid, empty.msg_type);
    try std.testing.expectEqual(@as(u32, 0), empty.uid);
}
