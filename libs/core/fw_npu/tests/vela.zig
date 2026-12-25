//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and bounds tests for Vela COP1 unwrapping, Ethos-U55 command-stream
//! validation, base-address & region patching, OfflineMemoryAllocation, and
//! `.npub` ("NPU1") decoding against the real committed `conv_int8_vela` blob.

const std = @import("std");
const npu = @import("fw_npu");
const conv_model = @import("conv_int8_vela_model");

const vela = npu.vela;

fn packWords(comptime n: usize, words: [n]u32) [n * 4]u8 {
    var out: [n * 4]u8 = undefined;
    for (words, 0..) |w, i| {
        std.mem.writeInt(u32, out[i * 4 ..][0..4], w, .little);
    }
    return out;
}

fn cmd0(code: u10, p: u16) u32 {
    return @as(u32, code) | (@as(u32, p) << 16);
}

fn cmd1Word(code: u10, hi16: u16) u32 {
    return @as(u32, code) | vela.mode_payload32 | (@as(u32, hi16) << 16);
}

test "parseNpub decodes real committed conv_int8_vela blob and validates command stream" {
    const view = try vela.parseNpub(&conv_model.bytes);
    try std.testing.expectEqual(@as(u32, conv_model.bytes.len), view.blob_bytes);
    try std.testing.expectEqual(@as(u8, 5), view.region_count);
    try std.testing.expectEqual(@as(u32, 256), view.accel_macs);
    try std.testing.expect(view.regions[0].baked != null);
    try std.testing.expectEqual(vela.NpubRegionRole.weights, view.regions[0].role);
    try std.testing.expectEqual(vela.NpubRegionRole.scratch, view.regions[1].role);
    try std.testing.expectEqual(@as(?u8, 1), view.regions[2].alias_target);

    const summary = try vela.validateCommandStream(view.cmd_stream);
    try std.testing.expectEqual(@as(usize, 1), summary.conv_ops);
    try std.testing.expectEqual(@as(u16, 0xFFFF), summary.stop_mask);
    // conv_int8_vela uses region 0 (weights/scales) and region 1 (scratch/IFM/OFM).
    try std.testing.expectEqual(@as(u8, (1 << 0) | (1 << 1)), summary.regions_used_mask);
    try std.testing.expect(summary.address_writes >= 10);
}

test "parseNpub rejects corrupted checksum, bad magic, and truncated blob" {
    var copy = conv_model.bytes;
    copy[copy.len - 1] ^= 0x01;
    try std.testing.expectError(error.NpubChecksumMismatch, vela.parseNpub(&copy));

    var bad_magic = conv_model.bytes;
    bad_magic[0] = 'X';
    try std.testing.expectError(error.BadNpubMagic, vela.parseNpub(&bad_magic));

    try std.testing.expectError(error.TruncatedPayload, vela.parseNpub(conv_model.bytes[0..16]));
    try std.testing.expectError(error.NpubOutOfBounds, vela.parseNpub(conv_model.bytes[0..64]));
}

test "unwrapCop1 parses optimizer config, NOPs, and command stream" {
    const stream_words = [_]u32{
        cmd0(vela.cmd0_set_ifm_region, 1),
        cmd0(@backingInt(vela.Op.conv), 0),
        cmd0(@backingInt(vela.Op.stop), 0xFFFF),
    };
    const payload = packWords(9, .{
        vela.cop_fourcc,
        @as(u32, vela.cop_action_optimizer_config) | (2 << 16),
        0x0001_0008, // optimizer config word 0
        0x0000_0100, // optimizer config word 1
        @as(u32, vela.cop_action_nop),
        @as(u32, vela.cop_action_command_stream) | (@as(u32, stream_words.len) << 16),
        stream_words[0],
        stream_words[1],
        stream_words[2],
    });

    const view = try vela.unwrapCop1(&payload);
    try std.testing.expect(view.has_optimizer_config);
    try std.testing.expectEqual(@as(u32, 0x0001_0008), view.optimizer_config[0]);
    try std.testing.expectEqual(@as(usize, 12), view.command_stream.len);

    const summary = try vela.validateCommandStream(view.command_stream);
    try std.testing.expectEqual(@as(usize, 1), summary.conv_ops);
    try std.testing.expectEqual(@as(u8, 1 << 1), summary.regions_used_mask);
}

