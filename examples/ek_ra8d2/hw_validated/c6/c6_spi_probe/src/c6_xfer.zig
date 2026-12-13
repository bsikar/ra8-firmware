//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full 1600-byte esp-hosted transactions over Pmod1 SCI2 Simple-SPI.

const con = @import("c6_console.zig");
const frm = @import("c6_frame.zig");
const sb = @import("c6_sideband.zig");

const Ra8SciSpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclk_hz: u32 = 0,
    mode: u8 = 0,
    lsb_first: bool = false,
};

const k_ra8_ok: u16 = 0;
const k_ra8_level_low: u8 = 0;
const k_ra8_level_high: u8 = 1;
const k_ra8_psel_sci_async: u8 = 0x04;
const k_ra8_board_pmod1_sci_channel: u8 = 2;
const k_ra8_board_pmod1_spi_cs: u16 = 0x0804;
const k_ra8_board_pmod1_spi_copi: u16 = 0x0801;
const k_ra8_board_pmod1_spi_cipo: u16 = 0x0802;
const k_ra8_board_pmod1_spi_sck: u16 = 0x0803;

const k_c6_probe_sck_hz: u32 = 1_000_000;
const k_c6_probe_cs_hold_ms: u32 = 2;
const k_c6_probe_settle_ms: u32 = 20;
const k_c6_probe_hs_poll_max: usize = 100;
const k_c6_probe_hs_poll_ms: u32 = 5;
const k_c6_probe_xfer_per_mode: usize = 4;
const k_c6_probe_gap_ms: u32 = 100;

extern fn ra8_pin_interface_default() callconv(.c) *const sb.Ra8PinInterface;
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, tag: [*:0]const u8) callconv(.c) u16;
extern fn ra8_sci_spi_init(channel: u8, cfg: *const Ra8SciSpiCfg) callconv(.c) u16;
extern fn ra8_sci_spi_deinit(channel: u8) callconv(.c) u16;
extern fn ra8_sci_spi_xfer(channel: u8, tx: [*]const u8, rx: [*]u8, len: u32) callconv(.c) u16;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

var s_c6_tx: [frm.k_c6_proto_buf_size]u8 = @splat(0);
var s_c6_rx: [frm.k_c6_proto_buf_size]u8 = @splat(0);

fn internalFillIdleTx() void {
    @memset(&s_c6_tx, 0);
    @memset(&s_c6_rx, 0);
    s_c6_tx[0] = frm.k_c6_if_max;
}

fn internalCs(level: u8) void {
    const pins = ra8_pin_interface_default();
    _ = pins.write(pins.ctx, k_ra8_board_pmod1_spi_cs, level);
    ra8_delay_ms(k_c6_probe_cs_hold_ms);
}

fn internalSampleReady(s: *const sb.C6SidebandSample, hs_idx: u8) bool {
    if (hs_idx < sb.k_c6_sb_count) return s.level[hs_idx] != 0;
    for (s.level) |lv| {
        if (lv != 0) return true;
    }
    return false;
}

fn internalWaitReady(hs_idx: u8) bool {
    for (0..k_c6_probe_hs_poll_max) |_| {
        var s = sb.C6SidebandSample{};
        sb.c6_probe_sample_sideband(&s);
        if (internalSampleReady(&s, hs_idx)) return true;
        ra8_delay_ms(k_c6_probe_hs_poll_ms);
    }
    return false;
}

fn internalTransfer(pre: *sb.C6SidebandSample, mid: *sb.C6SidebandSample, post: *sb.C6SidebandSample) u16 {
    internalFillIdleTx();
    sb.c6_probe_sample_sideband(pre);
    internalCs(k_ra8_level_low);
    var err = ra8_sci_spi_xfer(k_ra8_board_pmod1_sci_channel, &s_c6_tx, &s_c6_rx, frm.k_c6_proto_hdr_size);
    sb.c6_probe_sample_sideband(mid);
    if (err == k_ra8_ok) {
        err = ra8_sci_spi_xfer(
            k_ra8_board_pmod1_sci_channel,
            s_c6_tx[frm.k_c6_proto_hdr_size..].ptr,
            s_c6_rx[frm.k_c6_proto_hdr_size..].ptr,
            frm.k_c6_proto_buf_size - frm.k_c6_proto_hdr_size,
        );
    }
    internalCs(k_ra8_level_high);
    ra8_delay_ms(k_c6_probe_settle_ms);
    sb.c6_probe_sample_sideband(post);
    return err;
}

