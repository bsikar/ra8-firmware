//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ethos-U55 Vela payload validation, register command-stream inspection and
//! base-address/region patching, `OfflineMemoryAllocation` metadata parsing,
//! and `.npub` ("NPU1") container decoding. Zero dynamic allocation.

const std = @import("std");

// COP1 driver payload constants (Arm ethos-u-core-driver / tools/vela/src/vela_gen.py).
pub const cop_fourcc: u32 = 0x3150_4F43; // "COP1" little-endian
pub const cop_action_optimizer_config: u8 = 1;
pub const cop_action_command_stream: u8 = 2;
pub const cop_action_nop: u8 = 5;
pub const cop_optimizer_config_words: usize = 3;

// OfflineMemoryAllocation metadata name in Vela-compiled .tflite models.
pub const offline_alloc_metadata_name: []const u8 = "OfflineMemoryAllocation";

// Ethos-U55 command stream word encoding (Ethos-U55 TRM 102420_0200_02).
pub const opcode_mask: u32 = 0x03FF;
pub const mode_mask: u32 = 0xC000;
pub const mode_payload32: u32 = 0x4000;
pub const first_cmd0_set: u10 = 0x100;
pub const last_cmd0_set: u10 = 0x18F;
pub const max_regions: usize = 8;

// cmd0 region-select register opcodes.
pub const cmd0_set_ifm_region: u10 = 0x10F;
pub const cmd0_set_ofm_region: u10 = 0x11F;
pub const cmd0_set_weight_region: u10 = 0x128;
pub const cmd0_set_scale_region: u10 = 0x129;
pub const cmd0_set_dma0_src_region: u10 = 0x130;
pub const cmd0_set_dma0_dst_region: u10 = 0x131;
pub const cmd0_set_ifm2_region: u10 = 0x18F;

// cmd1 40-bit address register opcodes.
pub const cmd1_set_ifm_base0: u10 = 0x000;
pub const cmd1_set_ifm_base3: u10 = 0x003;
pub const cmd1_set_ofm_base0: u10 = 0x010;
pub const cmd1_set_ofm_base3: u10 = 0x013;
pub const cmd1_set_weight_base: u10 = 0x020;
pub const cmd1_set_scale_base: u10 = 0x022;
pub const cmd1_set_dma0_src: u10 = 0x030;
pub const cmd1_set_dma0_dst: u10 = 0x031;
pub const cmd1_set_ifm2_base0: u10 = 0x080;
pub const cmd1_set_ifm2_base3: u10 = 0x083;

// .npub ("NPU1") container constants (single authoritative definition shared with ra8_hal).
pub const npub_magic: u32 = 0x3155_504E;
pub const npub_version: u32 = 1;
pub const npub_header_bytes: usize = 32;
pub const npub_region_desc_bytes: usize = 16;
pub const npub_flag_baked: u32 = 0x1;
pub const npub_flag_alias: u32 = 0x2;
pub const npub_fnv_offset: u32 = 0x811C_9DC5;
pub const npub_fnv_prime: u32 = 0x0100_0193;

pub const Op = enum(u10) {
    stop = 0x000,
    irq = 0x001,
    conv = 0x002,
    depthwise = 0x003,
    pool = 0x005,
    elementwise = 0x006,
    dma_start = 0x010,
    dma_wait = 0x011,
    kernel_wait = 0x012,
    pmu_mask = 0x013,
};

pub const Error = error{
    UnalignedPayload,
    TruncatedPayload,
    BadFourcc,
    UnknownDriverAction,
    MissingCommandStream,
    MultipleCommandStreams,
    UnknownMode,
    UnknownOpcode,
    MissingStop,
    InvalidRegionIndex,
    AddressOverflow,
    BufferTooSmall,
    InvalidMetadata,
    BadNpubMagic,
    UnsupportedNpubVersion,
    EmptyCommandStream,
    NpubChecksumMismatch,
    NpubOutOfBounds,
};

