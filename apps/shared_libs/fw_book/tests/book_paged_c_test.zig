//! Equivalence tests for the paged book accessor mode, ported from
//! `apps/shared_libs/fw_book/tests/src/test_book_paged.c`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
const k_ra8_err_range_check_failed = fw_core.err.k_ra8_err_range_check_failed;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_err_hw_timeout = fw_core.err.k_ra8_err_hw_timeout;
const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
const fw_mem = @import("fw_mem");

const pb_long_run_chars: u32 = 253;
const pb_node_ch2_h1_text: u32 = 7;
const pb_node_ch2_para_text: u32 = 9;
const pb_node_ch2_section: u32 = 5;
const pb_node_count: u32 = 10;
const pb_name_cap: usize = 64;

const pb_long_strings_cap: usize = 1024;
const pb_strings_cap: usize = 320;
const pb_render_cap: usize = 512;

const crc32_init: u32 = 0xFFFFFFFF;
const crc32_poly_reflected: u32 = 0xEDB88320;

fn pbookCrc32(data: []const u8) u32 {
    var crc: u32 = crc32_init;
    for (data) |byte| {
        crc ^= byte;
        for (0..8) |_| {
            const mask: u32 = if ((crc & 1) != 0) 0xFFFFFFFF else 0;
            crc = (crc >> 1) ^ (crc32_poly_reflected & mask);
        }
    }
    return crc ^ crc32_init;
}

const PBook = extern struct {
    hdr: fw_book.BookHeader = .{},
    chapters: [2]fw_book.BookChapter = @splat(.{}),
    nodes: [pb_node_count]fw_book.BookNode = @splat(.{}),
    attrs: [1]fw_book.BookAttr = @splat(.{}),
    stylesheets: [1]fw_book.BookStylesheet = @splat(.{}),
    images: [1]fw_book.BookImage = @splat(.{}),
    strings: [pb_strings_cap]u8 = @splat(0),
};

fn pbookIntern(b: *PBook, cur: *u32, s: []const u8) u32 {
    const off = cur.*;
    @memcpy(b.strings[off..][0..s.len], s);
    b.strings[off + s.len] = 0;
    cur.* += @as(u32, @intCast(s.len + 1));
    return off;
}

fn pbookFillHeader(b: *PBook) void {
    b.* = .{};
    @memcpy(b.hdr.magic[0..8], "RABOOK1\x00");
    b.hdr.format_version = fw_book.k_book_format_version;
    b.hdr.total_size = @sizeOf(PBook);

    b.hdr.chapter_count = 2;
    b.hdr.chapter_off = @offsetOf(PBook, "chapters");
    b.hdr.node_count = pb_node_count;
    b.hdr.node_off = @offsetOf(PBook, "nodes");
    b.hdr.attr_count = 1;
    b.hdr.attr_off = @offsetOf(PBook, "attrs");
    b.hdr.stylesheet_count = 1;
    b.hdr.stylesheet_off = @offsetOf(PBook, "stylesheets");
    b.hdr.image_count = 1;
    b.hdr.image_off = @offsetOf(PBook, "images");
    b.hdr.string_off = @offsetOf(PBook, "strings");
    b.hdr.string_size = @sizeOf(@TypeOf(b.strings));
    b.hdr.image_pool_off = @offsetOf(PBook, "strings");
    b.hdr.image_pool_size = 0;
}

fn pbookElem(name_off: u32, first_child: u32, next_sibling: u32) fw_book.BookNode {
    return .{
        .kind = fw_book.k_book_node_element,
        .name_off = name_off,
        .first_child = first_child,
        .next_sibling = next_sibling,
    };
}

fn pbookText(text_off: u32) fw_book.BookNode {
    return .{
        .kind = fw_book.k_book_node_text,
        .text_off = text_off,
        .first_child = fw_book.k_book_nil,
        .next_sibling = fw_book.k_book_nil,
    };
}

