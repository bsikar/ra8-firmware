//! CBR facade tests: RAR5 compressed-page parity + RAR4 unsupported, ported from
//! `apps/shared_libs/comic/tests/src/test_rar5_archive.c`.

const std = @import("std");
const c = @import("c");
const rar5_fix = @import("rar5_enc_fixture.zig").forC(c);
const cf = @import("comic_fixture.zig");

const av_off_high_pos_av: usize = 7;
const av_len_high_pos_av: usize = 6;

const t_r4_off_head_size: usize = 5;
const t_r4_off_pack_size: usize = 7;
const t_r4_off_unp_size: usize = 11;
const t_r4_off_host_os: usize = 15;
const t_r4_off_ftime: usize = 20;
const t_r4_off_unp_ver: usize = 24;
const t_r4_off_method: usize = 25;
const t_r4_off_name_size: usize = 26;
const t_r4_off_attr: usize = 28;

const t_r4_type_main: u8 = 0x73;
const t_r4_type_file: u8 = 0x74;
const t_r4_flag_long: u16 = 0x8000;
const t_r4_unp_ver_20: u8 = 20;
const t_r4_method_comp: u8 = 0x33;
const t_r4_main_hdr_len: u16 = 13;

const t_r5_type_end: u64 = 5;
const t_vint_payload_mask: u64 = 0x7F;
const t_vint_shift: u6 = 7;
const t_vint_more_flag: u8 = 0x80;

const t_hdr_body_cap: usize = 256;
const t_name_arena: usize = 1024;
const t_extract_buf: usize = 64;

fn avVint(out: []u8, v: u64) usize {
    var i: usize = 0;
    var value = v;
    while (true) {
        const b: u8 = @truncate(value & t_vint_payload_mask);
        value >>= t_vint_shift;
        if (value != 0) {
            out[i] = b | t_vint_more_flag;
            i += 1;
        } else {
            out[i] = b;
            i += 1;
            break;
        }
    }
    return i;
}

fn av5File(out: []u8, name: []const u8, data: []const u8, unp: u64, method: u32) usize {
    var body: [t_hdr_body_cap]u8 = @splat(0);
    var b: usize = 0;
    const has_data = data.len > 0;
    const hflags: u64 = if (has_data) 2 else 0;
    const cinfo: u64 = @as(u64, method) << 7;
    b += avVint(body[b..], 2);
    b += avVint(body[b..], hflags);
    if (has_data) {
        b += avVint(body[b..], data.len);
    }
    b += avVint(body[b..], 0);
    b += avVint(body[b..], unp);
    b += avVint(body[b..], 0);
    b += avVint(body[b..], cinfo);
    b += avVint(body[b..], 0);
    b += avVint(body[b..], name.len);
    @memcpy(body[b..][0..name.len], name);
    b += name.len;

    var p: usize = 4;
    p += avVint(out[p..], b);
    @memcpy(out[p..][0..b], body[0..b]);
    p += b;
    if (has_data) {
        @memcpy(out[p..][0..data.len], data);
        p += data.len;
    }
    return p;
}

fn av5Simple(out: []u8, htype: u64) usize {
    var body: [8]u8 = @splat(0);
    var b: usize = 0;
    b += avVint(body[b..], htype);
    b += avVint(body[b..], 0);
    b += avVint(body[b..], 0);
    var p: usize = 4;
    p += avVint(out[p..], b);
    @memcpy(out[p..][0..b], body[0..b]);
    p += b;
    return p;
}

var s_farc: [rar5_fix.k_arc_cap]u8 = @splat(0);
var s_farc_len: usize = 0;
var s_fpages: [16]c.comic_page_t = @splat(.{});
var s_fnames: [t_name_arena]u8 = @splat(0);

fn farcRead(ctx: ?*anyopaque, off: u64, dst: ?*anyopaque, len: usize) callconv(.c) usize {
    _ = ctx;
    var s: rar5_fix.buf_src_t = .{ .data = &s_farc[0], .len = s_farc_len };
    return rar5_fix.buf_read(&s, off, dst, len);
}

test "comic cbr: RAR5-compressed page == STORE page (parity)" {
    var png: [cf.cf_png_max]u8 = @splat(0);
    const plen = cf.cfMakePng(7, 5, 9, &png);
    try std.testing.expect(plen > 0);
    var packed_buf: [rar5_fix.k_pk_cap]u8 = @splat(0);
    const pklen = rar5_fix.enc_all_literal(&png[0], plen, &packed_buf[0], packed_buf.len);

    const sig = [8]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00 };
    var p: usize = 0;
    @memcpy(s_farc[p..][0..sig.len], &sig);
    p += sig.len;
    p += av5Simple(s_farc[p..], 1);
    p += av5File(s_farc[p..], "page.png", packed_buf[0..pklen], plen, 1);
    p += av5Simple(s_farc[p..], t_r5_type_end);
    s_farc_len = p;

    var comic: c.comic_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, farcRead, null, s_farc_len, &s_fpages[0], s_fpages.len, &s_fnames[0], s_fnames.len),
    );
    try std.testing.expectEqual(c.k_comic_kind_cbr, c.comic_kind(&comic));
    try std.testing.expectEqual(@as(u32, 1), c.comic_page_count(&comic));
    var nl: u16 = 0;
    var raw: u64 = 0;
    var ex: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_info(&comic, 0, null, 0, &nl, &raw, &ex));
    try std.testing.expectEqual(@as(u8, 1), ex);
    try std.testing.expectEqual(@as(u64, plen), raw);

    var obuf: [cf.cf_png_max]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(&comic, 0, &obuf[0], obuf.len, &got));
    try std.testing.expectEqual(plen, got);
    try std.testing.expectEqualSlices(u8, png[0..plen], obuf[0..plen]);
    try std.testing.expect(cf.cfDecodeOk(obuf[0..got], 7, 5));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

