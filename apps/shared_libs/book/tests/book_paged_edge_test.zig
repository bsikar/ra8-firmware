//! Chunked-backing and hostile-blob tests for the paged book mode, ported from
//! `apps/shared_libs/book/tests/src/test_book_paged_edge.c`.

const std = @import("std");
const c = @import("c");

extern fn mz_compress2(
    pDest: [*c]u8,
    pDest_len: [*c]c.mz_ulong,
    pSource: [*c]const u8,
    source_len: c.mz_ulong,
    level: c_int,
) callconv(.c) c_int;

const MZ_OK: c_int = 0;
const MZ_BEST_COMPRESSION: c_int = 9;

const pbook_off_reserved: usize = 20;
const pbook_node_ch2_section: u32 = 5;
const pbook_node_ch2_h1_text: u32 = 7;
const pbook_node_ch2_para_text: u32 = 9;
const pbook_node_count: u32 = 10;
const pbook_strings_cap: usize = 320;
const pbook_render_cap: usize = 512;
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
    hdr: c.book_header_t = .{},
    chapters: [2]c.book_chapter_t = @splat(.{}),
    nodes: [pbook_node_count]c.book_node_t = @splat(.{}),
    attrs: [1]c.book_attr_t = @splat(.{}),
    stylesheets: [1]c.book_stylesheet_t = @splat(.{}),
    images: [1]c.book_image_t = @splat(.{}),
    strings: [pbook_strings_cap]u8 = @splat(0),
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
    b.hdr.format_version = c.k_book_format_version;
    b.hdr.total_size = @sizeOf(PBook);

    b.hdr.chapter_count = 2;
    b.hdr.chapter_off = @offsetOf(PBook, "chapters");
    b.hdr.node_count = pbook_node_count;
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

fn pbookElem(name_off: u32, first_child: u32, next_sibling: u32) c.book_node_t {
    return .{
        .kind = c.k_book_node_element,
        .name_off = name_off,
        .first_child = first_child,
        .next_sibling = next_sibling,
    };
}

fn pbookText(text_off: u32) c.book_node_t {
    return .{
        .kind = c.k_book_node_text,
        .text_off = text_off,
        .first_child = c.k_book_nil,
        .next_sibling = c.k_book_nil,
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
    b.chapters[1].root_node = pbook_node_ch2_section;

    b.nodes[0] = pbookElem(s_div, 1, c.k_book_nil);
    b.nodes[1] = pbookElem(s_p, 2, 3);
    b.nodes[2] = pbookText(s_t0);
    b.nodes[3] = pbookElem(s_p, 4, c.k_book_nil);
    b.nodes[4] = pbookText(s_t1);

    b.nodes[pbook_node_ch2_section] = pbookElem(s_section, 6, c.k_book_nil);
    b.nodes[6] = pbookElem(s_h1, pbook_node_ch2_h1_text, 8);
    b.nodes[pbook_node_ch2_h1_text] = pbookText(s_t2);
    b.nodes[8] = pbookElem(s_p, pbook_node_ch2_para_text, c.k_book_nil);
    b.nodes[pbook_node_ch2_para_text] = pbookText(s_t3);

    b.attrs[0] = .{ .name_off = s_class, .value_off = s_main };
    b.stylesheets[0] = .{ .source_off = 0, .scope_chapter = c.k_book_nil };
    b.images[0] = .{ .id_off = 0, .format = c.k_book_image_gray4 };
    b.hdr.cover_image_index = c.k_book_nil;

    const bytes = std.mem.asBytes(b);
    b.hdr.crc32_val = pbookCrc32(bytes[@sizeOf(c.book_header_t)..]);
}

var s_pbook_bytes: [*]const u8 = undefined;
var s_pbook_len: u32 = 0;

fn pbookRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if ((offset + @as(u64, len)) > @as(u64, s_pbook_len)) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], s_pbook_bytes[off..][0..len]);
    return c.k_ra8_ok;
}

