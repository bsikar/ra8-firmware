//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure protocol core of the SPI-mode SD card driver (`ra8_sdmmc_spi`),
//!. Everything here is a total function
//! over bytes: the two CRC generators, command-frame serialization, R1
//! decoding, CSD capacity decoding and card classification. No transport
//! callback and no logging reaches this file, so every rule below is
//! testable without a bus.
//!
//! References are to SD Specification Part 1 Physical Layer Simplified
//! Specification v9.10 section 7 ("SPI Mode"), the same citations the C
//! carried inline.

const std = @import("std");

/// `ra8_err` values this module reproduces. The C ABI is the numbers.
pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const not_supported: u16 = 0x107;
    pub const not_initialized: u16 = 0x10F;
    pub const hw_init_failed: u16 = 0x201;
    pub const hw_timeout: u16 = 0x203;
    pub const out_of_range: u16 = 0x208;
    pub const crc_mismatch: u16 = 0x405;
    pub const protocol_error: u16 = 0x406;
    pub const null_ptr: u16 = 0x504;
};

/// Public limits.
pub const block_size: u32 = 512;
pub const cmd_frame_bytes: u32 = 6;
pub const csd_response_len: u32 = 16;

pub const clock_init_hz: u32 = 400_000;
pub const clock_data_hz: u32 = 25_000_000;

/// Wire byte per command: `0x40 | index` (spec 7.3.1.1).
pub const cmd = struct {
    pub const go_idle_state: u8 = 0x40;
    pub const send_if_cond: u8 = 0x40 | 8;
    pub const send_csd: u8 = 0x40 | 9;
    pub const send_cid: u8 = 0x40 | 10;
    pub const stop_transmission: u8 = 0x40 | 12;
    pub const set_blocklen: u8 = 0x40 | 16;
    pub const read_single_block: u8 = 0x40 | 17;
    pub const read_multi_block: u8 = 0x40 | 18;
    pub const write_single_block: u8 = 0x40 | 24;
    pub const write_multi_block: u8 = 0x40 | 25;
    pub const erase_wr_blk_start: u8 = 0x40 | 32;
    pub const erase_wr_blk_end: u8 = 0x40 | 33;
    pub const erase: u8 = 0x40 | 38;
    pub const app_cmd: u8 = 0x40 | 55;
    pub const read_ocr: u8 = 0x40 | 58;
    pub const acmd_sd_send_op_cond: u8 = 0x40 | 41;
    pub const acmd_set_wr_blk_erase_count: u8 = 0x40 | 23;
};

/// Data tokens (spec 7.3.3).
pub const token = struct {
    pub const data_start_single: u8 = 0xFE;
    pub const data_start_multi: u8 = 0xFC;
    pub const stop_multi: u8 = 0xFD;
    pub const idle: u8 = 0xFF;
};

/// Data-response token layout `xxx0sss1` (spec 7.3.3.1).
pub const data_response = struct {
    pub const mask: u8 = 0x1F;
    pub const accepted: u8 = 0x05;
    pub const crc_err: u8 = 0x0B;
    pub const write_err: u8 = 0x0D;
};

/// Magic arguments and retry budgets, per the SD SPI-mode specification.
pub const proto = struct {
    pub const crc7_cmd0_byte: u8 = 0x95;
    pub const cmd8_arg_check_pattern: u32 = 0x0000_01AA;
    pub const crc7_cmd8_byte: u8 = 0x87;
    pub const acmd41_arg_hcs: u32 = 0x4000_0000;
    pub const ocr_ccs_bit: u32 = 0x4000_0000;
    pub const ocr_busy_bit: u32 = 0x8000_0000;
    pub const max_r1_wait_bytes: u32 = 16;
    pub const max_data_token_polls: u32 = 50_000;
    pub const max_busy_poll_bytes: u32 = 100_000;
    pub const max_acmd41_attempts: u32 = 1000;
    pub const init_dummy_clocks: u32 = 80;
    pub const recover_flush_bytes: u32 = 530;
    pub const recover_idle_bytes: u32 = 64;
    pub const max_recover_attempts: u32 = 4;
    pub const max_erase_poll_bytes: u32 = 5_000_000;
};

/// R1 response bits (spec 7.3.2.1). Bit 7 is always clear on a real R1,
/// which is what makes it usable as the poll sentinel.
pub const r1 = struct {
    pub const idle_state: u8 = 0x01;
    pub const erase_reset: u8 = 0x02;
    pub const illegal_command: u8 = 0x04;
    pub const com_crc_error: u8 = 0x08;
    pub const erase_sequence_error: u8 = 0x10;
    pub const address_error: u8 = 0x20;
    pub const parameter_error: u8 = 0x40;
    pub const sentinel: u8 = 0x80;
};

const mask_byte: u32 = 0xFF;
const mask_12bit: u32 = 0xFFF;
const cmd_frame_len: u32 = 5;

