//! Tests for the clean-room RAR reader and CBR comic backend, ported from
//! `apps/shared_libs/fw_comic/tests/src/test_rar.c`.

const std = @import("std");
const c = @import("fw_comic");
const rfl = @import("rar_fixture_layout.zig");
const cf = @import("comic_fixture.zig");

const TrImg = struct {
    name: []const u8 = "",
    w: u16 = 0,
    h: u16 = 0,
    seed: u8 = 0,
    png: [cf.cf_png_max]u8 = @splat(0),
    plen: usize = 0,
};

var s_imgs: [rfl.k_tr_img_count]TrImg = @splat(.{});
var s_arc: [rfl.k_tr_arc_cap]u8 = @splat(0);
var s_arc_size: usize = 0;
var g_fetched: u64 = 0;

fn trRead(ctx: ?*anyopaque, off: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    _ = ctx;
    if (off >= @as(u64, s_arc_size)) return 0;
    const avail: u64 = @as(u64, s_arc_size) - off;
    const n: usize = if (len > avail) @intCast(avail) else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    const start: usize = @intCast(off);
    @memcpy(dst[0..n], s_arc[start..][0..n]);
    g_fetched += n;
    return n;
}

fn trFind(name: []const u8) ?*const TrImg {
    for (&s_imgs) |*im| {
        if (std.mem.eql(u8, im.name, name)) return im;
    }
    return null;
}

fn trVint(out: []u8, v: u64) usize {
    var i: usize = 0;
    var value = v;
    while (true) {
        const b: u8 = @truncate(value & rfl.k_t_vint_payload_mask);
        value >>= rfl.k_t_vint_shift;
        if (value != 0) {
            out[i] = b | rfl.k_t_vint_more_flag;
            i += 1;
        } else {
            out[i] = b;
            i += 1;
            break;
        }
    }
    return i;
}

fn tr5File(out: []u8, name: []const u8, data: []const u8, cinfo: u64, is_dir: bool) usize {
    var body: [rfl.k_tr_body_max]u8 = @splat(0);
    var b: usize = 0;
    const has_data = data.len > 0;
    const hflags: u64 = if (has_data) 2 else 0;
    const fflags: u64 = if (is_dir) 1 else 0;
    b += trVint(body[b..], 2);
    b += trVint(body[b..], hflags);
    if (has_data) {
        b += trVint(body[b..], data.len);
    }
    b += trVint(body[b..], fflags);
    b += trVint(body[b..], data.len);
    b += trVint(body[b..], 0);
    b += trVint(body[b..], cinfo);
    b += trVint(body[b..], 0);
    b += trVint(body[b..], name.len);
    @memcpy(body[b..][0..name.len], name);
    b += name.len;

    var p: usize = 4;
    p += trVint(out[p..], b);
    @memcpy(out[p..][0..b], body[0..b]);
    p += b;
    if (has_data) {
        @memcpy(out[p..][0..data.len], data);
        p += data.len;
    }
    return p;
}

fn tr5Simple(out: []u8, htype: u64) usize {
    var body: [16]u8 = @splat(0);
    var b: usize = 0;
    b += trVint(body[b..], htype);
    b += trVint(body[b..], 0);
    b += trVint(body[b..], 0);
    var p: usize = 4;
    p += trVint(out[p..], b);
    @memcpy(out[p..][0..b], body[0..b]);
    p += b;
    return p;
}

fn trLe16(p: []u8, v: u16) void {
    std.mem.writeInt(u16, p[0..2], v, .little);
}

fn trLe32(p: []u8, v: u32) void {
    std.mem.writeInt(u32, p[0..4], v, .little);
}