var s_pbook_fault_armed: bool = false;
var s_pbook_fault_off: u32 = 0;

fn pbookReadFault(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (s_pbook_fault_armed and (offset >= @as(u64, s_pbook_fault_off))) {
        return c.k_ra8_err_validation_failed;
    }
    if ((offset + @as(u64, len)) > @as(u64, s_pbook_len)) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], s_pbook_bytes[off..][0..len]);
    return c.k_ra8_ok;
}

const pb_frame_bytes: u32 = 64;
const pb_frame_count: u32 = 8;
const pb_buckets: u32 = 16;

var s_pb_frames: [pb_frame_count * pb_frame_bytes]u8 = @splat(0);
var s_pb_meta: [pb_frame_count]c.ra8_vmem_frame_t = @splat(.{});
var s_pb_keys: [pb_frame_count]c.ra8_vmem_key_t = @splat(.{});
var s_pb_buckets: [pb_buckets]i32 = @splat(0);

fn pbeVmemCfg(loader_ctx: ?*anyopaque) c.ra8_vmem_cfg_t {
    return .{
        .frame_mem = &s_pb_frames[0],
        .frame_bytes = pb_frame_bytes,
        .frame_count = pb_frame_count,
        .meta = &s_pb_meta[0],
        .keys = &s_pb_keys[0],
        .buckets = &s_pb_buckets[0],
        .bucket_count = pb_buckets,
        .loader = c.ra8_vsource_loader,
        .loader_ctx = loader_ctx,
    };
}

fn pbookBindPaged(
    psrc: *c.book_src_t,
    vs: *c.ra8_vsource_t,
    objs: *[1]c.ra8_vsource_obj_t,
    vm: *c.ra8_vmem_t,
    bytes: []const u8,
) !void {
    s_pbook_bytes = bytes.ptr;
    s_pbook_len = @intCast(bytes.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(vs, objs, 1));
    var oid: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(vs, pbookRead, null, 0, bytes.len, &oid),
    );
    const cfg = pbeVmemCfg(vs);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_init(vm, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.book_src_paged(psrc, vm, oid, pb_frame_bytes, @intCast(bytes.len)),
    );
}

const pbc_file_cap: usize = 2048;
const pbc_table_cap: u32 = 16;
const pbc_staging_cap: u32 = 128;

var s_pbc_tinfl: c.tinfl_decompressor = .{};

fn pbcInflate(src: ?*const anyopaque, src_len: usize, dst: ?*anyopaque, dst_cap: usize, out_len: [*c]usize) callconv(.c) c.ra8_err_t {
    s_pbc_tinfl.m_state = 0;
    var in_n: usize = src_len;
    var out_n: usize = dst_cap;
    const dst_ptr: [*c]u8 = @ptrCast(dst);
    const flags: c.mz_uint32 = @intCast(c.TINFL_FLAG_PARSE_ZLIB_HEADER | c.TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF);
    const st = c.tinfl_decompress(
        &s_pbc_tinfl,
        @ptrCast(src),
        &in_n,
        dst_ptr,
        dst_ptr,
        &out_n,
        flags,
    );
    if (st != c.TINFL_STATUS_DONE) {
        return c.k_ra8_err_invalid_size;
    }
    out_len[0] = out_n;
    return c.k_ra8_ok;
}

const PbcFile = struct {
    data: [*]const u8,
    len: u64,
};

fn pbcFileRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    const f: *const PbcFile = @ptrCast(@alignCast(ctx.?));
    if ((offset + @as(u64, len)) > f.len) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], f.data[off..][0..len]);
    return c.k_ra8_ok;
}