/// ABI type `CardType`.
pub const CardType = enum(u8) {
    unknown = 0,
    sdv1 = 1,
    sdv2 = 2,
    sdhc = 3,
};

/// Three callbacks then the caller context.
pub const Transport = extern struct {
    set_clock: ?*const fn (?*anyopaque, u32) u16 = null,
    cs: ?*const fn (?*anyopaque, bool) u16 = null,
    xfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u32) u16 = null,
    ctx: ?*anyopaque = null,
};

/// Card state in `sdmmc_spi.zig`. The block-I/O code still
/// reads and writes this object as C, and two host suites reach
/// `g_sdmmc_spi_state.transport` directly, so the layout is load-bearing.
pub const State = extern struct {
    transport: Transport = .{},
    card_type: u8 = @backingInt(CardType.unknown),
    capacity_blocks: u32 = 0,
    initialized: bool = false,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@sizeOf(Transport) == ptr * 4);
    std.debug.assert(@offsetOf(Transport, "set_clock") == 0);
    std.debug.assert(@offsetOf(Transport, "cs") == ptr);
    std.debug.assert(@offsetOf(Transport, "xfer") == ptr * 2);
    std.debug.assert(@offsetOf(Transport, "ctx") == ptr * 3);

    std.debug.assert(@offsetOf(State, "transport") == 0);
    std.debug.assert(@offsetOf(State, "card_type") == ptr * 4);
    // `capacity_blocks` realigns to 4 after the one-byte card type.
    std.debug.assert(@offsetOf(State, "capacity_blocks") ==
        std.mem.alignForward(usize, ptr * 4 + 1, 4));
    std.debug.assert(@offsetOf(State, "initialized") ==
        @offsetOf(State, "capacity_blocks") + 4);
    std.debug.assert(@sizeOf(State) ==
        std.mem.alignForward(usize, @offsetOf(State, "initialized") + 1, ptr));
}

/// CRC7 over `bytes`, generator `G(x) = x^7 + x^3 + 1` (spec 4.5), returned
/// as a 7-bit value in the low bits.
pub fn crc7(bytes: []const u8) u8 {
    var crc: u8 = 0;
    for (bytes) |raw_byte| {
        var byte = raw_byte;
        var b: u8 = 0;
        while (b < 8) : (b += 1) {
            const top = (crc & 0x40) ^ ((byte & 0x80) >> 1);
            crc = (crc << 1) & 0x7F;
            if (top != 0) crc ^= 0x09;
            byte <<= 1;
        }
    }
    return crc;
}

const crc16_table: [256]u16 = blk: {
    @setEvalBranchQuota(4000);
    var table: [256]u16 = undefined;
    for (0..256) |i| {
        var crc: u16 = @as(u16, @intCast(i)) << 8;
        for (0..8) |_| {
            if ((crc & 0x8000) != 0) {
                crc = (crc << 1) ^ 0x1021;
            } else {
                crc <<= 1;
            }
        }
        table[i] = crc;
    }
    break :blk table;
};

/// CRC16-CCITT over `bytes`, generator `0x1021` with the implicit x^16 term
/// (spec 4.5).
pub fn crc16(bytes: []const u8) u16 {
    var crc: u16 = 0;
    for (bytes) |byte| {
        const idx: u8 = @truncate((crc >> 8) ^ byte);
        crc = (crc << 8) ^ crc16_table[idx];
    }
    return crc;
}

/// Serialize one command into the six-byte wire frame: command byte,
/// big-endian argument, then `(CRC7 << 1) | 1`. CMD0 and CMD8-with-the-
/// documented-argument use the spec's published constant CRC bytes rather
/// than running the generator, which is why a CMD8 with any other argument
/// still gets a computed CRC.
pub fn buildFrame(command: u8, arg: u32, out_frame: *[6]u8) void {
    out_frame[0] = command;
    out_frame[1] = @truncate((arg >> 24) & mask_byte);
    out_frame[2] = @truncate((arg >> 16) & mask_byte);
    out_frame[3] = @truncate((arg >> 8) & mask_byte);
    out_frame[4] = @truncate(arg & mask_byte);
    if (command == cmd.go_idle_state) {
        out_frame[5] = proto.crc7_cmd0_byte;
    } else if (command == cmd.send_if_cond and arg == proto.cmd8_arg_check_pattern) {
        out_frame[5] = proto.crc7_cmd8_byte;
    } else {
        const c = crc7(out_frame[0..cmd_frame_len]);
        out_frame[5] = (c << 1) | 1;
    }
}

/// True when a polled byte is a real R1 token (top bit clear).
pub fn isR1(byte: u8) bool {
    return (byte & r1.sentinel) == 0;
}

/// CMD8's R7 echo check: the low 12 bits must repeat the voltage-range code
/// and host check pattern we sent (spec 7.3.2.6).
pub fn echoMatches(echo: u32) bool {
    return (echo & mask_12bit) == (proto.cmd8_arg_check_pattern & mask_12bit);
}