fn pbookSetup(b: *PBook) void {
    pbookFillHeader(b);

    var cur: u32 = 0;
    b.strings[cur] = 0;
    cur = 1;
    b.hdr.title_off = pbookIntern(b, &cur, "Paged Book");
    b.hdr.author_off = pbookIntern(b, &cur, "Tester");
    b.hdr.language_off = pbookIntern(b, &cur, "en");
    b.hdr.identifier_off = pbookIntern(b, &cur, "PB-1");

    const s_div = pbookIntern(b, &cur, "div");
    const s_p = pbookIntern(b, &cur, "p");
    const s_section = pbookIntern(b, &cur, "section");
    const s_h1 = pbookIntern(b, &cur, "h1");
    const s_t0 = pbookIntern(b, &cur, "  Hello   world  ");
    const s_t1 = pbookIntern(b, &cur, "Second para.");
    const s_t2 = pbookIntern(b, &cur, "Heading One");
    const s_t3 = pbookIntern(b, &cur, "Body  with   spaces.");
    const s_class = pbookIntern(b, &cur, "class");
    const s_main = pbookIntern(b, &cur, "main");

    b.chapters[0].root_node = 0;
    b.chapters[1].root_node = pb_node_ch2_section;

    b.nodes[0] = pbookElem(s_div, 1, fw_book.k_book_nil);
    b.nodes[1] = pbookElem(s_p, 2, 3);
    b.nodes[2] = pbookText(s_t0);
    b.nodes[3] = pbookElem(s_p, 4, fw_book.k_book_nil);
    b.nodes[4] = pbookText(s_t1);

    b.nodes[pb_node_ch2_section] = pbookElem(s_section, 6, fw_book.k_book_nil);
    b.nodes[6] = pbookElem(s_h1, pb_node_ch2_h1_text, 8);
    b.nodes[pb_node_ch2_h1_text] = pbookText(s_t2);
    b.nodes[8] = pbookElem(s_p, pb_node_ch2_para_text, fw_book.k_book_nil);
    b.nodes[pb_node_ch2_para_text] = pbookText(s_t3);

    b.attrs[0] = .{ .name_off = s_class, .value_off = s_main };
    b.stylesheets[0] = .{ .source_off = 0, .scope_chapter = fw_book.k_book_nil };
    b.images[0] = .{ .id_off = 0, .format = fw_book.k_book_image_gray4 };
    b.hdr.cover_image_index = fw_book.k_book_nil;

    const bytes = std.mem.asBytes(b);
    b.hdr.crc32_val = pbookCrc32(bytes[@sizeOf(fw_book.BookHeader)..]);
}

var s_pbook_bytes: [*]const u8 = undefined;
var s_pbook_len: u32 = 0;

fn pbookRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t {
    _ = ctx;
    if ((offset + @as(u64, len)) > @as(u64, s_pbook_len)) {
        return k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], s_pbook_bytes[off..][0..len]);
    return k_ra8_ok;
}

var s_pbook_fault_armed: bool = false;
var s_pbook_fault_off: u32 = 0;

fn pbookReadFault(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t {
    _ = ctx;
    if (s_pbook_fault_armed and (offset >= @as(u64, s_pbook_fault_off))) {
        return k_ra8_err_validation_failed;
    }
    if ((offset + @as(u64, len)) > @as(u64, s_pbook_len)) {
        return k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], s_pbook_bytes[off..][0..len]);
    return k_ra8_ok;
}

const pb_frame_bytes: u32 = 64;
const pb_frame_count: u32 = 8;
const pb_buckets: u32 = 16;

var s_pb_frames: [pb_frame_count * pb_frame_bytes]u8 = @splat(0);
var s_pb_meta: [pb_frame_count]fw_mem.keycache.Cell = @splat(.{});
var s_pb_keys: [pb_frame_count]fw_mem.vmem.Key = @splat(.{});
var s_pb_buckets: [pb_buckets]i32 = @splat(0);

fn pbookBind(
    psrc: *fw_book.BookSrc,
    vs: *fw_mem.vsource.Registry,
    objs: *[1]fw_mem.vsource.Obj,
    vm: *fw_mem.vmem.State,
    out_oid: *u32,
) !void {
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(vs, objs).code());
    var oid: u32 = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_mem.vsource.addPaged(vs, pbookRead, null, 0, s_pbook_len, &oid).code(),
    );

    const cfg: fw_mem.vmem.Cfg = .{
        .frame_mem = &s_pb_frames,
        .frame_bytes = pb_frame_bytes,
        .frame_count = pb_frame_count,
        .meta = &s_pb_meta,
        .keys = &s_pb_keys,
        .buckets = &s_pb_buckets,
        .bucket_count = pb_buckets,
        .loader = fw_mem.vsourceLoader,
        .loader_ctx = vs,
    };
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.init(vm, &cfg).code());

    var bound: fw_book.BookSrc = .{};
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_book.book_src_paged(&bound, vm, oid, pb_frame_bytes, s_pbook_len),
    );
    psrc.* = bound;
    out_oid.* = oid;
}

fn pbookBindGuardVectors(vm: *fw_mem.vmem.State, oid: u32) !void {
    var bad: fw_book.BookSrc = .{};
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        fw_book.book_src_paged(null, vm, oid, pb_frame_bytes, s_pbook_len),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        fw_book.book_src_paged(&bad, null, oid, pb_frame_bytes, s_pbook_len),
    );
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        fw_book.book_src_paged(&bad, vm, oid, pb_frame_bytes, 0),
    );
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        fw_book.book_src_paged(&bad, vm, oid, 1, s_pbook_len),
    );
}