pub const Cop1View = struct {
    has_optimizer_config: bool = false,
    optimizer_config: [2]u32 = .{ 0, 0 },
    command_stream: []const u8,
};

pub const StreamSummary = struct {
    words: usize = 0,
    cmd1_writes: usize = 0,
    cmd0_sets: usize = 0,
    conv_ops: usize = 0,
    depthwise_ops: usize = 0,
    pool_ops: usize = 0,
    elementwise_ops: usize = 0,
    dma_starts: usize = 0,
    waits: usize = 0,
    irqs: usize = 0,
    stop_mask: u16 = 0,
    /// Bitmask of BASEP regions (0..7) referenced by region-select commands.
    regions_used_mask: u8 = 0,
    /// Count of 40-bit address writes (IFM/OFM/IFM2/WEIGHT/SCALE/DMA0).
    address_writes: usize = 0,

    pub fn totalComputeOps(self: StreamSummary) usize {
        return self.conv_ops + self.depthwise_ops + self.pool_ops + self.elementwise_ops;
    }
};

pub const PatchConfig = struct {
    /// Remaps each logical region index `r` (0..7) to physical BASEP slot `region_map[r]`.
    region_map: [max_regions]u3 = .{ 0, 1, 2, 3, 4, 5, 6, 7 },
    /// Signed byte delta applied to 40-bit cmd1 addresses targeting each logical region `r`.
    region_offset_delta: [max_regions]i64 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
};

pub const PatchReport = struct {
    bytes_written: usize = 0,
    regions_remapped: usize = 0,
    addresses_patched: usize = 0,
    summary: StreamSummary = .{},
};

fn readU32(bytes: []const u8, byte_off: usize) u32 {
    return std.mem.readInt(u32, bytes[byte_off..][0..4], .little);
}

fn writeU32(bytes: []u8, byte_off: usize, val: u32) void {
    std.mem.writeInt(u32, bytes[byte_off..][0..4], val, .little);
}

pub fn param(word: u32) u16 {
    return @truncate(word >> 16);
}

pub fn isCmd0Set(code: u10) bool {
    return code >= first_cmd0_set and code <= last_cmd0_set;
}

/// Unwrap a Vela COP1 driver payload (input 0 of the `"ethos-u"` custom op)
/// into its raw Ethos-U55 register command stream slice.
pub fn unwrapCop1(payload: []const u8) Error!Cop1View {
    if ((payload.len & 3) != 0) return error.UnalignedPayload;
    if (payload.len < 8) return error.TruncatedPayload;
    const total_words = payload.len / 4;
    if (readU32(payload, 0) != cop_fourcc) return error.BadFourcc;

    var view = Cop1View{ .command_stream = &.{} };
    var found_stream = false;
    var word_idx: usize = 1;
    while (word_idx < total_words) {
        const hdr = readU32(payload, word_idx * 4);
        const action: u8 = @truncate(hdr & 0xFF);
        const length: usize = @intCast(hdr >> 16);
        switch (action) {
            cop_action_nop => {
                word_idx += 1;
            },
            cop_action_optimizer_config => {
                if (word_idx + cop_optimizer_config_words > total_words) {
                    return error.TruncatedPayload;
                }
                view.has_optimizer_config = true;
                view.optimizer_config[0] = readU32(payload, (word_idx + 1) * 4);
                view.optimizer_config[1] = readU32(payload, (word_idx + 2) * 4);
                word_idx += cop_optimizer_config_words;
            },
            cop_action_command_stream => {
                if (length == 0) return error.TruncatedPayload;
                const end = std.math.add(usize, word_idx + 1, length) catch
                    return error.TruncatedPayload;
                if (end > total_words) return error.TruncatedPayload;
                if (found_stream) return error.MultipleCommandStreams;
                found_stream = true;
                view.command_stream = payload[(word_idx + 1) * 4 .. end * 4];
                word_idx = end;
            },
            else => return error.UnknownDriverAction,
        }
    }
    if (!found_stream) return error.MissingCommandStream;
    return view;
}