/// A card that answers CMD8 with "illegal command" is a v1.x card.
pub fn cmd8SaysLegacy(response: u8) bool {
    return (response & r1.illegal_command) != 0;
}

/// ACMD41 is done once the idle bit clears.
pub fn acmd41Done(response: u8) bool {
    return (response & r1.idle_state) == 0;
}

/// CCS = 1 in the OCR means a block-addressed SDHC/SDXC card.
pub fn ocrIsHighCapacity(ocr: u32) bool {
    return (ocr & proto.ocr_ccs_bit) != 0;
}

/// Assemble the four-byte big-endian tail of an R3 or R7 response.
pub fn tailWord(bytes: [4]u8) u32 {
    return (@as(u32, bytes[0]) << 24) | (@as(u32, bytes[1]) << 16) |
        (@as(u32, bytes[2]) << 8) | @as(u32, bytes[3]);
}

/// Decode the 16-byte CSD register into a 512-byte block count.
///
/// CSD v2 (`version == 1`) carries a 22-bit C_SIZE across bytes 7..9 and the
/// count is `(C_SIZE + 1) * 1024`. CSD v1 (`version == 0`) multiplies
/// C_SIZE, C_SIZE_MULT and READ_BL_LEN out in 64-bit and divides by the
/// block size. Any other version answers 0, which the caller treats as a
/// protocol error.
pub fn csdToBlocks(csd: *const [16]u8) u32 {
    const version: u8 = (csd[0] >> 6) & 0x03;
    if (version == 1) {
        const c_size: u32 = ((@as(u32, csd[7]) & 0x3F) << 16) |
            (@as(u32, csd[8]) << 8) | @as(u32, csd[9]);
        const blocks: u64 = (@as(u64, c_size) + 1) << 10;
        return @intCast(@min(blocks, std.math.maxInt(u32)));
    }
    if (version == 0) {
        const read_bl_len: u5 = @truncate(csd[5] & 0x0F);
        const c_size: u32 = ((@as(u32, csd[6]) & 0x03) << 10) |
            (@as(u32, csd[7]) << 2) | ((@as(u32, csd[8]) & 0xC0) >> 6);
        const c_size_mult: u8 = ((csd[9] & 0x03) << 1) | ((csd[10] & 0x80) >> 7);
        const mult: u32 = @as(u32, 1) << @as(u5, @truncate(@as(u32, c_size_mult) + 2));
        const block_len: u32 = @as(u32, 1) << read_bl_len;
        const bytes: u64 = @as(u64, c_size + 1) * @as(u64, mult) * @as(u64, block_len);
        return @truncate(bytes / @as(u64, block_size));
    }
    return 0;
}

/// Card class from the two probe verdicts. High capacity wins over v2,
/// and a card that answered CMD8 at all is at least v2.
pub fn classifyCard(is_v2: bool, is_hc: bool) CardType {
    if (is_hc) return .sdhc;
    if (is_v2) return .sdv2;
    return .sdv1;
}

/// Transport-descriptor gate: a null descriptor is `null_ptr`, a descriptor
/// with any null callback is `invalid_arg`. The order is the contract; the
/// host suites tell the two apart by which code comes back.
pub fn validateTransport(transport: ?*const Transport) u16 {
    const t = transport orelse return err.null_ptr;
    if (t.set_clock == null or t.cs == null or t.xfer == null) {
        return err.invalid_arg;
    }
    return err.ok;
}

/// Idle bytes the wake sequence clocks: 80 clocks is the spec floor of 74
/// rounded up to whole bytes.
pub fn wakeIdleBytes() u32 {
    return proto.init_dummy_clocks / 8;
}

// Block I/O decisions

/// Four `ra8_port_pin` (a `u16` enum).
pub const SciPins = extern struct {
    sck: u16,
    cipo: u16,
    copi: u16,
    cs: u16,
};

/// `ra8_sci_spi_cfg`, built by the transport factory's bring-up.
pub const SciSpiCfg = extern struct {
    baud_hz: u32,
    pclk_hz: u32,
    mode: u8,
    lsb_first: bool,
};

/// The four operations in header order, then the cookie.
pub const FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) u16 = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) u16 = null,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) u16 = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) u16 = null,
    ctx: ?*anyopaque = null,
};

/// The bus context the SCI factory hands its own shims.
pub const SciBusCtx = extern struct {
    channel: u8 = 0,
    pclka_hz: u32 = 0,
    cs: u16 = 0,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@sizeOf(SciPins) == 8);
    std.debug.assert(@offsetOf(SciPins, "cs") == 6);

    std.debug.assert(@sizeOf(SciSpiCfg) == 12);
    std.debug.assert(@offsetOf(SciSpiCfg, "mode") == 8);
    std.debug.assert(@offsetOf(SciSpiCfg, "lsb_first") == 9);

    std.debug.assert(@sizeOf(FsBackend) == ptr * 5);
    std.debug.assert(@offsetOf(FsBackend, "write_block") == ptr);
    std.debug.assert(@offsetOf(FsBackend, "get_capacity") == ptr * 2);
    std.debug.assert(@offsetOf(FsBackend, "erase_blocks") == ptr * 3);
    std.debug.assert(@offsetOf(FsBackend, "ctx") == ptr * 4);
}