fn a4Le16(p: []u8, v: u16) void {
    std.mem.writeInt(u16, p[0..2], v, .little);
}

fn a4Le32(p: []u8, v: u32) void {
    std.mem.writeInt(u32, p[0..4], v, .little);
}

fn a4File(out: []u8, name: []const u8, data: []const u8, method: u8) usize {
    const head: usize = 32 + name.len;
    a4Le16(out[0..2], 0);
    out[2] = t_r4_type_file;
    a4Le16(out[3..5], t_r4_flag_long);
    a4Le16(out[t_r4_off_head_size..][0..2], @intCast(head));
    a4Le32(out[t_r4_off_pack_size..][0..4], @intCast(data.len));
    a4Le32(out[t_r4_off_unp_size..][0..4], @intCast(data.len));
    out[t_r4_off_host_os] = 0;
    a4Le32(out[16..20], 0);
    a4Le32(out[t_r4_off_ftime..][0..4], 0);
    out[t_r4_off_unp_ver] = t_r4_unp_ver_20;
    out[t_r4_off_method] = method;
    a4Le16(out[t_r4_off_name_size..][0..2], @intCast(name.len));
    a4Le32(out[t_r4_off_attr..][0..4], 0);
    @memcpy(out[32..][0..name.len], name);
    @memcpy(out[head..][0..data.len], data);
    return head + data.len;
}

fn a4Main(out: []u8) usize {
    a4Le16(out[0..2], 0);
    out[2] = t_r4_type_main;
    a4Le16(out[3..5], 0);
    a4Le16(out[t_r4_off_head_size..][0..2], t_r4_main_hdr_len);
    @memset(out[av_off_high_pos_av..][0..av_len_high_pos_av], 0);
    return t_r4_main_hdr_len;
}

test "comic cbr: RAR4-compressed page unsupported" {
    const sig = [7]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00 };
    const data = [8]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var p: usize = 0;
    @memcpy(s_farc[p..][0..sig.len], &sig);
    p += sig.len;
    p += a4Main(s_farc[p..]);
    p += a4File(s_farc[p..], "page.png", &data, t_r4_method_comp);
    s_farc_len = p;

    var comic: c.comic_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, farcRead, null, s_farc_len, &s_fpages[0], s_fpages.len, &s_fnames[0], s_fnames.len),
    );
    try std.testing.expectEqual(c.k_comic_kind_cbr, c.comic_kind(&comic));
    try std.testing.expectEqual(@as(u32, 1), c.comic_page_count(&comic));
    var nl: u16 = 0;
    var raw: u64 = 0;
    var ex: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_info(&comic, 0, null, 0, &nl, &raw, &ex));
    try std.testing.expectEqual(@as(u8, 0), ex);
    var obuf: [t_extract_buf]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.comic_page_read(&comic, 0, &obuf[0], obuf.len, &got));
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

fn extractDispatchGuards(
    rar: *const c.ra8_rar_t,
    store: *const c.ra8_rar_entry_t,
    obuf: []u8,
) !void {
    var got: usize = 0;

    var none = rar.*;
    none.version = c.k_ra8_rar_ver_none;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_rar_extract(&none, store, obuf.ptr, obuf.len, &rar5_fix.s_state, &got),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rar_extract(null, store, obuf.ptr, obuf.len, &rar5_fix.s_state, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rar_extract(rar, null, obuf.ptr, obuf.len, &rar5_fix.s_state, &got),
    );
}

test "rar: extract dispatch (store / compressed / guards)" {
    const bytes = [16]u8{ 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25 };
    var src: rar5_fix.buf_src_t = .{ .data = &bytes[0], .len = bytes.len };
    const rar: c.ra8_rar_t = .{
        .read = rar5_fix.buf_read,
        .ctx = &src,
        .size = bytes.len,
        .first_off = 0,
        .version = c.k_ra8_rar_ver_5,
    };
    var obuf: [t_extract_buf]u8 = @splat(0);
    var got: usize = 0;

    const store: c.ra8_rar_entry_t = .{
        .is_file = 1,
        .is_dir = 0,
        .method = c.k_ra8_rar_method_store,
        .data_off = 0,
        .pack_size = 8,
        .unp_size = 8,
    };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rar_extract(&rar, &store, &obuf[0], obuf.len, &rar5_fix.s_state, &got),
    );
    try std.testing.expectEqual(@as(usize, 8), got);
    try std.testing.expectEqualSlices(u8, bytes[0..8], obuf[0..8]);

    var nonfile = store;
    nonfile.is_file = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_rar_extract(&rar, &nonfile, &obuf[0], obuf.len, &rar5_fix.s_state, &got),
    );

    var dir = store;
    dir.is_dir = 1;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_rar_extract(&rar, &dir, &obuf[0], obuf.len, &rar5_fix.s_state, &got),
    );

    var comp = store;
    comp.method = c.k_ra8_rar_method_compressed;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rar_extract(&rar, &comp, &obuf[0], obuf.len, null, &got),
    );

    var r4 = rar;
    r4.version = c.k_ra8_rar_ver_4;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_rar_extract(&r4, &comp, &obuf[0], obuf.len, &rar5_fix.s_state, &got),
    );

    try extractDispatchGuards(&rar, &store, &obuf);
}
