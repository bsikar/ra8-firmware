//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig-native tests for the `ra8_sdmmc_spi` core ABI membrane and the card
//! identification sequence, driven over the scripted fake transport in
//! `sd_fake.zig`. They pin the command order, the CS discipline around each
//! command, the bounded polls, and the published card type and capacity.

const std = @import("std");
const abi = @import("abi");
const testing = std.testing;
const fake = @import("sd_fake.zig");

comptime {
    _ = @import("sd_fake.zig");
}

const Card = fake.Card;
const bind = fake.bind;
const idle = fake.idle;
const err_ok = fake.err_ok;
const err_invalid_arg = fake.err_invalid_arg;
const err_hw_init_failed = fake.err_hw_init_failed;
const err_hw_timeout = fake.err_hw_timeout;
const err_protocol_error = fake.err_protocol_error;
const err_null_ptr = fake.err_null_ptr;
const err_transport = fake.err_transport;
const bindResponder = fake.bindResponder;
const cardSetClock = fake.cardSetClock;
const cardCs = fake.cardCs;
const cardXfer = fake.cardXfer;

test "crc7 and crc16 are reachable through the C ABI" {
    const frame = [_]u8{ 0x40, 0, 0, 0, 0 };
    try testing.expectEqual(@as(u8, 0x4A), abi.ra8_sdmmc_spi_crc7(&frame, 5));
    const data = "123456789";
    try testing.expectEqual(@as(u16, 0x31C3), abi.ra8_sdmmc_spi_crc16(data.ptr, data.len));
    try testing.expectEqual(@as(u8, 0), abi.ra8_sdmmc_spi_crc7(null, 5));
    try testing.expectEqual(@as(u16, 0), abi.ra8_sdmmc_spi_crc16(null, 5));
}

test "run_init_sequence identifies an SDHC card and publishes its capacity" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    bindResponder(&card);

    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expectEqual(
        @as(u8, @backingInt(abi.CardType.sdhc)),
        abi.g_sdmmc_spi_state.card_type,
    );
    try testing.expectEqual(@as(u32, 7680 * 1024), abi.g_sdmmc_spi_state.capacity_blocks);
    // The sequence never publishes initialized itself; the I/O half does.
    try testing.expect(!abi.g_sdmmc_spi_state.initialized);
    // ACMD41 for a v2 card carries the HCS bit.
    try testing.expectEqual(@as(u32, 0x4000_0000), card.last_acmd41_arg);
}

test "run_init_sequence wakes the card, opens with CMD0 and ends with CS released" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    bindResponder(&card);

    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    // The wake sequence is a CS release followed by ten idle bytes, so the
    // first command byte on the bus is CMD0 at index 11.
    try testing.expect(!card.cs_log.items[0]);
    try testing.expectEqual(@as(u8, 0x40), card.tx_log.items[11]);
    try testing.expect(!card.cs_log.items[card.cs_log.items.len - 1]);
}

test "a card whose CMD0 answer is not idle-state is retried then refused" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.cmd0_r1 = 0x05;
    bindResponder(&card);

    try testing.expectEqual(err_protocol_error, abi.priv_sdmmc_spi_run_init_sequence());
    // Four recovery attempts, each moving CS more than once.
    try testing.expect(card.cs_calls > 8);
}

test "a card that never answers R1 at all times out" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.answers_r1 = false;
    bindResponder(&card);
    try testing.expectEqual(err_hw_timeout, abi.priv_sdmmc_spi_run_init_sequence());
}

test "run_init_sequence answers protocol_error on a mismatched CMD8 echo" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.cmd8_echo = 0x0000_01AB;
    bindResponder(&card);
    try testing.expectEqual(err_protocol_error, abi.priv_sdmmc_spi_run_init_sequence());
}

test "a v1 card that rejects CMD8 skips the OCR read and drops the HCS bit" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.cmd8_r1 = 0x05; // illegal command: this is a v1.x card
    bindResponder(&card);

    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expectEqual(@as(u32, 0), card.last_acmd41_arg);
    try testing.expectEqual(
        @as(u8, @backingInt(abi.CardType.sdv1)),
        abi.g_sdmmc_spi_state.card_type,
    );
}

test "a v2 card with CCS clear classifies as standard capacity" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.ocr = 0x8000_0000; // busy bit only, no CCS
    bindResponder(&card);

    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expectEqual(
        @as(u8, @backingInt(abi.CardType.sdv2)),
        abi.g_sdmmc_spi_state.card_type,
    );
}