const RegionTrack = struct {
    ifm: u3 = 0,
    ifm2: u3 = 0,
    ofm: u3 = 0,
    weight: u3 = 0,
    scale: u3 = 0,
    dma0_src: u3 = 0,
    dma0_dst: u3 = 0,

    fn slotForCmd0(self: *RegionTrack, code: u10) ?*u3 {
        return switch (code) {
            cmd0_set_ifm_region => &self.ifm,
            cmd0_set_ofm_region => &self.ofm,
            cmd0_set_weight_region => &self.weight,
            cmd0_set_scale_region => &self.scale,
            cmd0_set_dma0_src_region => &self.dma0_src,
            cmd0_set_dma0_dst_region => &self.dma0_dst,
            cmd0_set_ifm2_region => &self.ifm2,
            else => null,
        };
    }

    fn regionForCmd1Addr(self: RegionTrack, code: u10) ?u3 {
        if (code >= cmd1_set_ifm_base0 and code <= cmd1_set_ifm_base3) return self.ifm;
        if (code >= cmd1_set_ofm_base0 and code <= cmd1_set_ofm_base3) return self.ofm;
        if (code >= cmd1_set_ifm2_base0 and code <= cmd1_set_ifm2_base3) return self.ifm2;
        return switch (code) {
            cmd1_set_weight_base => self.weight,
            cmd1_set_scale_base => self.scale,
            cmd1_set_dma0_src => self.dma0_src,
            cmd1_set_dma0_dst => self.dma0_dst,
            else => null,
        };
    }
};

/// Validate a raw Ethos-U55 register command stream (whole 32-bit LE words)
/// up to `NPU_OP_STOP`, verifying opcodes, cmd1 payload bounds, and BASEP
/// region indices (`0..7`).
pub fn validateCommandStream(stream_bytes: []const u8) Error!StreamSummary {
    if ((stream_bytes.len & 3) != 0) return error.UnalignedPayload;
    if (stream_bytes.len == 0) return error.TruncatedPayload;
    const total_words = stream_bytes.len / 4;

    var summary = StreamSummary{};
    var track = RegionTrack{};
    var idx: usize = 0;

    while (idx < total_words) {
        const word = readU32(stream_bytes, idx * 4);
        const mode = word & mode_mask;
        if (mode == mode_payload32) {
            if (idx + 1 >= total_words) return error.TruncatedPayload;
            const code: u10 = @truncate(word & opcode_mask);
            if (track.regionForCmd1Addr(code) != null) {
                summary.address_writes += 1;
            }
            summary.cmd1_writes += 1;
            idx += 2;
            continue;
        }
        if (mode != 0) return error.UnknownMode;
        const code: u10 = @truncate(word & opcode_mask);
        idx += 1;
        if (isCmd0Set(code)) {
            summary.cmd0_sets += 1;
            if (track.slotForCmd0(code)) |slot| {
                const reg_val = param(word);
                if (reg_val >= max_regions) return error.InvalidRegionIndex;
                const r: u3 = @intCast(reg_val);
                slot.* = r;
                summary.regions_used_mask |= (@as(u8, 1) << r);
            }
            continue;
        }
        const op = std.enums.fromInt(Op, code) orelse return error.UnknownOpcode;
        switch (op) {
            .stop => {
                summary.stop_mask = param(word);
                summary.words = idx;
                return summary;
            },
            .irq => summary.irqs += 1,
            .conv => summary.conv_ops += 1,
            .depthwise => summary.depthwise_ops += 1,
            .pool => summary.pool_ops += 1,
            .elementwise => summary.elementwise_ops += 1,
            .dma_start => summary.dma_starts += 1,
            .dma_wait, .kernel_wait => summary.waits += 1,
            .pmu_mask => {},
        }
    }
    return error.MissingStop;
}

