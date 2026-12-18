// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_cnecc_cov.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ra8_cnecc_cov_inst_first: u8 = 0;
const k_ra8_cnecc_cov_inst_last: u8 = 1;
const k_ra8_cnecc_cov_addr_a: u16 = 0x11;
const k_ra8_cnecc_cov_addr_b: u16 = 0x22;
const k_ra8_cnecc_cov_prio: u8 = 5;

const k_ra8_cnecc_cov_ram_base: u32 = c.k_ra8_board_sram_base;
const k_ra8_cnecc_cov_ram_len: u32 = 16;
const k_ra8_cnecc_cov_word0: u32 = 0xDEADBEEF;
const k_ra8_cnecc_cov_word1: u32 = 0xCAFEBABE;
const k_ra8_cnecc_cov_word2: u32 = 0x12345678;
const k_ra8_cnecc_cov_word3: u32 = 0x9ABCDEF0;
const k_ra8_cnecc_cov_ecc_flip: u32 = 0x000000FF;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_isr_init();
}

fn makeDefaultCfg() hal.cnecc.Config {
    return .{
        .instances = .{
            .{ .correct_1bit = true, .irq_1bit = true, .irq_2bit = true, .enable = true },
            .{ .correct_1bit = true, .irq_1bit = true, .irq_2bit = true, .enable = true },
        },
    };
}

fn covDummyIsr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

fn covSeedSource() void {
    const words: [*]volatile u32 = @ptrFromInt(k_ra8_cnecc_cov_ram_base);
    words[0] = k_ra8_cnecc_cov_word0;
    words[1] = k_ra8_cnecc_cov_word1;
    words[2] = k_ra8_cnecc_cov_word2;
    words[3] = k_ra8_cnecc_cov_word3;
}

test "cnecc open brings up both instances with defaults" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_open());

    var i: u8 = k_ra8_cnecc_cov_inst_first;
    while (i <= k_ra8_cnecc_cov_inst_last) : (i += 1) {
        const reg = soc.cnecc.ra8_cnecc(i);
        try std.testing.expect(reg != null);
        try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ecervf) != 0);
        try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1edic) != 0);
        try std.testing.expect((reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec2edic) != 0);
        try std.testing.expectEqual(@as(u32, 0), reg.?.EC710CTL & soc.cnecc.k_ra8_cnecc_mask_ec1ecp);
    }
}

test "cnecc compute returns a stable CRC over mapped SRAM" {
    prep();
    covSeedSource();

    var ecc_a: u32 = 0;
    var ecc_b: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_compute(k_ra8_cnecc_cov_ram_base, k_ra8_cnecc_cov_ram_len, &ecc_a));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_compute(k_ra8_cnecc_cov_ram_base, k_ra8_cnecc_cov_ram_len, &ecc_b));
    try std.testing.expectEqual(ecc_a, ecc_b);
    try std.testing.expect(ecc_a != 0);
}

test "cnecc compute rejects null/zero/misaligned/short args" {
    prep();
    var ecc: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_compute(k_ra8_cnecc_cov_ram_base, k_ra8_cnecc_cov_ram_len, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_compute(0, k_ra8_cnecc_cov_ram_len, &ecc));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_compute(k_ra8_cnecc_cov_ram_base + 1, k_ra8_cnecc_cov_ram_len, &ecc));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_compute(k_ra8_cnecc_cov_ram_base, 2, &ecc));
}

test "cnecc verify accepts the computed tag and rejects a flipped one" {
    prep();
    covSeedSource();

    var ecc: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_compute(k_ra8_cnecc_cov_ram_base, k_ra8_cnecc_cov_ram_len, &ecc));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_verify(k_ra8_cnecc_cov_ram_base, k_ra8_cnecc_cov_ram_len, ecc));
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        hal.cnecc.ra8_cnecc_verify(k_ra8_cnecc_cov_ram_base, k_ra8_cnecc_cov_ram_len, ecc ^ k_ra8_cnecc_cov_ecc_flip),
    );
}

test "cnecc verify propagates null, alignment, and length errors" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.cnecc.ra8_cnecc_verify(0, k_ra8_cnecc_cov_ram_len, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_verify(k_ra8_cnecc_cov_ram_base + 1, k_ra8_cnecc_cov_ram_len, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.cnecc.ra8_cnecc_verify(k_ra8_cnecc_cov_ram_base, 2, 0));
}

test "cnecc exit_standby zeroes an attached BBR counter mirror" {
    prep();
    const cfg = makeDefaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_init(&cfg));

    var mirror0 = std.mem.zeroes(hal.cnecc.Counters);
    var mirror1 = std.mem.zeroes(hal.cnecc.Counters);
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_set_counter_mirror(k_ra8_cnecc_cov_inst_first, &mirror0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_set_counter_mirror(k_ra8_cnecc_cov_inst_last, &mirror1));

    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_cov_inst_first, false, k_ra8_cnecc_cov_addr_a);
    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_cov_inst_first, true, k_ra8_cnecc_cov_addr_a);
    hal.cnecc.ra8_cnecc_dispatch_overflow(k_ra8_cnecc_cov_inst_first);
    hal.cnecc.ra8_cnecc_dispatch(k_ra8_cnecc_cov_inst_last, true, k_ra8_cnecc_cov_addr_b);
    try std.testing.expectEqual(@as(u32, 1), mirror0.one_bit_count);
    try std.testing.expectEqual(@as(u32, 1), mirror0.two_bit_count);
    try std.testing.expectEqual(@as(u32, 1), mirror0.overflow_count);
    try std.testing.expectEqual(@as(u32, 1), mirror1.two_bit_count);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_enter_standby());
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_exit_standby());

    try std.testing.expectEqual(@as(u32, 0), mirror0.one_bit_count);
    try std.testing.expectEqual(@as(u32, 0), mirror0.two_bit_count);
    try std.testing.expectEqual(@as(u32, 0), mirror0.overflow_count);
    try std.testing.expectEqual(@as(u32, 0), mirror1.two_bit_count);

    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_set_counter_mirror(k_ra8_cnecc_cov_inst_first, null));
    try std.testing.expectEqual(c.k_ra8_ok, hal.cnecc.ra8_cnecc_set_counter_mirror(k_ra8_cnecc_cov_inst_last, null));
}

test "cnecc attach_isr rolls back CAN0 when CAN1 registration fails" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_isr_register(soc.elc.k_ra8_elc_event_can1_mram_eri, covDummyIsr, null, k_ra8_cnecc_cov_prio, null),
    );

    try std.testing.expectEqual(c.k_ra8_err_exists, hal.cnecc.ra8_cnecc_attach_isr(k_ra8_cnecc_cov_prio));

    var slot_can0: u16 = c.k_ra8_isr_slot_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_lookup_slot(soc.elc.k_ra8_elc_event_can0_mram_eri, &slot_can0));
    try std.testing.expectEqual(c.k_ra8_isr_slot_none, slot_can0);

    var slot_can1: u16 = c.k_ra8_isr_slot_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_lookup_slot(soc.elc.k_ra8_elc_event_can1_mram_eri, &slot_can1));
    try std.testing.expect(slot_can1 != c.k_ra8_isr_slot_none);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_unregister(soc.elc.k_ra8_elc_event_can1_mram_eri));
}