fn tr4File(out: []u8, name: []const u8, data: []const u8) usize {
    const head: usize = 32 + name.len;
    trLe16(out[0..2], 0);
    out[2] = @intCast(rfl.k_t_r4_type_file);
    trLe16(out[3..5], rfl.k_t_r4_flag_long);
    trLe16(out[rfl.k_t_r4_off_head_size..][0..2], @intCast(head));
    trLe32(out[rfl.k_t_r4_off_pack_size..][0..4], @intCast(data.len));
    trLe32(out[rfl.k_t_r4_off_unp_size..][0..4], @intCast(data.len));
    out[rfl.k_t_r4_off_host_os] = 0;
    trLe32(out[16..20], 0);
    trLe32(out[rfl.k_t_r4_off_ftime..][0..4], 0);
    out[rfl.k_t_r4_off_unp_ver] = @intCast(rfl.k_t_r4_unp_ver_20);
    out[rfl.k_t_r4_off_method] = @intCast(rfl.k_t_r4_method_store);
    trLe16(out[rfl.k_t_r4_off_name_size..][0..2], @intCast(name.len));
    trLe32(out[rfl.k_t_r4_off_attr..][0..4], 0);
    @memcpy(out[32..][0..name.len], name);
    @memcpy(out[head..][0..data.len], data);
    return head + data.len;
}

fn tr4Main(out: []u8) usize {
    trLe16(out[0..2], 0);
    out[2] = @intCast(rfl.k_t_r4_type_main);
    trLe16(out[3..5], 0);
    trLe16(out[rfl.k_t_r4_off_head_size..][0..2], rfl.k_t_r4_main_hdr_len);
    @memset(out[rfl.k_tr_off_high_pos_av..][0..rfl.k_tr_len_high_pos_av], 0);
    return rfl.k_t_r4_main_hdr_len;
}

fn tr4End(out: []u8) usize {
    trLe16(out[0..2], 0);
    out[2] = @intCast(rfl.k_t_r4_type_end);
    trLe16(out[3..5], 0);
    trLe16(out[rfl.k_t_r4_off_head_size..][0..2], rfl.k_t_r4_end_hdr_len);
    return rfl.k_t_r4_end_hdr_len;
}

fn trBuildImgs() !void {
    s_imgs[0] = .{ .name = "img01.png", .w = 6, .h = 4, .seed = 1 };
    s_imgs[1] = .{ .name = "img02.png", .w = 8, .h = rfl.k_t_img2_h, .seed = 2 };
    s_imgs[2] = .{ .name = "img03.png", .w = 4, .h = rfl.k_t_img3_h, .seed = 3 };
    s_imgs[3] = .{ .name = "sub/img04.png", .w = rfl.k_t_img4_w, .h = 6, .seed = 4 };
    for (&s_imgs) |*im| {
        im.plen = cf.cfMakePng(im.w, im.h, im.seed, &im.png);
        try std.testing.expect(im.plen > 0);
    }
}

var s_filler: [rfl.k_tr_filler]u8 = @splat(0);

fn trBuildRar5() !void {
    try trBuildImgs();
    for (0..s_filler.len) |i| {
        s_filler[i] = @truncate((i * rfl.k_t_filler_stride) + (i >> 3));
    }
    const k_sig = [8]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00 };
    var p: usize = 0;
    @memcpy(s_arc[p..][0..k_sig.len], &k_sig);
    p += k_sig.len;
    p += tr5Simple(s_arc[p..], 1);
    p += tr5File(s_arc[p..], "filler.dat", &s_filler, 0, false);
    p += tr5File(s_arc[p..], s_imgs[1].name, s_imgs[1].png[0..s_imgs[1].plen], 0, false);
    p += tr5File(s_arc[p..], s_imgs[0].name, s_imgs[0].png[0..s_imgs[0].plen], 0, false);
    p += tr5File(s_arc[p..], "emptydir/", &.{}, 0, true);
    p += tr5File(s_arc[p..], s_imgs[2].name, s_imgs[2].png[0..s_imgs[2].plen], 0, false);
    p += tr5File(s_arc[p..], s_imgs[3].name, s_imgs[3].png[0..s_imgs[3].plen], 0, false);
    p += tr5Simple(s_arc[p..], rfl.k_t_r5_type_end);
    s_arc_size = p;
}

