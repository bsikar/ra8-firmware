//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the GPT input-capture and external-event-count API.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const ch_valid: u8 = 0;
const ch_last: u8 = 13;
const ch_bad: u8 = 14;
const ch_huge: u8 = 200;

const latched_a: u32 = 0x0001ABCD;
const latched_b: u32 = 0x00027654;
const reserved: u32 = 0x80000000;
const gtwp_lock: u32 = 0x0000A501;
const bad_select: ht.Ra8GptCcrSel = 9;

fn prepCapture() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "gpt capture_configure A -> GTICASR" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_capture_configure(ch_valid, ht.ra8_gpt_ccr_a, ht.ra8_gpt_cap_src_ioca_rising),
    );
    const reg = soc.gpt.ra8_gpt(ch_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, ht.ra8_gpt_cap_src_ioca_rising), reg.?.*.GTICASR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTICBSR);
    try std.testing.expectEqual(gtwp_lock, reg.?.*.GTWP);
}

test "gpt capture_configure B -> GTICBSR" {
    prepCapture();

    const mask: u32 = @as(u32, ht.ra8_gpt_cap_src_iocb_falling) | @as(u32, ht.ra8_gpt_cap_src_elc_a);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_capture_configure(ch_last, ht.ra8_gpt_ccr_b, mask),
    );
    const reg = soc.gpt.ra8_gpt(ch_last);
    try std.testing.expectEqual(mask, reg.?.*.GTICBSR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTICASR);
}

test "gpt capture_configure none clears GTICASR" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_capture_configure(ch_valid, ht.ra8_gpt_ccr_a, ht.ra8_gpt_cap_src_ioca_rising),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_capture_configure(ch_valid, ht.ra8_gpt_ccr_a, ht.ra8_gpt_cap_src_none),
    );
    const reg = soc.gpt.ra8_gpt(ch_valid);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTICASR);
}

test "gpt capture_configure bad channel" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpt_capture_configure(ch_bad, ht.ra8_gpt_ccr_a, ht.ra8_gpt_cap_src_ioca_rising),
    );
}

test "gpt capture_read A/B returns latched GTCNT" {
    prepCapture();

    const reg = soc.gpt.ra8_gpt(ch_valid);
    reg.?.*.GTCCR[0] = latched_a;
    reg.?.*.GTCCR[1] = latched_b;

    var value_a: u32 = 0;
    var value_b: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_capture_read(ch_valid, ht.ra8_gpt_ccr_a, &value_a));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_capture_read(ch_valid, ht.ra8_gpt_ccr_b, &value_b));
    try std.testing.expectEqual(latched_a, value_a);
    try std.testing.expectEqual(latched_b, value_b);
}

test "gpt capture_read arg guards" {
    prepCapture();

    var value: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpt_capture_read(ch_valid, ht.ra8_gpt_ccr_a, null),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpt_capture_read(ch_huge, ht.ra8_gpt_ccr_a, &value),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_capture_read(ch_valid, bad_select, &value),
    );
}

test "gpt event_count_configure -> GTUPSR/GTDNSR" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_event_count_configure(
            ch_valid,
            ht.ra8_gpt_cnt_src_ioca_rising,
            ht.ra8_gpt_cnt_src_ioca_falling,
        ),
    );
    const reg = soc.gpt.ra8_gpt(ch_valid);
    try std.testing.expectEqual(@as(u32, ht.ra8_gpt_cnt_src_ioca_rising), reg.?.*.GTUPSR);
    try std.testing.expectEqual(@as(u32, ht.ra8_gpt_cnt_src_ioca_falling), reg.?.*.GTDNSR);
    try std.testing.expectEqual(gtwp_lock, reg.?.*.GTWP);
}

test "gpt event_count_configure none clears GTUPSR/GTDNSR" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_event_count_configure(
            ch_valid,
            ht.ra8_gpt_cnt_src_gtetrga_rising,
            ht.ra8_gpt_cnt_src_gtetrgb_falling,
        ),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_event_count_configure(
            ch_valid,
            ht.ra8_gpt_cnt_src_none,
            ht.ra8_gpt_cnt_src_none,
        ),
    );
    const reg = soc.gpt.ra8_gpt(ch_valid);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTUPSR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTDNSR);
}

test "gpt event_count_configure bad channel" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpt_event_count_configure(
            ch_bad,
            ht.ra8_gpt_cnt_src_gtetrga_rising,
            ht.ra8_gpt_cnt_src_none,
        ),
    );
}

test "gpt capture_configure MC/DC: which>B || mask&~valid" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_capture_configure(ch_valid, ht.ra8_gpt_ccr_a, ht.ra8_gpt_cap_src_ioca_rising),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_capture_configure(ch_valid, bad_select, ht.ra8_gpt_cap_src_ioca_rising),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_capture_configure(ch_valid, ht.ra8_gpt_ccr_a, reserved),
    );
}

test "gpt event_count_configure MC/DC: up&~valid || down&~valid" {
    prepCapture();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_event_count_configure(
            ch_valid,
            ht.ra8_gpt_cnt_src_ioca_rising,
            ht.ra8_gpt_cnt_src_ioca_falling,
        ),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_event_count_configure(
            ch_valid,
            reserved,
            ht.ra8_gpt_cnt_src_ioca_falling,
        ),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_event_count_configure(
            ch_valid,
            ht.ra8_gpt_cnt_src_ioca_rising,
            reserved,
        ),
    );
}