/// GPIO level encoding (`ra8_level`, a `u8` enum).
pub const level = struct {
    pub const low: u8 = 0;
    pub const high: u8 = 1;
};

/// SCI async/Simple-SPI pin function: the SCI async/Simple-SPI pin function.
pub const psel_sci_async: u8 = 0x04;

/// SPI mode 0: CPOL=0, CPHA=0, the mode SD SPI-mode requires.
pub const spi_mode_0: u8 = 0;

/// Factory argument gate: both pointers are judged by the caller in guard
/// order, then a zero PCLKA rate is `invalid_arg` (it would divide by zero in
/// the baud shim).
pub fn factoryPclkOk(pclk_hz: u32) bool {
    return pclk_hz != 0;
}

/// LBA to command argument: a block-addressed card (SDHC/SDXC) takes the
/// block number, a byte-addressed one takes the byte offset. The C did the
/// multiplication in `u32`, so a huge LBA wraps rather than trapping;
/// the bounds checks in the callers run first, so this is unreachable in
/// practice and kept wrapping only to stay bit-identical.
pub fn lbaToArg(card_type: u8, lba: u32) u32 {
    if (card_type == @backingInt(CardType.sdhc)) return lba;
    return lba *% block_size;
}

/// Last block of an erase range, as the C computed it: `(lba + count) - 1`
/// in `u32`.
pub fn eraseEndLba(lba: u32, count: u32) u32 {
    return (lba +% count) -% 1;
}

/// Single-block bounds gate: one block at `lba` must exist.
pub fn singleBlockInRange(capacity_blocks: u32, lba: u32) bool {
    return lba < capacity_blocks;
}

/// Multi-block bounds gate, written as the C wrote it: the subtraction stays
/// on the capacity side so `lba + count` can never overflow.
pub fn multiBlockInRange(capacity_blocks: u32, lba: u32, count: u32) bool {
    if (lba >= capacity_blocks) return false;
    return count <= (capacity_blocks - lba);
}

/// Data-response token verdict (spec 7.3.3.1): only `0b010` in the masked
/// low bits is an accept; everything else (CRC error, write error, or a
/// floating bus) is a protocol error.
pub fn dataResponseAccepted(response: u8) bool {
    return (response & data_response.mask) == data_response.accepted;
}

/// Split a block CRC16 into the two bytes the card expects, high first.
pub fn crcBytes(crc: u16) [2]u8 {
    return .{
        @truncate((@as(u32, crc) >> 8) & mask_byte),
        @truncate(@as(u32, crc) & mask_byte),
    };
}

/// Recombine the two trailing CRC bytes of a read block, high first.
pub fn crcFromBytes(hi: u8, lo: u8) u16 {
    return (@as(u16, hi) << 8) | @as(u16, lo);
}

/// Erase probe verdict: the post-erase value is card-dependent, so the
/// driver erases ONE block, reads it back, and only claims erase support
/// when every byte came back zero.
pub fn erasedToZero(block: []const u8) bool {
    for (block) |byte| {
        if (byte != 0) return false;
    }
    return true;
}

/// The `fw_fs` backend interface is 64-bit addressed and this medium is
/// not: SD block numbers are `u32`, so anything past that reach is
/// refused instead of truncated.
pub fn fsLbaFits(lba: u64) bool {
    return lba <= std.math.maxInt(u32);
}

test "csdToBlocks saturates max v2 CSD capacity instead of wrapping to zero" {
    var csd: [16]u8 = @splat(0);
    csd[0] = 0x40; // CSD version 2.0 (bits 7:6 = 0b01)
    csd[7] = 0x3F;
    csd[8] = 0xFF;
    csd[9] = 0xFF;
    try std.testing.expectEqual(std.math.maxInt(u32), csdToBlocks(&csd));
}

test {
    _ = internal_tests;
}