test "unwrapCop1 rejects bad fourcc, unaligned, truncated, duplicate, and unknown actions" {
    const bad_fourcc = packWords(2, .{ 0xDEAD_BEEF, 0 });
    try std.testing.expectError(error.BadFourcc, vela.unwrapCop1(&bad_fourcc));
    try std.testing.expectError(error.UnalignedPayload, vela.unwrapCop1(&.{ 1, 2, 3 }));
    try std.testing.expectError(error.TruncatedPayload, vela.unwrapCop1(&.{ 0x43, 0x4F, 0x50, 0x31 }));

    const no_stream = packWords(2, .{ vela.cop_fourcc, vela.cop_action_nop });
    try std.testing.expectError(error.MissingCommandStream, vela.unwrapCop1(&no_stream));

    const unknown_act = packWords(2, .{ vela.cop_fourcc, 99 });
    try std.testing.expectError(error.UnknownDriverAction, vela.unwrapCop1(&unknown_act));

    const dup_stream = packWords(5, .{
        vela.cop_fourcc,
        @as(u32, vela.cop_action_command_stream) | (1 << 16),
        0,
        @as(u32, vela.cop_action_command_stream) | (1 << 16),
        0,
    });
    try std.testing.expectError(error.MultipleCommandStreams, vela.unwrapCop1(&dup_stream));
}

test "patchCommandStream remaps BASEP regions and patches 40-bit addresses" {
    const src = packWords(11, .{
        cmd0(vela.cmd0_set_ifm_region, 1),
        cmd1Word(vela.cmd1_set_ifm_base0, 0),
        0x0000_0100, // IFM base = 256 in logical region 1
        cmd0(vela.cmd0_set_ofm_region, 1),
        cmd1Word(vela.cmd1_set_ofm_base0, 0),
        0x0000_0000, // OFM base = 0 in logical region 1
        cmd0(vela.cmd0_set_weight_region, 0),
        cmd1Word(vela.cmd1_set_weight_base, 0),
        0x0000_0040, // Weight base = 64 in logical region 0
        cmd0(@backingInt(vela.Op.conv), 0),
        cmd0(@backingInt(vela.Op.stop), 0xFFFF),
    });

    var dst: [src.len]u8 = undefined;
    var cfg = vela.PatchConfig{};
    cfg.region_map[0] = 3; // remap weights region 0 -> BASEP3
    cfg.region_map[1] = 2; // remap scratch region 1 -> BASEP2
    cfg.region_offset_delta[0] = 0x100; // shift weights by +256
    cfg.region_offset_delta[1] = 0x200; // shift scratch IFM/OFM by +512

    const rep = try vela.patchCommandStream(&src, &dst, cfg);
    try std.testing.expectEqual(@as(usize, src.len), rep.bytes_written);
    try std.testing.expectEqual(@as(usize, 3), rep.regions_remapped);
    try std.testing.expectEqual(@as(usize, 3), rep.addresses_patched);
    try std.testing.expectEqual(@as(u8, (1 << 2) | (1 << 3)), rep.summary.regions_used_mask);

    // Check patched words:
    // word 0: IFM region should be 2
    try std.testing.expectEqual(cmd0(vela.cmd0_set_ifm_region, 2), std.mem.readInt(u32, dst[0..4], .little));
    // word 2: IFM base0 should be 0x100 + 0x200 = 0x300
    try std.testing.expectEqual(@as(u32, 0x300), std.mem.readInt(u32, dst[8..12], .little));
    // word 5: OFM base0 should be 0x000 + 0x200 = 0x200
    try std.testing.expectEqual(@as(u32, 0x200), std.mem.readInt(u32, dst[20..24], .little));
    // word 6: WEIGHT region should be 3
    try std.testing.expectEqual(cmd0(vela.cmd0_set_weight_region, 3), std.mem.readInt(u32, dst[24..28], .little));
    // word 8: WEIGHT base should be 0x40 + 0x100 = 0x140
    try std.testing.expectEqual(@as(u32, 0x140), std.mem.readInt(u32, dst[32..36], .little));

    // Patched stream must re-validate cleanly.
    const post = try vela.validateCommandStream(&dst);
    try std.testing.expectEqual(@as(u8, (1 << 2) | (1 << 3)), post.regions_used_mask);
}