fn pbcPack(out: []u8, blob: []const u8, chunk_bytes: u32) !u64 {
    const blob_len: u32 = @intCast(blob.len);
    const count: u32 = (blob_len + chunk_bytes - 1) / chunk_bytes;
    const pos: usize = @as(usize, c.k_book_container_header_len) +
        (@as(usize, count + 1) * @as(usize, c.k_book_container_entry_len));
    var off: u64 = 0;

    @memcpy(out[0..4], "RBKC");
    @memcpy(out[4..][0..@sizeOf(u32)], std.mem.asBytes(&chunk_bytes));
    const total64: u64 = blob_len;
    @memcpy(out[8..][0..@sizeOf(u64)], std.mem.asBytes(&total64));
    @memcpy(out[16..][0..@sizeOf(u32)], std.mem.asBytes(&count));
    const reserved: u32 = 0;
    @memcpy(out[pbook_off_reserved..][0..@sizeOf(u32)], std.mem.asBytes(&reserved));

    for (0..count) |i| {
        const entry_off = @as(usize, c.k_book_container_header_len) + (i * @as(usize, c.k_book_container_entry_len));
        @memcpy(out[entry_off..][0..@sizeOf(u64)], std.mem.asBytes(&off));
        var span: u32 = blob_len - (@as(u32, @intCast(i)) * chunk_bytes);
        if (span > chunk_bytes) {
            span = chunk_bytes;
        }
        var slen: c.mz_ulong = pbc_staging_cap;
        const rc = mz_compress2(
            &out[pos + @as(usize, @intCast(off))],
            &slen,
            &blob[i * chunk_bytes],
            @intCast(span),
            MZ_BEST_COMPRESSION,
        );
        try std.testing.expectEqual(MZ_OK, rc);
        off += @as(u64, @intCast(slen));
    }
    const end_entry_off = @as(usize, c.k_book_container_header_len) + (@as(usize, count) * @as(usize, c.k_book_container_entry_len));
    @memcpy(out[end_entry_off..][0..@sizeOf(u64)], std.mem.asBytes(&off));
    return @as(u64, pos) + off;
}

var s_pbc_table_buf: [pbc_table_cap]u64 = @splat(0);
var s_pbc_staging: [pbc_staging_cap]u8 = @splat(0);

fn pbcBindChunked(
    psrc: *c.book_src_t,
    vs: *c.ra8_vsource_t,
    objs: *[1]c.ra8_vsource_obj_t,
    vm: *c.ra8_vmem_t,
    rd: *c.book_chunked_t,
    file: *PbcFile,
) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.book_chunked_open(rd, pbcFileRead, file, file.len, pbcInflate, &s_pbc_table_buf[0], pbc_table_cap, &s_pbc_staging[0], pbc_staging_cap),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(vs, objs, 1));
    var oid: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(vs, c.book_chunked_read, rd, 0, rd.inflated_total, &oid),
    );
    const cfg = pbeVmemCfg(vs);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_init(vm, &cfg));
    var bound: c.book_src_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.book_src_paged(&bound, vm, oid, pb_frame_bytes, @intCast(rd.inflated_total)),
    );
    psrc.* = bound;
}

test "book paged over chunked container == resident" {
    var book: PBook = undefined;
    pbookSetup(&book);
    try std.testing.expectEqual(c.k_ra8_ok, c.book_validate(&book, @sizeOf(PBook)));

    var rsrc: c.book_src_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.book_src_resident(&rsrc, &book, @sizeOf(PBook)));

    var container: [pbc_file_cap]u8 = @splat(0);
    const file_len = try pbcPack(&container, std.mem.asBytes(&book), pb_frame_bytes);

    var file: PbcFile = .{ .data = &container, .len = file_len };
    var rd: c.book_chunked_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vs: c.ra8_vsource_t = .{};
    var vm: c.ra8_vmem_t = .{};
    var psrc: c.book_src_t = .{};
    try pbcBindChunked(&psrc, &vs, &objs, &vm, &rd, &file);
    try std.testing.expectEqual(@as(u64, @sizeOf(PBook)), rd.inflated_total);

    for (0..book.hdr.chapter_count) |ch| {
        var res: [pbook_render_cap]u8 = @splat(0);
        var pag: [pbook_render_cap]u8 = @splat(0);
        var r_len: usize = 0;
        var p_len: usize = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.book_chapter_text_src(&rsrc, @intCast(ch), &res[0], res.len, &r_len));
        try std.testing.expectEqual(c.k_ra8_ok, c.book_chapter_text_src(&psrc, @intCast(ch), &pag[0], pag.len, &p_len));
        try std.testing.expect(r_len > 0);
        try std.testing.expectEqual(r_len, p_len);
        try std.testing.expectEqualSlices(u8, res[0..r_len], pag[0..r_len]);
    }

    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, &hits, &miss, &evic));
    try std.testing.expect(miss > 0);
    try std.testing.expect(evic > 0);
}