/// Copy and patch an Ethos-U55 register command stream from `src` into `dst`,
/// applying region remapping (`region_map`) and 40-bit base-address offset
/// deltas (`region_offset_delta`) with strict 40-bit unsigned bounds checking.
pub fn patchCommandStream(
    src: []const u8,
    dst: []u8,
    cfg: PatchConfig,
) Error!PatchReport {
    if ((src.len & 3) != 0) return error.UnalignedPayload;
    if (src.len == 0) return error.TruncatedPayload;
    if (dst.len < src.len) return error.BufferTooSmall;
    const total_words = src.len / 4;

    var report = PatchReport{};
    var track = RegionTrack{};
    var idx: usize = 0;

    while (idx < total_words) {
        const word = readU32(src, idx * 4);
        const mode = word & mode_mask;
        if (mode == mode_payload32) {
            if (idx + 1 >= total_words) return error.TruncatedPayload;
            const payload = readU32(src, (idx + 1) * 4);
            const code: u10 = @truncate(word & opcode_mask);
            var out_word = word;
            var out_payload = payload;

            if (track.regionForCmd1Addr(code)) |logical_reg| {
                report.summary.address_writes += 1;
                const delta = cfg.region_offset_delta[logical_reg];
                if (delta != 0) {
                    const hi8: u64 = @as(u64, param(word) & 0x00FF);
                    const addr40: u64 = @as(u64, payload) | (hi8 << 32);
                    const patched: u64 = blk: {
                        if (delta > 0) {
                            const sum = std.math.add(u64, addr40, @intCast(delta)) catch
                                return error.AddressOverflow;
                            if (sum >= (@as(u64, 1) << 40)) return error.AddressOverflow;
                            break :blk sum;
                        } else {
                            const mag: u64 = 0 -% @as(u64, @bitCast(delta));
                            if (mag > addr40) return error.AddressOverflow;
                            break :blk addr40 - mag;
                        }
                    };
                    const new_hi: u16 = (@as(u16, @truncate(patched >> 32)) & 0x00FF) |
                        (param(word) & 0xFF00);
                    out_word = (word & 0x0000_FFFF) | (@as(u32, new_hi) << 16);
                    out_payload = @truncate(patched);
                    report.addresses_patched += 1;
                }
            }
            writeU32(dst, idx * 4, out_word);
            writeU32(dst, (idx + 1) * 4, out_payload);
            report.summary.cmd1_writes += 1;
            idx += 2;
            continue;
        }
        if (mode != 0) return error.UnknownMode;
        const code: u10 = @truncate(word & opcode_mask);
        var out_word = word;

        if (isCmd0Set(code)) {
            report.summary.cmd0_sets += 1;
            if (track.slotForCmd0(code)) |slot| {
                const reg_val = param(word);
                if (reg_val >= max_regions) return error.InvalidRegionIndex;
                const logical: u3 = @intCast(reg_val);
                slot.* = logical;
                const mapped = cfg.region_map[logical];
                if (mapped != logical) {
                    out_word = (word & 0x0000_FFFF) | (@as(u32, mapped) << 16);
                    report.regions_remapped += 1;
                }
                report.summary.regions_used_mask |= (@as(u8, 1) << mapped);
            }
            writeU32(dst, idx * 4, out_word);
            idx += 1;
            continue;
        }

        const op = std.enums.fromInt(Op, code) orelse return error.UnknownOpcode;
        writeU32(dst, idx * 4, out_word);
        idx += 1;
        switch (op) {
            .stop => {
                report.summary.stop_mask = param(word);
                report.summary.words = idx;
                report.bytes_written = idx * 4;
                return report;
            },
            .irq => report.summary.irqs += 1,
            .conv => report.summary.conv_ops += 1,
            .depthwise => report.summary.depthwise_ops += 1,
            .pool => report.summary.pool_ops += 1,
            .elementwise => report.summary.elementwise_ops += 1,
            .dma_start => report.summary.dma_starts += 1,
            .dma_wait, .kernel_wait => report.summary.waits += 1,
            .pmu_mask => {},
        }
    }
    return error.MissingStop;
}

