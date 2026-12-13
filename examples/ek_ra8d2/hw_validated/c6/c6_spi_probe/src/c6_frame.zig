//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hand-decoded esp-hosted payload header for the ESP32-C6 SPI probe.

const con = @import("c6_console.zig");

pub const k_c6_proto_buf_size: usize = 1600;
pub const k_c6_proto_hdr_size: u16 = 12;
const k_c6_proto_payload_max: u16 = 1588;
pub const k_c6_if_max: u8 = 8;
const k_c6_dummy_if_num: u8 = 0x0F;
const k_c6_fmt_hex_byte: u8 = 2;
const k_c6_fmt_hex_word: u8 = 4;
const k_c6_probe_dump_bytes: usize = 32;

pub const k_c6_frame_garbage: u8 = 0;
pub const k_c6_frame_idle: u8 = 1;
pub const k_c6_frame_data: u8 = 2;
pub const k_c6_frame_bad_csum: u8 = 3;

pub const C6Hdr = extern struct {
    if_type: u8 = 0,
    if_num: u8 = 0,
    flags: u8 = 0,
    len: u16 = 0,
    offset: u16 = 0,
    checksum: u16 = 0,
    seq_num: u16 = 0,
    throttle: u8 = 0,
    pkt_type: u8 = 0,
    computed: u16 = 0,
};

fn internalLe16(buf: [*]const u8, off_lo: usize) u16 {
    return @as(u16, buf[off_lo]) | (@as(u16, buf[off_lo + 1]) << 8);
}

pub export fn c6_probe_checksum(buf_opt: ?[*]const u8, count: u16) callconv(.c) u16 {
    const buf = buf_opt orelse return 0;
    const capped = @min(count, k_c6_proto_buf_size);
    var sum: u16 = 0;
    for (0..capped) |i| {
        if (i == 6 or i == 7) continue;
        sum +%= buf[i];
    }
    return sum;
}

pub export fn c6_probe_decode_header(buf_opt: ?[*]const u8, out_opt: ?*C6Hdr) callconv(.c) void {
    const buf = buf_opt orelse return;
    const out = out_opt orelse return;
    const iface = buf[0];
    out.if_type = iface & 0x0F;
    out.if_num = (iface >> 4) & 0x0F;
    out.flags = buf[1];
    out.len = internalLe16(buf, 2);
    out.offset = internalLe16(buf, 4);
    out.checksum = internalLe16(buf, 6);
    out.seq_num = internalLe16(buf, 8);
    out.throttle = buf[10] & 0x03;
    out.pkt_type = buf[11];
    out.computed = 0;
    if (out.offset == k_c6_proto_hdr_size and out.len <= k_c6_proto_payload_max) {
        out.computed = c6_probe_checksum(buf, out.offset + out.len);
    }
}

pub export fn c6_probe_classify(h_opt: ?*const C6Hdr) callconv(.c) u8 {
    const h = h_opt orelse return k_c6_frame_garbage;
    if (h.if_type == k_c6_if_max and h.if_num == k_c6_dummy_if_num and h.len == 0) return k_c6_frame_idle;
    if (h.offset != k_c6_proto_hdr_size) return k_c6_frame_garbage;
    if (h.len == 0 or h.len > k_c6_proto_payload_max) return k_c6_frame_garbage;
    if (h.if_type >= k_c6_if_max) return k_c6_frame_garbage;
    return if (h.computed == h.checksum) k_c6_frame_data else k_c6_frame_bad_csum;
}

pub export fn c6_probe_print_header(h_opt: ?*const C6Hdr) callconv(.c) void {
    const h = h_opt orelse return;
    con.c6_probe_puts("    hdr if_type=");
    con.c6_probe_put_u32(h.if_type);
    con.c6_probe_puts(" if_num=");
    con.c6_probe_put_u32(h.if_num);
    con.c6_probe_puts(" flags=0x");
    con.c6_probe_put_hex(h.flags, k_c6_fmt_hex_byte);
    con.c6_probe_puts(" len=");
    con.c6_probe_put_u32(h.len);
    con.c6_probe_puts(" offset=");
    con.c6_probe_put_u32(h.offset);
    con.c6_probe_puts(" csum=0x");
    con.c6_probe_put_hex(h.checksum, k_c6_fmt_hex_word);
    con.c6_probe_puts(" calc=0x");
    con.c6_probe_put_hex(h.computed, k_c6_fmt_hex_word);
    con.c6_probe_puts(" seq=");
    con.c6_probe_put_u32(h.seq_num);
    con.c6_probe_puts(" pkt=0x");
    con.c6_probe_put_hex(h.pkt_type, k_c6_fmt_hex_byte);
    con.c6_probe_puts("\r\n");
}

pub export fn c6_probe_dump_payload(buf_opt: ?[*]const u8, len: u16) callconv(.c) void {
    const buf = buf_opt orelse return;
    if (len == 0) return;
    const shown = @min(len, k_c6_probe_dump_bytes);
    con.c6_probe_puts("    payload");
    for (0..shown) |i| {
        con.c6_probe_puts(" ");
        con.c6_probe_put_hex(buf[k_c6_proto_hdr_size + i], k_c6_fmt_hex_byte);
    }
    con.c6_probe_puts("\r\n");
}