const pbe_str_cap: usize = 128;
const pbe_div_off: u32 = 1;
const pbe_ovf_cap: usize = 2;
const pbe_tag_chars: usize = 70;
const pbe_walk_out: usize = 64;

const PBookCyclic = extern struct {
    hdr: c.book_header_t = .{},
    chapters: [1]c.book_chapter_t = @splat(.{}),
    nodes: [1]c.book_node_t = @splat(.{}),
    strings: [16]u8 = @splat(0),
};

fn pbookStampCrc(blob: []u8) void {
    const h: *c.book_header_t = @ptrCast(@alignCast(blob.ptr));
    h.crc32_val = pbookCrc32(blob[@sizeOf(c.book_header_t)..]);
}

fn pbookEdgeHeader(
    h: *c.book_header_t,
    total: u32,
    chapter_off: u32,
    node_off: u32,
    node_count: u32,
    string_off: u32,
    string_size: u32,
) void {
    @memcpy(h.magic[0..8], "RABOOK1\x00");
    h.format_version = c.k_book_format_version;
    h.total_size = total;
    h.chapter_count = 1;
    h.chapter_off = chapter_off;
    h.node_count = node_count;
    h.node_off = node_off;
    h.string_off = string_off;
    h.string_size = string_size;
    h.image_pool_off = string_off;
    h.image_pool_size = 0;
    h.cover_image_index = c.k_book_nil;
}

test "book paged cyclic blob drained by the walk guard" {
    var b: PBookCyclic = .{};
    pbookEdgeHeader(
        &b.hdr,
        @sizeOf(PBookCyclic),
        @offsetOf(PBookCyclic, "chapters"),
        @offsetOf(PBookCyclic, "nodes"),
        1,
        @offsetOf(PBookCyclic, "strings"),
        @sizeOf(@TypeOf(b.strings)),
    );
    b.strings[0] = 0;
    @memcpy(b.strings[pbe_div_off..][0..4], "div\x00");
    b.chapters[0].root_node = 0;
    b.nodes[0] = .{
        .kind = c.k_book_node_element,
        .name_off = pbe_div_off,
        .first_child = 0,
        .next_sibling = c.k_book_nil,
    };
    pbookStampCrc(std.mem.asBytes(&b));

    var psrc: c.book_src_t = .{};
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vm: c.ra8_vmem_t = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&b));

    var out: [pbe_walk_out]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chapter_text_src(&psrc, 0, &out[0], out.len, &len),
    );
}

const PBookOvf = extern struct {
    hdr: c.book_header_t = .{},
    chapters: [1]c.book_chapter_t = @splat(.{}),
    nodes: [3]c.book_node_t = @splat(.{}),
    strings: [32]u8 = @splat(0),
};