fn pbookCompareChapter(
    b_inst: *const PBook,
    rsrc: *const fw_book.BookSrc,
    psrc: *const fw_book.BookSrc,
    ch: u32,
) !void {
    var legacy: [pb_render_cap]u8 = @splat(0);
    var res: [pb_render_cap]u8 = @splat(0);
    var pag: [pb_render_cap]u8 = @splat(0);
    var l_len: usize = 0;
    var r_len: usize = 0;
    var p_len: usize = 0;

    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text(@ptrCast(b_inst), ch, @ptrCast(&legacy), legacy.len, &l_len));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(rsrc, ch, @ptrCast(&res), res.len, &r_len));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(psrc, ch, @ptrCast(&pag), pag.len, &p_len));

    try std.testing.expect(l_len > 0);
    try std.testing.expectEqual(l_len, r_len);
    try std.testing.expectEqual(l_len, p_len);
    try std.testing.expectEqualSlices(u8, legacy[0..l_len], res[0..l_len]);
    try std.testing.expectEqualSlices(u8, legacy[0..l_len], pag[0..l_len]);
}

test "book paged chapter text == resident" {
    var b_inst: PBook = undefined;
    pbookSetup(&b_inst);
    s_pbook_bytes = std.mem.asBytes(&b_inst).ptr;
    s_pbook_len = @sizeOf(PBook);

    try std.testing.expectEqual(k_ra8_ok, fw_book.book_validate(&b_inst, @sizeOf(PBook)));

    var rsrc: fw_book.BookSrc = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &b_inst, @sizeOf(PBook)));

    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vs: fw_mem.vsource.Registry = .{};
    var vm: fw_mem.vmem.State = .{};
    var psrc: fw_book.BookSrc = .{};
    var oid: u32 = 0;
    try pbookBind(&psrc, &vs, &objs, &vm, &oid);
    try pbookBindGuardVectors(&vm, oid);

    for (0..b_inst.hdr.chapter_count) |ch| {
        try pbookCompareChapter(&b_inst, &rsrc, &psrc, @intCast(ch));
    }

    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &hits, &miss, &evic).code());
    try std.testing.expect(miss > 0);
    try std.testing.expect(evic > 0);

    var tiny: [1]u8 = @splat(0);
    var tlen: usize = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        fw_book.book_chapter_text_src(&psrc, 0, &tiny, tiny.len, &tlen),
    );
}

test "book paged source guards" {
    var b_inst: PBook = undefined;
    pbookSetup(&b_inst);

    var rsrc: fw_book.BookSrc = .{};
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_resident(null, &b_inst, @sizeOf(PBook)));
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_resident(&rsrc, null, @sizeOf(PBook)));
    try std.testing.expectEqual(k_ra8_err_invalid_size, fw_book.book_src_resident(&rsrc, &b_inst, 0));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &b_inst, @sizeOf(PBook)));

    var dst: [16]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_read(null, 0, &dst[0], 1));
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_read(&rsrc, 0, null, 1));
    try std.testing.expectEqual(k_ra8_err_out_of_range, fw_book.book_src_read(&rsrc, @sizeOf(PBook), &dst[0], 1));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_read(&rsrc, 0, &dst[0], 8));
    try std.testing.expectEqualStrings("RABOOK1", dst[0..7]);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_read(&rsrc, 0, &dst[0], 0));

    var out: [pb_name_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_chapter_text_src(null, 0, @ptrCast(&out), out.len, &len));
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        fw_book.book_chapter_text_src(&rsrc, b_inst.hdr.chapter_count, @ptrCast(&out), out.len, &len),
    );
}

const PLBook = extern struct {
    hdr: fw_book.BookHeader = .{},
    chapters: [1]fw_book.BookChapter = @splat(.{}),
    nodes: [2]fw_book.BookNode = @splat(.{}),
    attrs: [1]fw_book.BookAttr = @splat(.{}),
    stylesheets: [1]fw_book.BookStylesheet = @splat(.{}),
    images: [1]fw_book.BookImage = @splat(.{}),
    strings: [pb_long_strings_cap]u8 = @splat(0),
};

