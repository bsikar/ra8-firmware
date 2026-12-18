// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ssie_io.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");

const k_ssie_src_words: usize = 40;
const k_ssie_io_lit_xaa00: u32 = 0xAA00;
const k_ssie_io_lit_99: u16 = 99;
const k_ssie_io_cfg_tx_dma_channel: u8 = 0xFF;
const k_ssie_io_cfg_rx_dma_channel: u8 = 0xFF;
const k_ssie_io_stamp_ssifrdr: u32 = 0xDEAD0001;

var s_ssie_cb_count: u32 = 0;
var s_ssie_cb_last_ch: u8 = 0;
var s_ssie_cb_last_ssisr: u32 = 0;
var s_ssie_cb_last_events: u8 = 0;

var s_dma_tx_buf: [16]u32 = @splat(0);
var s_dma_rx_buf: [16]u32 = @splat(0);
var s_dma_tx_only_buf: [8]u32 = @splat(0);
var s_dma_bad_buf = [2]u32{ 1, 2 };

fn ssieRegs(ch: u8) *volatile soc.ssie.r_ssie_regs_t {
    return @ptrCast(soc.ssie.ra8_ssie(ch).?);
}

fn stubSsieCb(ctx: ?*anyopaque, channel: u8, events: u8, ssisr: u32) callconv(.c) void {
    _ = ctx;
    s_ssie_cb_count += 1;
    s_ssie_cb_last_ch = channel;
    s_ssie_cb_last_events = events;
    s_ssie_cb_last_ssisr = ssisr;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_ssie_cb_count = 0;
    s_ssie_cb_last_ch = 0;
    s_ssie_cb_last_ssisr = 0;
    s_ssie_cb_last_events = 0;
}

fn makeControllerI2sCfg() c.ra8_ssie_cfg_t {
    return .{
        .role = c.k_ra8_ssie_role_controller,
        .format = c.k_ra8_ssie_format_i2s,
        .data_word = c.k_ra8_ssie_dwl_16,
        .system_word = c.k_ra8_ssie_swl_32,
        .bclk_div = c.k_ra8_ssie_bclk_div_4,
        .use_gpt_clk = false,
        .long_frame = false,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = false,
        .tx_threshold = 0,
        .rx_threshold = 0,
    };
}

test "ssie write_sample writes SSIFTDR" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_write_sample(c.k_ra8_ssie_test_ch0, c.k_ra8_ssie_test_sample_a),
    );
    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_ssie_test_sample_a), reg.SSIFTDR);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_write_sample(c.k_ra8_ssie_test_ch_bad, 0));
}

test "ssie read_sample reads SSIFRDR" {
    prep();

    const reg = ssieRegs(c.k_ra8_ssie_test_ch1);
    reg.SSIFRDR = c.k_ra8_ssie_test_sample_b;

    var sample: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_read_sample(c.k_ra8_ssie_test_ch1, &sample));
    try std.testing.expectEqual(@as(u32, c.k_ra8_ssie_test_sample_b), sample);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_read_sample(c.k_ra8_ssie_test_ch1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_read_sample(c.k_ra8_ssie_test_ch_bad, &sample));
}

test "ssie write_buffer pumps until FIFO full" {
    prep();

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSIFSR = @as(u32, 2) << @intCast(soc.ssie.k_ra8_ssie_shift_tdc);
    var buf: [k_ssie_src_words]u32 = @splat(0);
    for (0..k_ssie_src_words) |i| {
        buf[i] = k_ssie_io_lit_xaa00 + @as(u32, @intCast(i));
    }
    var written: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_write_buffer(c.k_ra8_ssie_test_ch0, &buf, 40, &written),
    );
    try std.testing.expectEqual(@as(u16, 40), written);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_write_buffer(c.k_ra8_ssie_test_ch0, null, 1, &written));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_write_buffer(c.k_ra8_ssie_test_ch0, &buf, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_write_buffer(c.k_ra8_ssie_test_ch_bad, &buf, 1, &written));
}