fn trBuildRar4() !void {
    try trBuildImgs();
    const k_sig = [7]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00 };
    var p: usize = 0;
    @memcpy(s_arc[p..][0..k_sig.len], &k_sig);
    p += k_sig.len;
    p += tr4Main(s_arc[p..]);
    p += tr4File(s_arc[p..], s_imgs[1].name, s_imgs[1].png[0..s_imgs[1].plen]);
    p += tr4File(s_arc[p..], s_imgs[0].name, s_imgs[0].png[0..s_imgs[0].plen]);
    p += tr4End(s_arc[p..]);
    s_arc_size = p;
}

test "rar: signature version detection" {
    var rar: c.fw_rar_t = .{};

    try trBuildRar5();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_rar_open(&rar, trRead, null, s_arc_size));
    try std.testing.expectEqual(c.k_ra8_rar_ver_5, rar.version);

    try trBuildRar4();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_rar_open(&rar, trRead, null, s_arc_size));
    try std.testing.expectEqual(c.k_ra8_rar_ver_4, rar.version);

    const k_junk = "PK\x03\x04 this is a zip, not a rar\x00";
    @memcpy(s_arc[0..k_junk.len], k_junk);
    s_arc_size = k_junk.len;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_rar_open(&rar, trRead, null, s_arc_size));
    try std.testing.expectEqual(c.k_ra8_rar_ver_none, rar.version);

    s_arc_size = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_rar_open(&rar, trRead, null, s_arc_size));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_rar_open(null, trRead, null, 16));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_rar_open(&rar, null, null, 16));
}

fn trCheckPage(comic: *c.comic_t, i: u32, name: []const u8) !void {
    var nb: [rfl.k_tr_name_buf]u8 = @splat(0);
    var nl: u16 = 0;
    var raw: u64 = 0;
    var ex: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_info(comic, i, &nb, nb.len, &nl, &raw, &ex));
    try std.testing.expectEqualStrings(name, nb[0..nl]);
    try std.testing.expectEqual(@as(u8, 1), ex);
    const src = trFind(name).?;
    var buf: [cf.cf_png_max]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_read(comic, i, &buf, buf.len, &got));
    try std.testing.expectEqual(src.plen, got);
    try std.testing.expectEqualSlices(u8, src.png[0..got], buf[0..got]);
    try std.testing.expect(cf.cfDecodeOk(buf[0..got], @intCast(src.w), @intCast(src.h)));
}

test "comic cbr5: sorted pages extract + decode" {
    try trBuildRar5();
    s_arc[s_arc_size] = 0xA5;
    s_arc_size += 1;
    var comic: c.comic_t = .{};
    var pages: [rfl.k_tr_page_cap]c.comic_page_t = @splat(.{});
    var names: [rfl.k_tr_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, trRead, null, s_arc_size, &pages, rfl.k_tr_page_cap, &names, names.len),
    );
    try std.testing.expectEqual(c.k_comic_kind_cbr, c.comic_kind(&comic));
    try std.testing.expectEqual(@as(u32, rfl.k_tr_img_count), c.comic_page_count(&comic));

    try trCheckPage(&comic, 0, "img01.png");
    try trCheckPage(&comic, 1, "img02.png");
    try trCheckPage(&comic, 2, "img03.png");
    try trCheckPage(&comic, 3, "sub/img04.png");

    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

test "comic cbr4: sorted pages extract + decode" {
    try trBuildRar4();
    var comic: c.comic_t = .{};
    var pages: [rfl.k_tr_page_cap]c.comic_page_t = @splat(.{});
    var names: [rfl.k_tr_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, trRead, null, s_arc_size, &pages, rfl.k_tr_page_cap, &names, names.len),
    );
    try std.testing.expectEqual(c.k_comic_kind_cbr, c.comic_kind(&comic));
    try std.testing.expectEqual(@as(u32, 2), c.comic_page_count(&comic));
    try trCheckPage(&comic, 0, "img01.png");
    try trCheckPage(&comic, 1, "img02.png");
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