test "patchCommandStream rejects address underflow, 40-bit overflow, and invalid region" {
    const src = packWords(4, .{
        cmd0(vela.cmd0_set_ifm_region, 1),
        cmd1Word(vela.cmd1_set_ifm_base0, 0),
        0x0000_0010,
        cmd0(@backingInt(vela.Op.stop), 0),
    });
    var dst: [src.len]u8 = undefined;

    var underflow = vela.PatchConfig{};
    underflow.region_offset_delta[1] = -0x20;
    try std.testing.expectError(error.AddressOverflow, vela.patchCommandStream(&src, &dst, underflow));

    var overflow = vela.PatchConfig{};
    overflow.region_offset_delta[1] = (@as(i64, 1) << 40);
    try std.testing.expectError(error.AddressOverflow, vela.patchCommandStream(&src, &dst, overflow));

    const bad_reg = packWords(2, .{
        cmd0(vela.cmd0_set_ifm_region, 8), // region 8 is out of range (0..7)
        cmd0(@backingInt(vela.Op.stop), 0),
    });
    try std.testing.expectError(error.InvalidRegionIndex, vela.validateCommandStream(&bad_reg));

    const no_stop = packWords(1, .{cmd0(vela.cmd0_set_ifm_region, 0)});
    try std.testing.expectError(error.MissingStop, vela.validateCommandStream(&no_stop));
}

test "OfflineAlloc parses valid offsets and rejects truncated metadata" {
    var meta: [24]u8 = undefined;
    const words = [_]i32{ 0, 0, 3, -1, 0, 256 };
    for (words, 0..) |w, i| {
        std.mem.writeInt(i32, meta[i * 4 ..][0..4], w, .little);
    }
    const oa = try vela.OfflineAlloc.parse(&meta);
    try std.testing.expectEqual(@as(usize, 3), oa.tensor_count);
    try std.testing.expectEqual(@as(i32, -1), try oa.offsetOf(0));
    try std.testing.expectEqual(@as(i32, 0), try oa.offsetOf(1));
    try std.testing.expectEqual(@as(i32, 256), try oa.offsetOf(2));
    try std.testing.expectError(error.InvalidMetadata, oa.offsetOf(3));
    try std.testing.expectError(error.InvalidMetadata, vela.OfflineAlloc.parse(meta[0..16]));
}

test "parseNpub rejects mutually exclusive/unknown region flags and unaligned cmd_len" {
    var bad_flags = conv_model.bytes;
    // Region 0 descriptor starts at byte 32; flags word is at offset 36.
    std.mem.writeInt(u32, bad_flags[36..40], vela.npub_flag_baked | vela.npub_flag_alias, .little);
    const total = std.mem.readInt(u32, bad_flags[8..12], .little);
    std.mem.writeInt(u32, bad_flags[28..32], vela.fnv1a32(bad_flags[32..total]), .little);
    try std.testing.expectError(error.InvalidMetadata, vela.parseNpub(&bad_flags));

    var unk_flags = conv_model.bytes;
    std.mem.writeInt(u32, unk_flags[36..40], 0x80, .little);
    std.mem.writeInt(u32, unk_flags[28..32], vela.fnv1a32(unk_flags[32..total]), .little);
    try std.testing.expectError(error.InvalidMetadata, vela.parseNpub(&unk_flags));

    var unaligned_cmd = conv_model.bytes;
    const orig_cmd_len = std.mem.readInt(u32, unaligned_cmd[20..24], .little);
    std.mem.writeInt(u32, unaligned_cmd[20..24], orig_cmd_len - 1, .little);
    std.mem.writeInt(u32, unaligned_cmd[28..32], vela.fnv1a32(unaligned_cmd[32..total]), .little);
    try std.testing.expectError(error.UnalignedPayload, vela.parseNpub(&unaligned_cmd));
}