test "ssie write_buffer stops when TDC reaches depth" {
    prep();
    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSIFSR = @as(u32, soc.ssie.k_ra8_ssie_fifo_depth) << @intCast(soc.ssie.k_ra8_ssie_shift_tdc);
    const buf = [4]u32{ 1, 2, 3, 4 };
    var written: u16 = k_ssie_io_lit_99;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_write_buffer(c.k_ra8_ssie_test_ch0, &buf, 4, &written));
    try std.testing.expectEqual(@as(u16, 0), written);
}

test "ssie read_buffer pumps until FIFO empty" {
    prep();

    const reg = ssieRegs(c.k_ra8_ssie_test_ch1);
    reg.SSIFSR = @as(u32, 8) << @intCast(soc.ssie.k_ra8_ssie_shift_rdc);
    reg.SSIFRDR = c.k_ra8_ssie_test_sample_b;
    var buf: [8]u32 = @splat(0);
    var read: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_read_buffer(c.k_ra8_ssie_test_ch1, &buf, 8, &read));
    try std.testing.expectEqual(@as(u16, 8), read);
    for (buf) |word| {
        try std.testing.expectEqual(@as(u32, c.k_ra8_ssie_test_sample_b), word);
    }

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_read_buffer(c.k_ra8_ssie_test_ch1, null, 1, &read));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_read_buffer(c.k_ra8_ssie_test_ch1, &buf, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_read_buffer(c.k_ra8_ssie_test_ch_bad, &buf, 1, &read));
}

test "ssie read_buffer returns 0 when RDC=0" {
    prep();
    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSIFSR = 0;
    var buf: [1]u32 = @splat(0);
    var read: u16 = k_ssie_io_lit_99;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_read_buffer(c.k_ra8_ssie_test_ch0, &buf, 1, &read));
    try std.testing.expectEqual(@as(u16, 0), read);
}

test "ssie attach_dma + detach_dma full duplex" {
    prep();

    for (0..16) |i| {
        s_dma_tx_buf[i] = @intCast(i);
    }

    const dma: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = c.k_ra8_ssie_test_dma_tx,
        .rx_dma_channel = c.k_ra8_ssie_test_dma_rx,
        .tx_buffer = &s_dma_tx_buf,
        .rx_buffer = &s_dma_rx_buf,
        .tx_samples = 16,
        .rx_samples = 16,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_detach_dma(c.k_ra8_ssie_test_ch0));
}

test "ssie attach_dma TX-only path" {
    prep();
    const dma: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = c.k_ra8_ssie_test_dma_tx,
        .rx_dma_channel = 0xFF,
        .tx_buffer = &s_dma_tx_only_buf,
        .rx_buffer = null,
        .tx_samples = 8,
        .rx_samples = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_detach_dma(c.k_ra8_ssie_test_ch0));
}

test "ssie attach_dma rejects bad descriptors" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, null));

    var dma: c.ra8_ssie_dma_cfg_t = .{
        .tx_dma_channel = k_ssie_io_cfg_tx_dma_channel,
        .rx_dma_channel = k_ssie_io_cfg_rx_dma_channel,
        .tx_buffer = null,
        .rx_buffer = null,
        .tx_samples = 0,
        .rx_samples = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma));

    dma.tx_dma_channel = c.k_ra8_ssie_test_dma_tx;
    dma.tx_samples = 4;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma));
    dma.tx_buffer = &s_dma_bad_buf;
    dma.tx_samples = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch0, &dma));

    dma.tx_samples = 4;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma(c.k_ra8_ssie_test_ch_bad, &dma));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_detach_dma(c.k_ra8_ssie_test_ch_bad));
}