test "comic cbr: bounded-RAM open (member data never read)" {
    try trBuildRar5();
    g_fetched = 0;
    var comic: c.comic_t = .{};
    var pages: [rfl.k_tr_page_cap]c.comic_page_t = @splat(.{});
    var names: [rfl.k_tr_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.comic_open(&comic, trRead, null, s_arc_size, &pages, rfl.k_tr_page_cap, &names, names.len),
    );
    try std.testing.expect(g_fetched < rfl.k_tr_filler);
    try std.testing.expect(rfl.k_tr_filler < s_arc_size);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));
}

test "rar: extract_stored guards" {
    try trBuildRar5();
    var rar: c.fw_rar_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_rar_open(&rar, trRead, null, s_arc_size));

    var buf: [cf.cf_png_max]u8 = @splat(0);
    var got: usize = 0;
    const store: c.fw_rar_entry_t = .{
        .is_file = 1,
        .is_dir = 0,
        .method = c.k_ra8_rar_method_store,
        .data_off = 0,
        .pack_size = 4,
        .unp_size = 4,
    };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_rar_extract_stored(null, &store, &buf, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_rar_extract_stored(&rar, null, &buf, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_rar_extract_stored(&rar, &store, null, buf.len, &got));

    var dir = store;
    dir.is_dir = 1;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_rar_extract_stored(&rar, &dir, &buf, buf.len, &got));

    var comp = store;
    comp.method = c.k_ra8_rar_method_compressed;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_rar_extract_stored(&rar, &comp, &buf, buf.len, &got));

    var big = store;
    big.unp_size = 4;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.fw_rar_extract_stored(&rar, &big, &buf, 1, &got));

    var unopened: c.fw_rar_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_rar_extract_stored(&unopened, &store, &buf, buf.len, &got));
}

const k_tr_sig5 = [8]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00 };
const k_tr_sig4 = [7]u8{ 0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00 };

fn trPut5(block: []const u8) void {
    @memcpy(s_arc[0..k_tr_sig5.len], &k_tr_sig5);
    @memcpy(s_arc[k_tr_sig5.len..][0..block.len], block);
    s_arc_size = k_tr_sig5.len + block.len;
}

fn trPut4(block: []const u8) void {
    @memcpy(s_arc[0..k_tr_sig4.len], &k_tr_sig4);
    @memcpy(s_arc[k_tr_sig4.len..][0..block.len], block);
    s_arc_size = k_tr_sig4.len + block.len;
}

fn trOpenArc() !c.fw_rar_t {
    var rar: c.fw_rar_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_rar_open(&rar, trRead, null, s_arc_size));
    return rar;
}

test "rar5: header truncation sweep" {
    const k_block = [_]u8{
        0x00, 0x00, 0x00, 0x00,
        0x13, 0x02, 0x00, 0x06,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
        0x03, 0x61, 0x62, 0x63,
    };
    trPut5(&k_block);
    const full = s_arc_size;
    var nb: [rfl.k_tr_name_buf]u8 = @splat(0);
    for (k_tr_sig5.len + 1..full + 1) |sz| {
        s_arc_size = sz;
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        const r = c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out);
        try std.testing.expect((r == c.k_ra8_ok) or (r == c.k_ra8_err_validation_failed));
    }
}