/// Zero-copy view of Vela's `OfflineMemoryAllocation` metadata buffer.
/// Layout: 3 header `i32` words `[version, subgraph_idx, tensor_count]`
/// followed by `tensor_count` little-endian `i32` byte offsets (`-1` = none).
pub const OfflineAlloc = struct {
    version: i32,
    subgraph_index: i32,
    tensor_count: usize,
    offsets_bytes: []const u8,

    pub fn parse(buf: []const u8) Error!OfflineAlloc {
        if (buf.len < 12 or (buf.len & 3) != 0) return error.InvalidMetadata;
        const ver = std.mem.readInt(i32, buf[0..4], .little);
        const sg_idx = std.mem.readInt(i32, buf[4..8], .little);
        const count_i32 = std.mem.readInt(i32, buf[8..12], .little);
        if (count_i32 < 0) return error.InvalidMetadata;
        const count: usize = @intCast(count_i32);
        const expected_len = std.math.add(
            usize,
            12,
            std.math.mul(usize, count, 4) catch return error.InvalidMetadata,
        ) catch return error.InvalidMetadata;
        if (buf.len < expected_len) return error.InvalidMetadata;
        return .{
            .version = ver,
            .subgraph_index = sg_idx,
            .tensor_count = count,
            .offsets_bytes = buf[12..expected_len],
        };
    }

    pub fn offsetOf(self: OfflineAlloc, tensor_idx: usize) Error!i32 {
        if (tensor_idx >= self.tensor_count) return error.InvalidMetadata;
        return std.mem.readInt(i32, self.offsets_bytes[tensor_idx * 4 ..][0..4], .little);
    }
};

pub const NpubRegionRole = enum(u32) {
    weights = 0,
    scratch = 1,
    input = 2,
    output = 3,
    other = 4,
    _,
};

pub const NpubRegion = struct {
    role: NpubRegionRole,
    flags: u32,
    size_bytes: u32,
    data_offset: u32,
    baked: ?[]const u8,
    alias_target: ?u8,
};

pub const NpubView = struct {
    blob_bytes: u32,
    region_count: u8,
    accel_macs: u32,
    fnv1a_digest: u32,
    cmd_stream: []const u8,
    regions: [max_regions]NpubRegion,
};

pub fn fnv1a32(data: []const u8) u32 {
    var digest: u32 = npub_fnv_offset;
    for (data) |b| {
        digest = (digest ^ @as(u32, b)) *% npub_fnv_prime;
    }
    return digest;
}

pub const NpubHeader = struct {
    blob_bytes: u32,
    region_count: u8,
    cmd_offset: u32,
    cmd_bytes: u32,
    accel_macs: u32,
    fnv1a_digest: u32,
};