test "ssie get_status decodes RDC/TDC + flags" {
    prep();

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSIFSR = c.k_ra8_ssie_test_ssifsr_demo;
    reg.SSISR = @as(u32, soc.ssie.k_ra8_ssie_mask_iirq) | @as(u32, c.k_ra8_ssie_test_ssisr_err);

    var st: c.ra8_ssie_status_t = std.mem.zeroes(c.ra8_ssie_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_get_status(c.k_ra8_ssie_test_ch0, &st));
    try std.testing.expectEqual(@as(u8, 10), st.tx_count);
    try std.testing.expectEqual(@as(u8, 5), st.rx_count);
    try std.testing.expect(st.rx_full);
    try std.testing.expect(st.tx_empty);
    try std.testing.expect(st.idle);
    try std.testing.expect(st.@"error");

    try std.testing.expect((st.events & @as(u8, c.k_ra8_ssie_evt_idle)) != 0);
    try std.testing.expect((st.events & @as(u8, c.k_ra8_ssie_evt_tx_over)) != 0);
    try std.testing.expect((st.events & @as(u8, c.k_ra8_ssie_evt_rx_over)) != 0);
    try std.testing.expect((st.events & @as(u8, c.k_ra8_ssie_evt_tx_empty)) != 0);
    try std.testing.expect((st.events & @as(u8, c.k_ra8_ssie_evt_rx_full)) != 0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_get_status(c.k_ra8_ssie_test_ch0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_get_status(c.k_ra8_ssie_test_ch_bad, &st));
}

test "ssie clear_status only touches error bits" {
    prep();

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSISR = @as(u32, soc.ssie.k_ra8_ssie_mask_iirq) | @as(u32, soc.ssie.k_ra8_ssie_mask_err_all);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_clear_status(
            c.k_ra8_ssie_test_ch0,
            @as(u32, soc.ssie.k_ra8_ssie_mask_roirq) | @as(u32, soc.ssie.k_ra8_ssie_mask_toirq) | 0x1,
        ),
    );

    const expected: u32 = @as(u32, soc.ssie.k_ra8_ssie_mask_iirq) |
        @as(u32, soc.ssie.k_ra8_ssie_mask_ruirq) |
        @as(u32, soc.ssie.k_ra8_ssie_mask_tuirq);
    try std.testing.expectEqual(expected, reg.SSISR);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_clear_status(c.k_ra8_ssie_test_ch_bad, 0));
}

test "ssie set_irq_enable updates SSICR IRQ mask" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_set_irq_enable(c.k_ra8_ssie_test_ch0, soc.ssie.k_ra8_ssie_mask_irq_all, true),
    );
    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expectEqual(@as(u32, soc.ssie.k_ra8_ssie_mask_irq_all), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_irq_all));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_set_irq_enable(c.k_ra8_ssie_test_ch0, soc.ssie.k_ra8_ssie_mask_iien, false),
    );
    try std.testing.expectEqual(@as(u32, 0), reg.SSICR & @as(u32, soc.ssie.k_ra8_ssie_mask_iien));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_set_irq_enable(c.k_ra8_ssie_test_ch_bad, 0, true),
    );
}

test "ssie attach + dispatch decodes events" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_attach_handler(stubSsieCb, @ptrFromInt(0xA1B2)));
    const reg = ssieRegs(c.k_ra8_ssie_test_ch1);
    reg.SSISR = @as(u32, c.k_ra8_ssie_test_ssisr_err) | @as(u32, soc.ssie.k_ra8_ssie_mask_tuirq);
    reg.SSIFSR = soc.ssie.k_ra8_ssie_mask_tde;

    c.ra8_ssie_dispatch(c.k_ra8_ssie_test_ch1);
    try std.testing.expectEqual(@as(u32, 1), s_ssie_cb_count);
    try std.testing.expectEqual(@as(u8, c.k_ra8_ssie_test_ch1), s_ssie_cb_last_ch);
    try std.testing.expect((s_ssie_cb_last_events & @as(u8, c.k_ra8_ssie_evt_tx_over)) != 0);
    try std.testing.expect((s_ssie_cb_last_events & @as(u8, c.k_ra8_ssie_evt_rx_over)) != 0);
    try std.testing.expect((s_ssie_cb_last_events & @as(u8, c.k_ra8_ssie_evt_tx_under)) != 0);
    try std.testing.expect((s_ssie_cb_last_events & @as(u8, c.k_ra8_ssie_evt_tx_empty)) != 0);

    c.ra8_ssie_dispatch(c.k_ra8_ssie_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 1), s_ssie_cb_count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_attach_handler(null, null));
    c.ra8_ssie_dispatch(c.k_ra8_ssie_test_ch0);
    try std.testing.expectEqual(@as(u32, 1), s_ssie_cb_count);
}