const internal_tests = struct {
    const core = @import("root.zig");
    const testing = std.testing;

    test "crc7 of an empty span is the zero register" {
        const data = [_]u8{ 0x40, 0, 0, 0, 0 };
        try testing.expectEqual(@as(u8, 0), core.crc7(data[0..0]));
    }

    test "crc7 reproduces the spec's CMD0 frame byte" {
        // CMD0 with a zero argument: the spec publishes (CRC7 << 1) | 1 == 0x95.
        const frame = [_]u8{ 0x40, 0, 0, 0, 0 };
        const c = core.crc7(&frame);
        try testing.expectEqual(core.proto.crc7_cmd0_byte, (c << 1) | 1);
    }

    test "crc7 reproduces the spec's CMD8 frame byte" {
        // CMD8 with argument 0x000001AA: the spec publishes 0x87.
        const frame = [_]u8{ 0x48, 0x00, 0x00, 0x01, 0xAA };
        const c = core.crc7(&frame);
        try testing.expectEqual(core.proto.crc7_cmd8_byte, (c << 1) | 1);
    }

    test "crc7 keeps the working register inside seven bits" {
        const data = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
        var n: usize = 1;
        while (n <= data.len) : (n += 1) {
            try testing.expect(core.crc7(data[0..n]) <= 0x7F);
        }
    }

    test "crc16-ccitt matches the classic check vector" {
        const data = "123456789";
        try testing.expectEqual(@as(u16, 0x31C3), core.crc16(data));
    }

    test "crc16 of an all-zero block is zero" {
        const block: [512]u8 = @splat(0);
        try testing.expectEqual(@as(u16, 0), core.crc16(&block));
    }

    test "crc16 of a single 0xFF byte" {
        const data = [_]u8{0xFF};
        try testing.expectEqual(@as(u16, 0x1EF0), core.crc16(&data));
    }

    test "buildFrame lays the argument out big-endian behind the command byte" {
        var frame: [6]u8 = undefined;
        core.buildFrame(core.cmd.set_blocklen, 0x1234_5678, &frame);
        try testing.expectEqual(core.cmd.set_blocklen, frame[0]);
        try testing.expectEqual(@as(u8, 0x12), frame[1]);
        try testing.expectEqual(@as(u8, 0x34), frame[2]);
        try testing.expectEqual(@as(u8, 0x56), frame[3]);
        try testing.expectEqual(@as(u8, 0x78), frame[4]);
    }

    test "buildFrame uses the spec's constant CRC byte for CMD0" {
        var frame: [6]u8 = undefined;
        core.buildFrame(core.cmd.go_idle_state, 0, &frame);
        try testing.expectEqual(core.proto.crc7_cmd0_byte, frame[5]);
    }

    test "buildFrame uses the constant CRC byte only for the documented CMD8 argument" {
        var frame: [6]u8 = undefined;
        core.buildFrame(core.cmd.send_if_cond, core.proto.cmd8_arg_check_pattern, &frame);
        try testing.expectEqual(core.proto.crc7_cmd8_byte, frame[5]);

        // Any other CMD8 argument falls through to the computed CRC.
        core.buildFrame(core.cmd.send_if_cond, 0x0000_01AB, &frame);
        const computed = core.crc7(frame[0..5]);
        try testing.expectEqual((computed << 1) | 1, frame[5]);
    }

    test "buildFrame terminates every computed CRC byte with the end bit" {
        var frame: [6]u8 = undefined;
        core.buildFrame(core.cmd.read_single_block, 0xDEAD_BEEF, &frame);
        try testing.expectEqual(@as(u8, 1), frame[5] & 1);
    }

    test "buildFrame is stable for the same command and argument" {
        var a: [6]u8 = undefined;
        var b: [6]u8 = undefined;
        core.buildFrame(core.cmd.write_multi_block, 0x0000_0040, &a);
        core.buildFrame(core.cmd.write_multi_block, 0x0000_0040, &b);
        try testing.expectEqualSlices(u8, &a, &b);
    }

    test "isR1 accepts only a byte with the sentinel bit clear" {
        try testing.expect(core.isR1(0x00));
        try testing.expect(core.isR1(0x01));
        try testing.expect(core.isR1(0x7F));
        try testing.expect(!core.isR1(0x80));
        try testing.expect(!core.isR1(0xFF));
    }

    test "cmd8SaysLegacy fires on the illegal-command bit alone" {
        try testing.expect(core.cmd8SaysLegacy(core.r1.illegal_command));
        try testing.expect(core.cmd8SaysLegacy(core.r1.illegal_command | core.r1.idle_state));
        try testing.expect(!core.cmd8SaysLegacy(core.r1.idle_state));
        try testing.expect(!core.cmd8SaysLegacy(0));
    }

    test "acmd41Done waits for the idle bit to clear" {
        try testing.expect(core.acmd41Done(0x00));
        try testing.expect(!core.acmd41Done(core.r1.idle_state));
        try testing.expect(core.acmd41Done(core.r1.erase_reset));
    }

    test "echoMatches checks the low twelve bits of the R7 echo" {
        try testing.expect(core.echoMatches(0x0000_01AA));
        // Upper bits are the card's business and must not matter.
        try testing.expect(core.echoMatches(0xFFFF_F1AA));
        try testing.expect(!core.echoMatches(0x0000_01AB));
        try testing.expect(!core.echoMatches(0x0000_00AA));
    }

    test "ocrIsHighCapacity reads the CCS bit" {
        try testing.expect(core.ocrIsHighCapacity(core.proto.ocr_ccs_bit));
        try testing.expect(core.ocrIsHighCapacity(0xC0FF_8000));
        try testing.expect(!core.ocrIsHighCapacity(0x8000_0000));
        try testing.expect(!core.ocrIsHighCapacity(0));
    }

    test "tailWord assembles four bytes big-endian" {
        try testing.expectEqual(
            @as(u32, 0x0102_0304),
            core.tailWord([4]u8{ 0x01, 0x02, 0x03, 0x04 }),
        );
        try testing.expectEqual(@as(u32, 0), core.tailWord([4]u8{ 0, 0, 0, 0 }));
        try testing.expectEqual(
            @as(u32, 0xFFFF_FFFF),
            core.tailWord([4]u8{ 0xFF, 0xFF, 0xFF, 0xFF }),
        );
    }

    test "csdToBlocks decodes a CSD v2 4 GiB card" {
        // version 1 in byte 0 bits 7:6, C_SIZE = 7679 -> (7679 + 1) * 1024.
        var csd: [16]u8 = @splat(0);
        csd[0] = 0x40;
        csd[7] = 0x00;
        csd[8] = 0x1D;
        csd[9] = 0xFF;
        try testing.expectEqual(@as(u32, 7680 * 1024), core.csdToBlocks(&csd));
    }

    test "csdToBlocks masks the CSD v2 C_SIZE MSB to six bits" {
        var csd: [16]u8 = @splat(0);
        csd[0] = 0x40;
        csd[7] = 0xFF; // only the low six bits belong to C_SIZE
        csd[8] = 0x00;
        csd[9] = 0x00;
        const c_size: u32 = 0x3F << 16;
        try testing.expectEqual((c_size + 1) << 10, core.csdToBlocks(&csd));
    }

    test "csdToBlocks decodes a CSD v1 card through the mult/blocklen product" {
        // version 0, C_SIZE = 3751, C_SIZE_MULT = 7, READ_BL_LEN = 9:
        // (3751 + 1) * 512 * 512 / 512 blocks.
        var csd: [16]u8 = @splat(0);
        csd[0] = 0x00;
        csd[5] = 0x09;
        csd[6] = 0x03;
        csd[7] = 0xA5;
        csd[8] = 0xC0;
        csd[9] = 0x03;
        csd[10] = 0x80;
        const c_size: u32 = (0x03 << 10) | (0xA5 << 2) | 0x03;
        const expected: u32 = @truncate(
            (@as(u64, c_size + 1) * @as(u64, 512) * @as(u64, 512)) / 512,
        );
        try testing.expectEqual(expected, core.csdToBlocks(&csd));
    }

    test "csdToBlocks answers zero for a reserved CSD version" {
        var csd: [16]u8 = @splat(0);
        csd[0] = 0x80; // version 2, reserved
        try testing.expectEqual(@as(u32, 0), core.csdToBlocks(&csd));
        csd[0] = 0xC0; // version 3, reserved
        try testing.expectEqual(@as(u32, 0), core.csdToBlocks(&csd));
    }

    test "csdToBlocks answers zero for an all-zero CSD v1 register" {
        // c_size 0, mult 4, block_len 1 -> 4 bytes, which is under one block.
        const csd: [16]u8 = @splat(0);
        try testing.expectEqual(@as(u32, 0), core.csdToBlocks(&csd));
    }

    test "classifyCard prefers high capacity over version" {
        try testing.expectEqual(core.CardType.sdhc, core.classifyCard(true, true));
        try testing.expectEqual(core.CardType.sdhc, core.classifyCard(false, true));
        try testing.expectEqual(core.CardType.sdv2, core.classifyCard(true, false));
        try testing.expectEqual(core.CardType.sdv1, core.classifyCard(false, false));
    }

    test "validateTransport rejects a null descriptor before a null callback" {
        try testing.expectEqual(core.err.null_ptr, core.validateTransport(null));
    }

    test "validateTransport rejects each missing callback with invalid_arg" {
        const stub = struct {
            fn setClock(_: ?*anyopaque, _: u32) u16 {
                return 0;
            }
            fn cs(_: ?*anyopaque, _: bool) u16 {
                return 0;
            }
            fn xfer(_: ?*anyopaque, _: ?[*]const u8, _: ?[*]u8, _: u32) u16 {
                return 0;
            }
        };
        const full = core.Transport{
            .set_clock = stub.setClock,
            .cs = stub.cs,
            .xfer = stub.xfer,
            .ctx = null,
        };
        try testing.expectEqual(core.err.ok, core.validateTransport(&full));

        var missing = full;
        missing.set_clock = null;
        try testing.expectEqual(core.err.invalid_arg, core.validateTransport(&missing));

        missing = full;
        missing.cs = null;
        try testing.expectEqual(core.err.invalid_arg, core.validateTransport(&missing));

        missing = full;
        missing.xfer = null;
        try testing.expectEqual(core.err.invalid_arg, core.validateTransport(&missing));
    }

    test "validateTransport accepts a null context, which is a legal value" {
        const stub = struct {
            fn setClock(_: ?*anyopaque, _: u32) u16 {
                return 0;
            }
            fn cs(_: ?*anyopaque, _: bool) u16 {
                return 0;
            }
            fn xfer(_: ?*anyopaque, _: ?[*]const u8, _: ?[*]u8, _: u32) u16 {
                return 0;
            }
        };
        const t = core.Transport{
            .set_clock = stub.setClock,
            .cs = stub.cs,
            .xfer = stub.xfer,
            .ctx = null,
        };
        try testing.expectEqual(core.err.ok, core.validateTransport(&t));
    }

    test "wakeIdleBytes rounds the spec's 74-clock floor up to whole bytes" {
        try testing.expectEqual(@as(u32, 10), core.wakeIdleBytes());
        try testing.expect(core.wakeIdleBytes() * 8 >= 74);
    }

    test "the state object starts unprobed and unbound" {
        const s = core.State{};
        try testing.expectEqual(@as(u8, @backingInt(core.CardType.unknown)), s.card_type);
        try testing.expectEqual(@as(u32, 0), s.capacity_blocks);
        try testing.expect(!s.initialized);
        try testing.expect(s.transport.xfer == null);
    }

    test "protocol budgets are the C's values" {
        try testing.expectEqual(@as(u32, 16), core.proto.max_r1_wait_bytes);
        try testing.expectEqual(@as(u32, 50_000), core.proto.max_data_token_polls);
        try testing.expectEqual(@as(u32, 100_000), core.proto.max_busy_poll_bytes);
        try testing.expectEqual(@as(u32, 1000), core.proto.max_acmd41_attempts);
        try testing.expectEqual(@as(u32, 530), core.proto.recover_flush_bytes);
        try testing.expectEqual(@as(u32, 64), core.proto.recover_idle_bytes);
        try testing.expectEqual(@as(u32, 4), core.proto.max_recover_attempts);
        try testing.expectEqual(@as(u32, 5_000_000), core.proto.max_erase_poll_bytes);
    }

    test "command wire bytes carry the spec's transmission bits" {
        try testing.expectEqual(@as(u8, 0x40), core.cmd.go_idle_state);
        try testing.expectEqual(@as(u8, 0x48), core.cmd.send_if_cond);
        try testing.expectEqual(@as(u8, 0x51), core.cmd.read_single_block);
        try testing.expectEqual(@as(u8, 0x58), core.cmd.write_single_block);
        try testing.expectEqual(@as(u8, 0x77), core.cmd.app_cmd);
        try testing.expectEqual(@as(u8, 0x7A), core.cmd.read_ocr);
        try testing.expectEqual(@as(u8, 0x69), core.cmd.acmd_sd_send_op_cond);
    }

    test "data-response classes sit behind the five-bit mask" {
        const accepted = core.data_response.accepted | 0xE0;
        try testing.expectEqual(
            core.data_response.accepted,
            accepted & core.data_response.mask,
        );
        try testing.expect(core.data_response.crc_err != core.data_response.accepted);
        try testing.expect(core.data_response.write_err != core.data_response.accepted);
    }

    // Block I/O decisions

    test "lba_to_arg passes the block number through on a block-addressed card" {
        const sdhc = @backingInt(core.CardType.sdhc);
        try testing.expectEqual(@as(u32, 0), core.lbaToArg(sdhc, 0));
        try testing.expectEqual(@as(u32, 1), core.lbaToArg(sdhc, 1));
        try testing.expectEqual(@as(u32, 0x00FF_FFFF), core.lbaToArg(sdhc, 0x00FF_FFFF));
    }

    test "lba_to_arg converts to a byte offset on a byte-addressed card" {
        for ([_]core.CardType{ .unknown, .sdv1, .sdv2 }) |kind| {
            const t = @backingInt(kind);
            try testing.expectEqual(@as(u32, 0), core.lbaToArg(t, 0));
            try testing.expectEqual(@as(u32, 512), core.lbaToArg(t, 1));
            try testing.expectEqual(@as(u32, 1024), core.lbaToArg(t, 2));
        }
    }

    test "lba_to_arg keeps the C's wrapping multiplication" {
        // Unreachable through the public API (the bounds checks run first), but
        // the C wrapped here rather than trapping, so the port must too.
        const t = @backingInt(core.CardType.sdv2);
        try testing.expectEqual(@as(u32, 0), core.lbaToArg(t, 0x0080_0000));
        try testing.expectEqual(@as(u32, 512), core.lbaToArg(t, 0x0080_0001));
    }

    test "erase_end_lba names the last block of the range" {
        try testing.expectEqual(@as(u32, 0), core.eraseEndLba(0, 1));
        try testing.expectEqual(@as(u32, 9), core.eraseEndLba(0, 10));
        try testing.expectEqual(@as(u32, 109), core.eraseEndLba(100, 10));
    }

    test "erase_end_lba wraps exactly as the C's uint32 arithmetic did" {
        try testing.expectEqual(@as(u32, 0xFFFF_FFFF), core.eraseEndLba(0, 0));
        try testing.expectEqual(@as(u32, 0xFFFF_FFFE), core.eraseEndLba(0xFFFF_FFFF, 0));
    }

    test "single-block bounds admit only an existing block" {
        try testing.expect(core.singleBlockInRange(10, 0));
        try testing.expect(core.singleBlockInRange(10, 9));
        try testing.expect(!core.singleBlockInRange(10, 10));
        try testing.expect(!core.singleBlockInRange(0, 0));
    }

    test "multi-block bounds admit a run that ends inside the card" {
        try testing.expect(core.multiBlockInRange(10, 0, 10));
        try testing.expect(core.multiBlockInRange(10, 5, 5));
        try testing.expect(!core.multiBlockInRange(10, 5, 6));
        try testing.expect(!core.multiBlockInRange(10, 10, 1));
        try testing.expect(!core.multiBlockInRange(0, 0, 1));
    }

    test "multi-block bounds cannot be defeated by an overflowing lba + count" {
        // The C subtracted on the capacity side precisely so this stays refused
        // instead of wrapping into a legal-looking range.
        try testing.expect(!core.multiBlockInRange(1000, 900, 0xFFFF_FFFF));
        try testing.expect(!core.multiBlockInRange(1000, 0xFFFF_FFF0, 0x20));
    }

    test "data-response token accepts only the spec's 0b010 verdict" {
        try testing.expect(core.dataResponseAccepted(0x05));
        // The three reserved high bits are don't-care, so a floating one still
        // reads as an accept when the low five bits say so.
        try testing.expect(core.dataResponseAccepted(0xE5));
        try testing.expect(!core.dataResponseAccepted(0x0B)); // CRC error
        try testing.expect(!core.dataResponseAccepted(0x0D)); // write error
        try testing.expect(!core.dataResponseAccepted(0xFF)); // floating bus
        try testing.expect(!core.dataResponseAccepted(0x00));
    }

    test "crc bytes go out high byte first and come back the same way" {
        try testing.expectEqual([2]u8{ 0x31, 0xC3 }, core.crcBytes(0x31C3));
        try testing.expectEqual([2]u8{ 0x00, 0x00 }, core.crcBytes(0));
        try testing.expectEqual([2]u8{ 0xFF, 0xFF }, core.crcBytes(0xFFFF));
        try testing.expectEqual(@as(u16, 0x31C3), core.crcFromBytes(0x31, 0xC3));
        try testing.expectEqual(@as(u16, 0x00FF), core.crcFromBytes(0x00, 0xFF));
    }

    test "crc round-trips through the wire byte pair" {
        var value: u32 = 0;
        while (value <= 0xFFFF) : (value += 0x111) {
            const crc: u16 = @truncate(value);
            const pair = core.crcBytes(crc);
            try testing.expectEqual(crc, core.crcFromBytes(pair[0], pair[1]));
        }
    }

    test "erase probe only claims support when the block came back all zero" {
        var block: [core.block_size]u8 = @splat(0);
        try testing.expect(core.erasedToZero(&block));
        block[core.block_size - 1] = 0xFF;
        try testing.expect(!core.erasedToZero(&block));
        block[core.block_size - 1] = 0;
        block[0] = 0x01;
        try testing.expect(!core.erasedToZero(&block));
    }

    test "erase probe treats an all-ones card as unsupported" {
        const ones: [core.block_size]u8 = @splat(0xFF);
        try testing.expect(!core.erasedToZero(&ones));
    }

    test "the fs backend refuses an lba past the 32-bit SD reach" {
        try testing.expect(core.fsLbaFits(0));
        try testing.expect(core.fsLbaFits(0xFFFF_FFFF));
        try testing.expect(!core.fsLbaFits(0x1_0000_0000));
        try testing.expect(!core.fsLbaFits(std.math.maxInt(u64)));
    }

    test "the transport factory refuses a zero PCLKA rate" {
        try testing.expect(!core.factoryPclkOk(0));
        try testing.expect(core.factoryPclkOk(1));
        try testing.expect(core.factoryPclkOk(60_000_000));
    }

    test "the io layer's C struct layouts hold on this target" {
        // The comptime asserts in the implementation do the real work; this
        // pins the sizes a reader would otherwise have to take on trust.
        try testing.expectEqual(@as(usize, 8), @sizeOf(core.SciPins));
        try testing.expectEqual(@as(usize, 12), @sizeOf(core.SciSpiCfg));
        try testing.expectEqual(@sizeOf(usize) * 5, @sizeOf(core.FsBackend));
    }
};