fn plbookFillHeader(b: *PLBook) void {
    b.* = .{};
    @memcpy(b.hdr.magic[0..8], "RABOOK1\x00");
    b.hdr.format_version = fw_book.k_book_format_version;
    b.hdr.total_size = @sizeOf(PLBook);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(PLBook, "chapters");
    b.hdr.node_count = 2;
    b.hdr.node_off = @offsetOf(PLBook, "nodes");
    b.hdr.attr_count = 0;
    b.hdr.attr_off = @offsetOf(PLBook, "attrs");
    b.hdr.stylesheet_count = 0;
    b.hdr.stylesheet_off = @offsetOf(PLBook, "stylesheets");
    b.hdr.image_count = 0;
    b.hdr.image_off = @offsetOf(PLBook, "images");
    b.hdr.string_off = @offsetOf(PLBook, "strings");
    b.hdr.string_size = @sizeOf(@TypeOf(b.strings));
    b.hdr.image_pool_off = @offsetOf(PLBook, "strings");
    b.hdr.image_pool_size = 0;
    b.hdr.cover_image_index = fw_book.k_book_nil;
}

fn plbookSetup(b: *PLBook) !void {
    plbookFillHeader(b);

    var cur: u32 = 0;
    b.strings[cur] = 0;
    cur += 1;
    const s_div = cur;
    @memcpy(b.strings[cur..][0..4], "div\x00");
    cur += 4;
    const s_run = cur;
    for (0..pb_long_run_chars) |_| {
        b.strings[cur] = 'x';
        cur += 1;
    }
    for (0..4) |_| {
        b.strings[cur] = ' ';
        cur += 1;
    }
    @memcpy(b.strings[cur..][0..4], "END\x00");
    cur += 4;

    try std.testing.expect(cur <= b.strings.len);

    b.chapters[0].root_node = 0;
    b.nodes[0] = pbookElem(s_div, 1, fw_book.k_book_nil);
    b.nodes[1] = pbookText(s_run);

    const bytes = std.mem.asBytes(b);
    b.hdr.crc32_val = pbookCrc32(bytes[@sizeOf(fw_book.BookHeader)..]);
}

test "book paged long text run == resident" {
    var b: PLBook = undefined;
    try plbookSetup(&b);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_validate(&b, @sizeOf(PLBook)));

    s_pbook_bytes = std.mem.asBytes(&b).ptr;
    s_pbook_len = @sizeOf(PLBook);

    var rsrc: fw_book.BookSrc = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &b, @sizeOf(PLBook)));

    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vs: fw_mem.vsource.Registry = .{};
    var vm: fw_mem.vmem.State = .{};
    var psrc: fw_book.BookSrc = .{};
    var oid: u32 = 0;
    try pbookBind(&psrc, &vs, &objs, &vm, &oid);

    var res: [pb_render_cap]u8 = @splat(0);
    var pag: [pb_render_cap]u8 = @splat(0);
    var r_len: usize = 0;
    var p_len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(&rsrc, 0, @ptrCast(&res), res.len, &r_len));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(&psrc, 0, @ptrCast(&pag), pag.len, &p_len));
    try std.testing.expect(r_len > 255);
    try std.testing.expectEqual(r_len, p_len);
    try std.testing.expectEqualSlices(u8, res[0..r_len], pag[0..r_len]);
}

test "book paged read faults propagate" {
    var b_inst: PBook = undefined;
    pbookSetup(&b_inst);
    s_pbook_bytes = std.mem.asBytes(&b_inst).ptr;
    s_pbook_len = @sizeOf(PBook);

    var orphan: fw_book.BookSrc = .{};
    orphan.size = s_pbook_len;
    var dst: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        k_ra8_err_invalid_state,
        fw_book.book_src_read(&orphan, 0, &dst[0], dst.len),
    );

    s_pbook_fault_armed = false;
    s_pbook_fault_off = pb_frame_bytes * 2;
    defer s_pbook_fault_armed = false;

    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vs: fw_mem.vsource.Registry = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(&vs, &objs).code());
    var oid: u32 = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_mem.vsource.addPaged(&vs, pbookReadFault, null, 0, @sizeOf(PBook), &oid).code(),
    );

    const cfg: fw_mem.vmem.Cfg = .{
        .frame_mem = &s_pb_frames,
        .frame_bytes = pb_frame_bytes,
        .frame_count = pb_frame_count,
        .meta = &s_pb_meta,
        .keys = &s_pb_keys,
        .buckets = &s_pb_buckets,
        .bucket_count = pb_buckets,
        .loader = fw_mem.vsourceLoader,
        .loader_ctx = &vs,
    };
    var vm: fw_mem.vmem.State = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.init(&vm, &cfg).code());

    var psrc: fw_book.BookSrc = .{};
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_book.book_src_paged(&psrc, &vm, oid, pb_frame_bytes, @sizeOf(PBook)),
    );

    s_pbook_fault_armed = true;

    var out: [pb_render_cap]u8 = @splat(0);
    var olen: usize = 0;
    const e = fw_book.book_chapter_text_src(&psrc, 0, @ptrCast(&out), out.len, &olen);
    try std.testing.expect(e != k_ra8_ok);
}