test "ssie power transition" {
    prep();

    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_enter_stop(c.k_ra8_ssie_test_ch0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_exit_stop(c.k_ra8_ssie_test_ch0));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_enter_stop(c.k_ra8_ssie_test_ch_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_exit_stop(c.k_ra8_ssie_test_ch_bad));
}

test "ssie set_fifo_threshold programmes SSISCR" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_set_fifo_threshold(c.k_ra8_ssie_test_ch0, 0x10, 0x05));
    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    try std.testing.expect((reg.SSISCR & @as(u32, soc.ssie.k_ra8_ssie_mask_tdes)) != 0);
    try std.testing.expect((reg.SSISCR & @as(u32, soc.ssie.k_ra8_ssie_mask_rdfs)) != 0);
}

test "ssie set_fifo_threshold rejects bad arguments" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_set_fifo_threshold(c.k_ra8_ssie_test_ch0, 0x40, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ssie_set_fifo_threshold(c.k_ra8_ssie_test_ch_bad, 0, 0),
    );
}

test "ssie attach_dma_pair binds tx+rx ids" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_attach_dma_pair(
            c.k_ra8_ssie_test_ch0,
            c.k_ra8_ssie_test_dma_tx,
            c.k_ra8_ssie_test_dma_rx,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_detach_dma(c.k_ra8_ssie_test_ch0));
}

test "ssie attach_dma_pair rejects all-unused / bad channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma_pair(c.k_ra8_ssie_test_ch_bad, 0, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_attach_dma_pair(c.k_ra8_ssie_test_ch0, 0xFF, 0xFF));
}

test "ssie send_iso pushes all samples" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const buf = [4]u32{ 0xAA00, 0xBB11, 0xCC22, 0xDD33 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_send_iso(c.k_ra8_ssie_test_ch0, &buf, 4));
}

test "ssie send_iso rejects null buffer / bad channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_send_iso(c.k_ra8_ssie_test_ch0, null, 1));
    const buf = [1]u32{0};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_send_iso(c.k_ra8_ssie_test_ch_bad, &buf, 1));
}

test "ssie recv_iso drains rx FIFO" {
    prep();
    const cfg = makeControllerI2sCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(c.k_ra8_ssie_test_ch0, &cfg));

    const reg = ssieRegs(c.k_ra8_ssie_test_ch0);
    reg.SSIFSR = @as(u32, 1) << @intCast(soc.ssie.k_ra8_ssie_shift_rdc);
    reg.SSIFRDR = k_ssie_io_stamp_ssifrdr;

    var out = [2]u32{ 0, 0 };
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_recv_iso(c.k_ra8_ssie_test_ch0, &out, 2, &got));
    try std.testing.expect(got <= 2);
}

test "ssie recv_iso rejects null + bad channel" {
    prep();
    var out: u32 = 0;
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_recv_iso(c.k_ra8_ssie_test_ch0, null, 1, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_recv_iso(c.k_ra8_ssie_test_ch0, &out, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ssie_recv_iso(c.k_ra8_ssie_test_ch_bad, &out, 1, &got));
}