test "rar5: extra/data-size, overlong, and offset-wrap vint legs" {
    var nb: [rfl.k_tr_name_buf]u8 = @splat(0);

    const k_extra = [_]u8{ 0, 0, 0, 0, 0x03, 0x02, 0x01 };
    trPut5(&k_extra);
    {
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        try std.testing.expectEqual(
            c.k_ra8_err_validation_failed,
            c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out),
        );
    }

    const k_data = [_]u8{ 0, 0, 0, 0, 0x03, 0x02, 0x02 };
    trPut5(&k_data);
    {
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        try std.testing.expectEqual(
            c.k_ra8_err_validation_failed,
            c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out),
        );
    }

    const k_overlong = [_]u8{ 0, 0, 0, 0, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80 };
    trPut5(&k_overlong);
    {
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        try std.testing.expectEqual(
            c.k_ra8_err_validation_failed,
            c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out),
        );
    }

    var k_wrap: [16]u8 = @splat(0);
    const vlen = trVint(k_wrap[4..], 0xFFFFFFFFFFFFFFF2);
    try std.testing.expectEqual(@as(usize, 10), vlen);
    k_wrap[4 + vlen] = 0x01;
    k_wrap[rfl.k_t_r5_off_hdr_flags + vlen] = 0x00;
    trPut5(k_wrap[0 .. 6 + vlen]);
    {
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        try std.testing.expectEqual(
            c.k_ra8_err_validation_failed,
            c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out),
        );
    }
}

test "rar4: header truncation sweep" {
    const k_data = [4]u8{ 1, 2, 3, 4 };
    const blen = tr4File(s_arc[k_tr_sig4.len..], "a.png", &k_data);
    @memcpy(s_arc[0..k_tr_sig4.len], &k_tr_sig4);
    const full = k_tr_sig4.len + blen;
    var nb: [rfl.k_tr_name_buf]u8 = @splat(0);
    for (k_tr_sig4.len + 1..full + 1) |sz| {
        s_arc_size = sz;
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        const r = c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out);
        try std.testing.expect((r == c.k_ra8_ok) or (r == c.k_ra8_err_validation_failed));
    }
}

test "rar4: sub-minimum head size + LARGE 64-bit size wrap" {
    var nb: [rfl.k_tr_name_buf]u8 = @splat(0);

    const k_badhs = [_]u8{ 0, 0, 0x74, 0, 0, 0x03, 0x00, 0, 0, 0, 0, 0, 0 };
    trPut4(&k_badhs);
    {
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        try std.testing.expectEqual(
            c.k_ra8_err_validation_failed,
            c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out),
        );
    }

    const k_large = [_]u8{
        0,    0,    0x74, 0x00, 0x01, 0x28, 0x00,
        0xD8, 0xFF, 0xFF, 0xFF, 0,    0,    0,
        0,    0,    0,    0,    0,    0,    0,
        0,    0,    0,    0,    0x30, 0,    0,
        0,    0,    0,    0,    0xFF, 0xFF, 0xFF,
        0xFF, 0,    0,    0,    0,
    };
    trPut4(&k_large);
    {
        var rar = try trOpenArc();
        var out: c.fw_rar_entry_t = .{};
        try std.testing.expectEqual(
            c.k_ra8_err_validation_failed,
            c.fw_rar_next(&rar, rar.first_off, &nb, nb.len, &out),
        );
    }
}

test "rar: name buffer NULL / zero-capacity guards" {
    const k_data = [4]u8{ 1, 2, 3, 4 };
    const blen = tr4File(s_arc[k_tr_sig4.len..], "a.png", &k_data);
    @memcpy(s_arc[0..k_tr_sig4.len], &k_tr_sig4);
    s_arc_size = k_tr_sig4.len + blen;
    var rar = try trOpenArc();
    var out: c.fw_rar_entry_t = .{};

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_rar_next(&rar, rar.first_off, null, 0, &out));
    try std.testing.expectEqual(@as(u8, 1), out.is_file);
    try std.testing.expectEqual(@as(u16, 0), out.name_len);

    var b2: [4]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_rar_next(&rar, rar.first_off, &b2, 0, &out));
    try std.testing.expectEqual(@as(u16, 0), out.name_len);
}