/// Validate the 32-byte `.npub` ("NPU1") header, table/command bounds, and
/// FNV-1a payload digest (O(1) structural bounds checked before O(N) checksum).
pub fn parseNpubHeader(blob: []const u8) Error!NpubHeader {
    if (blob.len < npub_header_bytes) return error.TruncatedPayload;
    const magic = readU32(blob, 0);
    if (magic != npub_magic) return error.BadNpubMagic;
    const ver = readU32(blob, 4);
    if (ver != npub_version) return error.UnsupportedNpubVersion;

    const total_bytes = readU32(blob, 8);
    const region_count_u32 = readU32(blob, 12);
    const cmd_off = readU32(blob, 16);
    const cmd_len = readU32(blob, 20);
    const accel = readU32(blob, 24);
    const expected_fnv = readU32(blob, 28);

    if (total_bytes < npub_header_bytes or total_bytes > blob.len) {
        return error.NpubOutOfBounds;
    }
    if (region_count_u32 > max_regions) return error.InvalidRegionIndex;
    if (cmd_len == 0) return error.EmptyCommandStream;

    const region_count: u8 = @intCast(region_count_u32);
    const table_end = npub_header_bytes + @as(usize, region_count) * npub_region_desc_bytes;
    if (table_end > total_bytes) return error.NpubOutOfBounds;

    const cmd_end = std.math.add(usize, cmd_off, cmd_len) catch return error.NpubOutOfBounds;
    if (cmd_off < table_end or cmd_end > total_bytes) {
        return error.NpubOutOfBounds;
    }
    if ((cmd_len & 3) != 0) return error.UnalignedPayload;

    const actual_fnv = fnv1a32(blob[npub_header_bytes..total_bytes]);
    if (actual_fnv != expected_fnv) return error.NpubChecksumMismatch;

    return .{
        .blob_bytes = total_bytes,
        .region_count = region_count,
        .cmd_offset = cmd_off,
        .cmd_bytes = cmd_len,
        .accel_macs = accel,
        .fnv1a_digest = expected_fnv,
    };
}

/// Parse and verify a `.npub` ("NPU1") Ethos-U55 container blob (matches
/// `ra8_npu_blob` and `tools/vela/src/vela_gen.py`).
pub fn parseNpub(blob: []const u8) Error!NpubView {
    const hdr = try parseNpubHeader(blob);
    const table_end = npub_header_bytes + @as(usize, hdr.region_count) * npub_region_desc_bytes;

    var regions: [max_regions]NpubRegion = undefined;
    for (0..max_regions) |i| {
        regions[i] = .{
            .role = .other,
            .flags = 0,
            .size_bytes = 0,
            .data_offset = 0,
            .baked = null,
            .alias_target = null,
        };
    }

    for (0..hdr.region_count) |i| {
        const off = npub_header_bytes + i * npub_region_desc_bytes;
        const role: NpubRegionRole = @fromBackingInt(@intCast(readU32(blob, off)));
        const flags = readU32(blob, off + 4);
        const size_bytes = readU32(blob, off + 8);
        const data_off = readU32(blob, off + 12);

        if ((flags & ~(npub_flag_baked | npub_flag_alias)) != 0) return error.InvalidMetadata;
        if ((flags & npub_flag_baked) != 0 and (flags & npub_flag_alias) != 0) return error.InvalidMetadata;

        var baked: ?[]const u8 = null;
        var alias_target: ?u8 = null;
        if ((flags & npub_flag_baked) != 0) {
            const end = std.math.add(usize, data_off, size_bytes) catch
                return error.NpubOutOfBounds;
            if (data_off < table_end or end > hdr.blob_bytes) return error.NpubOutOfBounds;
            baked = blob[data_off..end];
        } else if ((flags & npub_flag_alias) != 0) {
            if (data_off >= i) return error.InvalidRegionIndex;
            const target: u8 = @intCast(data_off);
            if (size_bytes != regions[target].size_bytes) return error.InvalidMetadata;
            alias_target = target;
        }

        regions[i] = .{
            .role = role,
            .flags = flags,
            .size_bytes = size_bytes,
            .data_offset = data_off,
            .baked = baked,
            .alias_target = alias_target,
        };
    }

    const cmd_end = @as(usize, hdr.cmd_offset) + @as(usize, hdr.cmd_bytes);
    return .{
        .blob_bytes = hdr.blob_bytes,
        .region_count = hdr.region_count,
        .accel_macs = hdr.accel_macs,
        .fnv1a_digest = hdr.fnv1a_digest,
        .cmd_stream = blob[hdr.cmd_offset..cmd_end],
        .regions = regions,
    };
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

const vela = @This();
const conv_model = @import("conv_int8_vela_model");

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