test "ACMD41 is retried until the idle bit clears" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.acmd41_ready_on = 5;
    bindResponder(&card);

    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expectEqual(@as(u32, 5), card.acmd41_calls);
}

test "a card that stays busy through the ACMD41 budget fails init" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.acmd41_ready_on = 0; // never ready
    bindResponder(&card);

    try testing.expectEqual(err_hw_init_failed, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expectEqual(@as(u32, 1000), card.acmd41_calls);
}

test "run_init_sequence rejects a CSD that decodes to zero blocks" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.csd = @splat(0);
    bindResponder(&card);

    try testing.expectEqual(err_protocol_error, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expectEqual(@as(u32, 0), abi.g_sdmmc_spi_state.capacity_blocks);
}

test "a non-zero CMD9 response byte is a protocol error, not a capacity" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.cmd9_r1 = 0x04;
    bindResponder(&card);
    try testing.expectEqual(err_protocol_error, abi.priv_sdmmc_spi_run_init_sequence());
}

test "a non-zero CMD16 response byte refuses the card after CSD decoding" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.cmd16_r1 = 0x40;
    bindResponder(&card);
    try testing.expectEqual(err_protocol_error, abi.priv_sdmmc_spi_run_init_sequence());
    // The capacity is only published once SET_BLOCKLEN succeeds.
    try testing.expectEqual(@as(u32, 0), abi.g_sdmmc_spi_state.capacity_blocks);
}

test "a CSD v1 card publishes the mult/blocklen capacity" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.cmd8_r1 = 0x05;
    var csd: [16]u8 = @splat(0);
    csd[5] = 0x09;
    csd[6] = 0x03;
    csd[7] = 0xA5;
    csd[8] = 0xC0;
    csd[9] = 0x03;
    csd[10] = 0x80;
    card.csd = csd;
    bindResponder(&card);

    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expect(abi.g_sdmmc_spi_state.capacity_blocks > 0);
}

test "the R3/R7 tail falls back to byte-at-a-time when the bulk read fails" {
    var card = Card.init(testing.allocator);
    defer card.deinit();
    card.fail_bulk_reads = true; // every tx == null transfer is refused
    bindResponder(&card);

    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expectEqual(
        @as(u8, @backingInt(abi.CardType.sdhc)),
        abi.g_sdmmc_spi_state.card_type,
    );
}

test "the state object survives a rebind with a fresh transport" {
    var first = Card.init(testing.allocator);
    defer first.deinit();
    bindResponder(&first);
    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    const first_bytes = first.bytes_clocked;
    try testing.expect(first_bytes > 0);

    var second = Card.init(testing.allocator);
    defer second.deinit();
    bindResponder(&second);
    try testing.expectEqual(err_ok, abi.priv_sdmmc_spi_run_init_sequence());
    try testing.expect(second.bytes_clocked > 0);
    try testing.expectEqual(first_bytes, first.bytes_clocked);
}

test "only CMD9 and CMD16 failures log, and they log under the SDSPI tag" {
    fake.log_lines = 0;

    // A probe that fails before CMD9 logs nothing at all.
    var first = Card.init(testing.allocator);
    defer first.deinit();
    first.answers_r1 = false;
    first.respond = true;
    bind(&first);
    _ = abi.priv_sdmmc_spi_run_init_sequence();
    try testing.expectEqual(@as(u32, 0), fake.log_lines);

    // A CSD that decodes to zero blocks logs the message then the code.
    var second = Card.init(testing.allocator);
    defer second.deinit();
    second.csd = @splat(0);
    second.respond = true;
    bind(&second);
    _ = abi.priv_sdmmc_spi_run_init_sequence();
    try testing.expectEqual(@as(u32, 2), fake.log_lines);
    try testing.expectEqualStrings("SDSPI", std.mem.span(fake.last_tag));
    try testing.expectEqual(@as(u32, err_protocol_error), fake.last_value);

    // A SET_BLOCKLEN refusal logs its own message under the same tag.
    var third = Card.init(testing.allocator);
    defer third.deinit();
    third.cmd16_r1 = 0x40;
    third.respond = true;
    bind(&third);
    fake.log_lines = 0;
    _ = abi.priv_sdmmc_spi_run_init_sequence();
    try testing.expectEqual(@as(u32, 2), fake.log_lines);
    try testing.expectEqualStrings("SDSPI", std.mem.span(fake.last_tag));
}