test "rar: open short-sig, next guards, extract overrun / short-read" {
    var nb: [rfl.k_tr_name_buf]u8 = @splat(0);
    var out: c.fw_rar_entry_t = .{};

    @memcpy(s_arc[0..rfl.k_tr_len_signature], k_tr_sig5[0..rfl.k_tr_len_signature]);
    s_arc_size = rfl.k_t_short_arc_len;
    var rar: c.fw_rar_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_rar_open(&rar, trRead, null, 100));

    var unopened: c.fw_rar_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_rar_next(&unopened, 0, &nb, nb.len, &out));

    try trBuildRar5();
    var good = try trOpenArc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_rar_next(&good, s_arc_size, &nb, nb.len, &out));

    @memcpy(s_arc[0..k_tr_sig5.len], &k_tr_sig5);
    s_arc_size = rfl.k_t_backing_len;
    var big: c.fw_rar_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_rar_open(&big, trRead, null, 1000));
    var buf: [rfl.k_t_extract_buf]u8 = @splat(0);
    var got: usize = 0;

    const nonfile: c.fw_rar_entry_t = .{ .is_file = 0 };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_rar_extract_stored(&big, &nonfile, &buf, buf.len, &got));

    const overrun: c.fw_rar_entry_t = .{
        .is_file = 1,
        .is_dir = 0,
        .method = c.k_ra8_rar_method_store,
        .data_off = rfl.k_t_off_overrun,
        .pack_size = rfl.k_t_member_len,
        .unp_size = rfl.k_t_member_len,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_rar_extract_stored(&big, &overrun, &buf, buf.len, &got));

    const shortread: c.fw_rar_entry_t = .{
        .is_file = 1,
        .is_dir = 0,
        .method = c.k_ra8_rar_method_store,
        .data_off = rfl.k_t_off_shortread,
        .pack_size = rfl.k_t_backing_len,
        .unp_size = rfl.k_t_backing_len,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_rar_extract_stored(&big, &shortread, &buf, buf.len, &got));
    try std.testing.expectEqual(@as(usize, 0), got);
}

fn trOpen(comic: *c.comic_t, pages: []c.comic_page_t, names: []u8) c.ra8_err_t {
    return c.comic_open(comic, trRead, null, s_arc_size, pages.ptr, rfl.k_tr_page_cap, names.ptr, rfl.k_tr_name_cap);
}

test "comic cbr: name-sort length tiebreak + no-image not_found" {
    const k_one = [1]u8{0};

    var p: usize = 0;
    @memcpy(s_arc[p..][0..k_tr_sig5.len], &k_tr_sig5);
    p += k_tr_sig5.len;
    p += tr5Simple(s_arc[p..], 1);
    p += tr5File(s_arc[p..], "a.png", &k_one, 0, false);
    p += tr5File(s_arc[p..], "a.png.png", &k_one, 0, false);
    p += tr5File(s_arc[p..], "a.png", &k_one, 0, false);
    p += tr5File(s_arc[p..], "b.png", &k_one, 0, false);
    p += tr5Simple(s_arc[p..], rfl.k_t_r5_type_end);
    s_arc_size = p;

    var comic: c.comic_t = .{};
    var pages: [rfl.k_tr_page_cap]c.comic_page_t = @splat(.{});
    var names: [rfl.k_tr_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, trOpen(&comic, &pages, &names));
    try std.testing.expectEqual(@as(u32, 4), c.comic_page_count(&comic));
    var nb: [rfl.k_tr_name_buf]u8 = @splat(0);
    var nl: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_page_info(&comic, 0, &nb, nb.len, &nl, null, null));
    try std.testing.expectEqualStrings("a.png", nb[0..nl]);
    try std.testing.expectEqual(c.k_ra8_ok, c.comic_close(&comic));

    p = 0;
    @memcpy(s_arc[p..][0..k_tr_sig5.len], &k_tr_sig5);
    p += k_tr_sig5.len;
    p += tr5Simple(s_arc[p..], 1);
    p += tr5File(s_arc[p..], "notes.txt", &k_one, 0, false);
    p += tr5Simple(s_arc[p..], rfl.k_t_r5_type_end);
    s_arc_size = p;

    var comic2: c.comic_t = .{};
    var pages2: [rfl.k_tr_page_cap]c.comic_page_t = @splat(.{});
    var names2: [rfl.k_tr_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_not_found, trOpen(&comic2, &pages2, &names2));
}