test "book paged block break overflow reports failure" {
    var b: PBookOvf = .{};
    pbookEdgeHeader(
        &b.hdr,
        @sizeOf(PBookOvf),
        @offsetOf(PBookOvf, "chapters"),
        @offsetOf(PBookOvf, "nodes"),
        3,
        @offsetOf(PBookOvf, "strings"),
        @sizeOf(@TypeOf(b.strings)),
    );
    var cur: u32 = 0;
    b.strings[cur] = 0;
    cur += 1;
    const s_span = cur;
    @memcpy(b.strings[cur..][0..5], "span\x00");
    cur += pbook_node_ch2_section;
    const s_p = cur;
    @memcpy(b.strings[cur..][0..2], "p\x00");
    cur += 2;
    const s_ab = cur;
    @memcpy(b.strings[cur..][0..3], "AB\x00");
    cur += 3;

    try std.testing.expect(cur <= b.strings.len);

    b.chapters[0].root_node = 0;
    b.nodes[0] = .{ .kind = c.k_book_node_element, .name_off = s_span, .first_child = 1, .next_sibling = c.k_book_nil };
    b.nodes[1] = .{ .kind = c.k_book_node_text, .text_off = s_ab, .first_child = c.k_book_nil, .next_sibling = 2 };
    b.nodes[2] = .{ .kind = c.k_book_node_element, .name_off = s_p, .first_child = c.k_book_nil, .next_sibling = c.k_book_nil };
    pbookStampCrc(std.mem.asBytes(&b));

    var psrc: c.book_src_t = .{};
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vm: c.ra8_vmem_t = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&b));

    var out: [pbe_ovf_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chapter_text_src(&psrc, 0, &out[0], out.len, &len),
    );
}

const PBookLongTag = extern struct {
    hdr: c.book_header_t = .{},
    chapters: [1]c.book_chapter_t = @splat(.{}),
    nodes: [2]c.book_node_t = @splat(.{}),
    strings: [pbe_str_cap]u8 = @splat(0),
};

test "book paged over-long tag name truncates" {
    var b: PBookLongTag = .{};
    pbookEdgeHeader(
        &b.hdr,
        @sizeOf(PBookLongTag),
        @offsetOf(PBookLongTag, "chapters"),
        @offsetOf(PBookLongTag, "nodes"),
        2,
        @offsetOf(PBookLongTag, "strings"),
        @sizeOf(@TypeOf(b.strings)),
    );
    var cur: u32 = 0;
    b.strings[cur] = 0;
    cur += 1;
    const s_tag = cur;
    for (0..pbe_tag_chars) |_| {
        b.strings[cur] = 'a';
        cur += 1;
    }
    b.strings[cur] = 0;
    cur += 1;
    const s_text = cur;
    @memcpy(b.strings[cur..][0..3], "hi\x00");
    cur += 3;

    try std.testing.expect(cur <= b.strings.len);

    b.chapters[0].root_node = 0;
    b.nodes[0] = .{ .kind = c.k_book_node_element, .name_off = s_tag, .first_child = 1, .next_sibling = c.k_book_nil };
    b.nodes[1] = .{ .kind = c.k_book_node_text, .text_off = s_text, .first_child = c.k_book_nil, .next_sibling = c.k_book_nil };
    pbookStampCrc(std.mem.asBytes(&b));

    var psrc: c.book_src_t = .{};
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vm: c.ra8_vmem_t = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&b));

    var out: [pbe_walk_out]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.book_chapter_text_src(&psrc, 0, &out[0], out.len, &len));
    try std.testing.expect(len >= 2);
}

const PBookFarChap = extern struct {
    hdr: c.book_header_t = .{},
    gap: [pb_frame_bytes]u8 = @splat(0),
    chapters: [1]c.book_chapter_t = @splat(.{}),
    nodes: [2]c.book_node_t = @splat(.{}),
    strings: [16]u8 = @splat(0),
};

fn pbeFarchapSetup(b: *PBookFarChap) void {
    b.* = .{};
    pbookEdgeHeader(
        &b.hdr,
        @sizeOf(PBookFarChap),
        @offsetOf(PBookFarChap, "chapters"),
        @offsetOf(PBookFarChap, "nodes"),
        2,
        @offsetOf(PBookFarChap, "strings"),
        @sizeOf(@TypeOf(b.strings)),
    );
    b.strings[0] = 0;
    @memcpy(b.strings[pbe_div_off..][0..4], "div\x00");
    b.chapters[0].root_node = 0;
    b.nodes[0] = .{ .kind = c.k_book_node_element, .name_off = pbe_div_off, .first_child = 1, .next_sibling = c.k_book_nil };
    b.nodes[1] = .{ .kind = c.k_book_node_text, .text_off = 0, .first_child = c.k_book_nil, .next_sibling = c.k_book_nil };
    pbookStampCrc(std.mem.asBytes(b));
}