fn internalReportFrame(st: *sb.C6ProbeStats) u8 {
    var hdr = frm.C6Hdr{};
    frm.c6_probe_decode_header(&s_c6_rx, &hdr);
    frm.c6_probe_print_header(&hdr);
    const kind = frm.c6_probe_classify(&hdr);
    if (kind == frm.k_c6_frame_idle) {
        st.idle_frames +%= 1;
        con.c6_probe_puts("    frame: idle filler from the C6\r\n");
    } else if (kind == frm.k_c6_frame_data) {
        st.data_frames +%= 1;
        con.c6_probe_puts("    frame: data, checksum ok\r\n");
        frm.c6_probe_dump_payload(&s_c6_rx, hdr.len);
    } else if (kind == frm.k_c6_frame_bad_csum) {
        st.bad_csum_frames +%= 1;
        con.c6_probe_puts("    frame: header sane, checksum mismatch\r\n");
        frm.c6_probe_dump_payload(&s_c6_rx, hdr.len);
    } else {
        con.c6_probe_puts("    frame: no esp-hosted structure\r\n");
    }
    return kind;
}

fn internalOneXfer(index: u32, hs_idx: u8, st: *sb.C6ProbeStats) u8 {
    con.c6_probe_puts("  xfer ");
    con.c6_probe_put_u32(index);
    con.c6_probe_puts("\r\n");
    if (!internalWaitReady(hs_idx)) {
        con.c6_probe_puts("    skipped: no side-band pin asserted\r\n");
        return frm.k_c6_frame_garbage;
    }
    var pre = sb.C6SidebandSample{};
    var mid = sb.C6SidebandSample{};
    var post = sb.C6SidebandSample{};
    const err = internalTransfer(&pre, &mid, &post);
    st.attempts +%= 1;
    sb.c6_probe_print_sideband("    pre ", &pre);
    sb.c6_probe_print_sideband("    mid ", &mid);
    sb.c6_probe_print_sideband("    post", &post);
    sb.c6_probe_vote(&pre, &mid, &post, st);
    if (err != k_ra8_ok) {
        con.c6_probe_puts("    spi transfer error\r\n");
        return frm.k_c6_frame_garbage;
    }
    return internalReportFrame(st);
}

pub export fn c6_probe_spi_pins_init() callconv(.c) u16 {
    var err = ra8_pfs_route_peripheral(k_ra8_board_pmod1_spi_sck, k_ra8_psel_sci_async, "c6probe.sck");
    if (err != k_ra8_ok) return err;
    err = ra8_pfs_route_peripheral(k_ra8_board_pmod1_spi_cipo, k_ra8_psel_sci_async, "c6probe.cipo");
    if (err != k_ra8_ok) return err;
    err = ra8_pfs_route_peripheral(k_ra8_board_pmod1_spi_copi, k_ra8_psel_sci_async, "c6probe.copi");
    if (err != k_ra8_ok) return err;
    const pins = ra8_pin_interface_default();
    return pins.output_init(pins.ctx, k_ra8_board_pmod1_spi_cs, k_ra8_level_high);
}

pub export fn c6_probe_sweep_mode(mode: u8, pclka_hz: u32, st_opt: ?*sb.C6ProbeStats, hs_opt: ?*u8) callconv(.c) bool {
    const st = st_opt orelse return false;
    const hs_idx = hs_opt orelse return false;
    const cfg = Ra8SciSpiCfg{
        .baud_hz = k_c6_probe_sck_hz,
        .pclk_hz = pclka_hz,
        .mode = mode,
        .lsb_first = false,
    };
    con.c6_probe_puts("c6_probe: spi mode=");
    con.c6_probe_put_u32(mode);
    con.c6_probe_puts(" sck_hz=");
    con.c6_probe_put_u32(k_c6_probe_sck_hz);
    con.c6_probe_puts("\r\n");
    if (ra8_sci_spi_init(k_ra8_board_pmod1_sci_channel, &cfg) != k_ra8_ok) {
        con.c6_probe_puts("c6_probe: sci spi init failed\r\n");
        return false;
    }
    var decoded = false;
    for (0..k_c6_probe_xfer_per_mode) |i| {
        const kind = internalOneXfer(@intCast(i + 1), hs_idx.*, st);
        if (kind == frm.k_c6_frame_idle or kind == frm.k_c6_frame_data) decoded = true;
        hs_idx.* = sb.c6_probe_best(&st.hs_vote, @intCast(sb.k_c6_sb_count), sb.k_c6_probe_min_votes);
        ra8_delay_ms(k_c6_probe_gap_ms);
    }
    _ = ra8_sci_spi_deinit(k_ra8_board_pmod1_sci_channel);
    return decoded;
}