test "book prefetch propagates a chapter-record read fault" {
    var b: PBookFarChap = undefined;
    pbeFarchapSetup(&b);

    s_pbook_bytes = std.mem.asBytes(&b).ptr;
    s_pbook_len = @sizeOf(PBookFarChap);
    s_pbook_fault_armed = false;
    s_pbook_fault_off = pb_frame_bytes * 2;
    defer s_pbook_fault_armed = false;

    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vs: c.ra8_vsource_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &objs, 1));
    var oid: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, pbookReadFault, null, 0, @sizeOf(PBookFarChap), &oid),
    );
    const cfg = pbeVmemCfg(&vs);
    var vm: c.ra8_vmem_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_init(&vm, &cfg));
    var psrc: c.book_src_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.book_src_paged(&psrc, &vm, oid, pb_frame_bytes, @sizeOf(PBookFarChap)),
    );

    s_pbook_fault_armed = true;
    const e = c.book_src_prefetch_chapter(&psrc, 0);
    try std.testing.expect(e != c.k_ra8_ok);
}

fn prefetchColdCase(book: *const PBook, node1_off: u32, rlen: u32) !void {
    var psrc: c.book_src_t = .{};
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vm: c.ra8_vmem_t = .{};
    var probe: [8]u8 = @splat(0);
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(book));

    var h0: u32 = 0;
    var m0: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, &h0, &m0, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.book_src_read(&psrc, node1_off, &probe[0], rlen));
    var h1: u32 = 0;
    var m1: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, &h1, &m1, null));
    try std.testing.expect(m1 > m0);
}

test "book prefetch warms adjacent chapter into the cache" {
    var book: PBook = undefined;
    pbookSetup(&book);
    try std.testing.expectEqual(c.k_ra8_ok, c.book_validate(&book, @sizeOf(PBook)));

    const node1_off = book.hdr.node_off + (book.chapters[1].root_node * @sizeOf(c.book_node_t));
    const in_frame = node1_off % pb_frame_bytes;
    const within = pb_frame_bytes - in_frame;
    const rlen: u32 = if (within < 8) within else 8;
    var probe: [8]u8 = @splat(0);

    try prefetchColdCase(&book, node1_off, rlen);

    var psrc: c.book_src_t = .{};
    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vm: c.ra8_vmem_t = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&book));

    try std.testing.expectEqual(c.k_ra8_ok, c.book_src_prefetch_chapter(&psrc, 1));

    var h0: u32 = 0;
    var m0: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, &h0, &m0, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.book_src_read(&psrc, node1_off, &probe[0], rlen));
    var h1: u32 = 0;
    var m1: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, &h1, &m1, null));
    try std.testing.expect(h1 > h0);
    try std.testing.expectEqual(m0, m1);

    var rsrc: c.book_src_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.book_src_resident(&rsrc, &book, @sizeOf(PBook)));
    var res: [pbook_render_cap]u8 = @splat(0);
    var pag: [pbook_render_cap]u8 = @splat(0);
    var r_len: usize = 0;
    var p_len: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.book_chapter_text_src(&rsrc, 1, &res[0], res.len, &r_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.book_chapter_text_src(&psrc, 1, &pag[0], pag.len, &p_len));
    try std.testing.expect(r_len > 0);
    try std.testing.expectEqual(r_len, p_len);
    try std.testing.expectEqualSlices(u8, res[0..r_len], pag[0..r_len]);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.book_src_prefetch_chapter(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.book_src_prefetch_chapter(&rsrc, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.book_src_prefetch_chapter(&psrc, book.hdr.chapter_count));
}
