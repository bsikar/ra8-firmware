//! Chunked-backing and hostile-blob tests for the paged book mode, ported from
//! `apps/shared_libs/fw_book/tests/src/test_book_paged_edge.c`.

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
const fw_deflate = @import("fw_deflate");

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
    hdr: fw_book.BookHeader = .{},
    chapters: [2]fw_book.BookChapter = @splat(.{}),
    nodes: [pbook_node_count]fw_book.BookNode = @splat(.{}),
    attrs: [1]fw_book.BookAttr = @splat(.{}),
    stylesheets: [1]fw_book.BookStylesheet = @splat(.{}),
    images: [1]fw_book.BookImage = @splat(.{}),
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
    b.hdr.format_version = fw_book.k_book_format_version;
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
    b.chapters[1].root_node = pbook_node_ch2_section;

    b.nodes[0] = pbookElem(s_div, 1, fw_book.k_book_nil);
    b.nodes[1] = pbookElem(s_p, 2, 3);
    b.nodes[2] = pbookText(s_t0);
    b.nodes[3] = pbookElem(s_p, 4, fw_book.k_book_nil);
    b.nodes[4] = pbookText(s_t1);

    b.nodes[pbook_node_ch2_section] = pbookElem(s_section, 6, fw_book.k_book_nil);
    b.nodes[6] = pbookElem(s_h1, pbook_node_ch2_h1_text, 8);
    b.nodes[pbook_node_ch2_h1_text] = pbookText(s_t2);
    b.nodes[8] = pbookElem(s_p, pbook_node_ch2_para_text, fw_book.k_book_nil);
    b.nodes[pbook_node_ch2_para_text] = pbookText(s_t3);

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

fn pbeVmemCfg(loader_ctx: ?*anyopaque) fw_mem.vmem.Cfg {
    return .{
        .frame_mem = &s_pb_frames,
        .frame_bytes = pb_frame_bytes,
        .frame_count = pb_frame_count,
        .meta = &s_pb_meta,
        .keys = &s_pb_keys,
        .buckets = &s_pb_buckets,
        .bucket_count = pb_buckets,
        .loader = fw_mem.vsourceLoader,
        .loader_ctx = loader_ctx,
    };
}

fn pbookBindPaged(
    psrc: *fw_book.BookSrc,
    vs: *fw_mem.vsource.Registry,
    objs: *[1]fw_mem.vsource.Obj,
    vm: *fw_mem.vmem.State,
    bytes: []const u8,
) !void {
    s_pbook_bytes = bytes.ptr;
    s_pbook_len = @intCast(bytes.len);
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(vs, objs).code());
    var oid: u32 = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_mem.vsource.addPaged(vs, pbookRead, null, 0, bytes.len, &oid).code(),
    );
    const cfg = pbeVmemCfg(vs);
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.init(vm, &cfg).code());
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_book.book_src_paged(psrc, vm, oid, pb_frame_bytes, @intCast(bytes.len)),
    );
}

const pbc_file_cap: usize = 2048;
const pbc_table_cap: u32 = 16;
const pbc_staging_cap: u32 = 128;

var s_pbc_deflater: fw_deflate.Deflater = .{};
var s_pbc_inflater: fw_deflate.Inflater = .{};

fn pbcInflate(src: ?*const anyopaque, src_len: usize, dst: ?*anyopaque, dst_cap: usize, out_len: [*c]usize) callconv(.c) ra8_err_t {
    const s_ptr: [*]const u8 = @ptrCast(src.?);
    const d_ptr: [*]u8 = @ptrCast(dst.?);
    const got = fw_deflate.zlibDecompressWith(&s_pbc_inflater, s_ptr[0..src_len], d_ptr[0..dst_cap]) catch {
        return k_ra8_err_invalid_size;
    };
    out_len[0] = got.written;
    return k_ra8_ok;
}

const PbcFile = struct {
    data: [*]const u8,
    len: u64,
};

fn pbcFileRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t {
    const f: *const PbcFile = @ptrCast(@alignCast(ctx.?));
    if ((offset + @as(u64, len)) > f.len) {
        return k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], f.data[off..][0..len]);
    return k_ra8_ok;
}

fn pbcPack(out: []u8, blob: []const u8, chunk_bytes: u32) !u64 {
    const blob_len: u32 = @intCast(blob.len);
    const count: u32 = (blob_len + chunk_bytes - 1) / chunk_bytes;
    const pos: usize = @as(usize, fw_book.k_book_container_header_len) +
        (@as(usize, count + 1) * @as(usize, fw_book.k_book_container_entry_len));
    var off: u64 = 0;

    @memcpy(out[0..4], "RBKC");
    @memcpy(out[4..][0..@sizeOf(u32)], std.mem.asBytes(&chunk_bytes));
    const total64: u64 = blob_len;
    @memcpy(out[8..][0..@sizeOf(u64)], std.mem.asBytes(&total64));
    @memcpy(out[16..][0..@sizeOf(u32)], std.mem.asBytes(&count));
    const reserved: u32 = 0;
    @memcpy(out[pbook_off_reserved..][0..@sizeOf(u32)], std.mem.asBytes(&reserved));

    for (0..count) |i| {
        const entry_off = @as(usize, fw_book.k_book_container_header_len) + (i * @as(usize, fw_book.k_book_container_entry_len));
        @memcpy(out[entry_off..][0..@sizeOf(u64)], std.mem.asBytes(&off));
        var span: u32 = blob_len - (@as(u32, @intCast(i)) * chunk_bytes);
        if (span > chunk_bytes) {
            span = chunk_bytes;
        }
        const out_off = pos + @as(usize, @intCast(off));
        const slen = try fw_deflate.zlibCompressWith(
            &s_pbc_deflater,
            blob[i * chunk_bytes ..][0..span],
            out[out_off .. out_off + pbc_staging_cap],
            .{ .level = .best },
        );
        off += @as(u64, @intCast(slen));
    }
    const end_entry_off = @as(usize, fw_book.k_book_container_header_len) + (@as(usize, count) * @as(usize, fw_book.k_book_container_entry_len));
    @memcpy(out[end_entry_off..][0..@sizeOf(u64)], std.mem.asBytes(&off));
    return @as(u64, pos) + off;
}

var s_pbc_table_buf: [pbc_table_cap]u64 = @splat(0);
var s_pbc_staging: [pbc_staging_cap]u8 = @splat(0);

fn pbcBindChunked(
    psrc: *fw_book.BookSrc,
    vs: *fw_mem.vsource.Registry,
    objs: *[1]fw_mem.vsource.Obj,
    vm: *fw_mem.vmem.State,
    rd: *fw_book.BookChunked,
    file: *PbcFile,
) !void {
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_book.book_chunked_open(rd, pbcFileRead, file, file.len, pbcInflate, &s_pbc_table_buf, pbc_table_cap, &s_pbc_staging, pbc_staging_cap),
    );
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(vs, objs).code());
    var oid: u32 = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_mem.vsource.addPaged(vs, fw_book.book_chunked_read, rd, 0, rd.inflated_total, &oid).code(),
    );
    const cfg = pbeVmemCfg(vs);
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.init(vm, &cfg).code());
    var bound: fw_book.BookSrc = .{};
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_book.book_src_paged(&bound, vm, oid, pb_frame_bytes, @intCast(rd.inflated_total)),
    );
    psrc.* = bound;
}

test "book paged over chunked container == resident" {
    var b_inst: PBook = undefined;
    pbookSetup(&b_inst);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_validate(&b_inst, @sizeOf(PBook)));

    var rsrc: fw_book.BookSrc = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &b_inst, @sizeOf(PBook)));

    var container: [pbc_file_cap]u8 = @splat(0);
    const file_len = try pbcPack(&container, std.mem.asBytes(&b_inst), pb_frame_bytes);

    var file: PbcFile = .{ .data = &container, .len = file_len };
    var rd: fw_book.BookChunked = .{};
    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vs: fw_mem.vsource.Registry = .{};
    var vm: fw_mem.vmem.State = .{};
    var psrc: fw_book.BookSrc = .{};
    try pbcBindChunked(&psrc, &vs, &objs, &vm, &rd, &file);
    try std.testing.expectEqual(@as(u64, @sizeOf(PBook)), rd.inflated_total);

    for (0..b_inst.hdr.chapter_count) |ch| {
        var res: [pbook_render_cap]u8 = @splat(0);
        var pag: [pbook_render_cap]u8 = @splat(0);
        var r_len: usize = 0;
        var p_len: usize = 0;
        try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(&rsrc, @intCast(ch), &res, res.len, &r_len));
        try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(&psrc, @intCast(ch), &pag, pag.len, &p_len));
        try std.testing.expect(r_len > 0);
        try std.testing.expectEqual(r_len, p_len);
        try std.testing.expectEqualSlices(u8, res[0..r_len], pag[0..r_len]);
    }

    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &hits, &miss, &evic).code());
    try std.testing.expect(miss > 0);
    try std.testing.expect(evic > 0);
}

const pbe_str_cap: usize = 128;
const pbe_div_off: u32 = 1;
const pbe_ovf_cap: usize = 2;
const pbe_tag_chars: usize = 70;
const pbe_walk_out: usize = 64;

const PBookCyclic = extern struct {
    hdr: fw_book.BookHeader = .{},
    chapters: [1]fw_book.BookChapter = @splat(.{}),
    nodes: [1]fw_book.BookNode = @splat(.{}),
    strings: [16]u8 = @splat(0),
};

fn pbookStampCrc(blob: []u8) void {
    const h: *fw_book.BookHeader = @ptrCast(@alignCast(blob.ptr));
    h.crc32_val = pbookCrc32(blob[@sizeOf(fw_book.BookHeader)..]);
}

fn pbookEdgeHeader(
    h: *fw_book.BookHeader,
    total: u32,
    chapter_off: u32,
    node_off: u32,
    node_count: u32,
    string_off: u32,
    string_size: u32,
) void {
    @memcpy(h.magic[0..8], "RABOOK1\x00");
    h.format_version = fw_book.k_book_format_version;
    h.total_size = total;
    h.chapter_count = 1;
    h.chapter_off = chapter_off;
    h.node_count = node_count;
    h.node_off = node_off;
    h.string_off = string_off;
    h.string_size = string_size;
    h.image_pool_off = string_off;
    h.image_pool_size = 0;
    h.cover_image_index = fw_book.k_book_nil;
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
        .kind = fw_book.k_book_node_element,
        .name_off = pbe_div_off,
        .first_child = 0,
        .next_sibling = fw_book.k_book_nil,
    };
    pbookStampCrc(std.mem.asBytes(&b));

    var psrc: fw_book.BookSrc = .{};
    var vs: fw_mem.vsource.Registry = .{};
    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vm: fw_mem.vmem.State = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&b));

    var out: [pbe_walk_out]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        fw_book.book_chapter_text_src(&psrc, 0, @ptrCast(&out), out.len, &len),
    );
}

const PBookOvf = extern struct {
    hdr: fw_book.BookHeader = .{},
    chapters: [1]fw_book.BookChapter = @splat(.{}),
    nodes: [3]fw_book.BookNode = @splat(.{}),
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
    b.nodes[0] = .{ .kind = fw_book.k_book_node_element, .name_off = s_span, .first_child = 1, .next_sibling = fw_book.k_book_nil };
    b.nodes[1] = .{ .kind = fw_book.k_book_node_text, .text_off = s_ab, .first_child = fw_book.k_book_nil, .next_sibling = 2 };
    b.nodes[2] = .{ .kind = fw_book.k_book_node_element, .name_off = s_p, .first_child = fw_book.k_book_nil, .next_sibling = fw_book.k_book_nil };
    pbookStampCrc(std.mem.asBytes(&b));

    var psrc: fw_book.BookSrc = .{};
    var vs: fw_mem.vsource.Registry = .{};
    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vm: fw_mem.vmem.State = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&b));

    var out: [pbe_ovf_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        fw_book.book_chapter_text_src(&psrc, 0, @ptrCast(&out), out.len, &len),
    );
}

const PBookLongTag = extern struct {
    hdr: fw_book.BookHeader = .{},
    chapters: [1]fw_book.BookChapter = @splat(.{}),
    nodes: [2]fw_book.BookNode = @splat(.{}),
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
    b.nodes[0] = .{ .kind = fw_book.k_book_node_element, .name_off = s_tag, .first_child = 1, .next_sibling = fw_book.k_book_nil };
    b.nodes[1] = .{ .kind = fw_book.k_book_node_text, .text_off = s_text, .first_child = fw_book.k_book_nil, .next_sibling = fw_book.k_book_nil };
    pbookStampCrc(std.mem.asBytes(&b));

    var psrc: fw_book.BookSrc = .{};
    var vs: fw_mem.vsource.Registry = .{};
    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vm: fw_mem.vmem.State = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&b));

    var out: [pbe_walk_out]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(&psrc, 0, @ptrCast(&out), out.len, &len));
    try std.testing.expect(len >= 2);
}

const PBookFarChap = extern struct {
    hdr: fw_book.BookHeader = .{},
    gap: [pb_frame_bytes]u8 = @splat(0),
    chapters: [1]fw_book.BookChapter = @splat(.{}),
    nodes: [2]fw_book.BookNode = @splat(.{}),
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
    b.nodes[0] = .{ .kind = fw_book.k_book_node_element, .name_off = pbe_div_off, .first_child = 1, .next_sibling = fw_book.k_book_nil };
    b.nodes[1] = .{ .kind = fw_book.k_book_node_text, .text_off = 0, .first_child = fw_book.k_book_nil, .next_sibling = fw_book.k_book_nil };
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

    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vs: fw_mem.vsource.Registry = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(&vs, &objs).code());
    var oid: u32 = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_mem.vsource.addPaged(&vs, pbookReadFault, null, 0, @sizeOf(PBookFarChap), &oid).code(),
    );
    const cfg = pbeVmemCfg(&vs);
    var vm: fw_mem.vmem.State = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.init(&vm, &cfg).code());
    var psrc: fw_book.BookSrc = .{};
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_book.book_src_paged(&psrc, &vm, oid, pb_frame_bytes, @sizeOf(PBookFarChap)),
    );

    s_pbook_fault_armed = true;
    const e = fw_book.book_src_prefetch_chapter(&psrc, 0);
    try std.testing.expect(e != k_ra8_ok);
}

fn prefetchColdCase(b_inst: *const PBook, node1_off: u32, rlen: u32) !void {
    var psrc: fw_book.BookSrc = .{};
    var vs: fw_mem.vsource.Registry = .{};
    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vm: fw_mem.vmem.State = .{};
    var probe: [8]u8 = @splat(0);
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(b_inst));

    var h0: u32 = 0;
    var m0: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &h0, &m0, null).code());
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_read(&psrc, node1_off, &probe[0], rlen));
    var h1: u32 = 0;
    var m1: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &h1, &m1, null).code());
    try std.testing.expect(m1 > m0);
}

test "book prefetch warms adjacent chapter into the cache" {
    var b_inst: PBook = undefined;
    pbookSetup(&b_inst);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_validate(&b_inst, @sizeOf(PBook)));

    const node1_off = b_inst.hdr.node_off + (b_inst.chapters[1].root_node * @sizeOf(fw_book.BookNode));
    const in_frame = node1_off % pb_frame_bytes;
    const within = pb_frame_bytes - in_frame;
    const rlen: u32 = if (within < 8) within else 8;
    var probe: [8]u8 = @splat(0);

    try prefetchColdCase(&b_inst, node1_off, rlen);

    var psrc: fw_book.BookSrc = .{};
    var vs: fw_mem.vsource.Registry = .{};
    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vm: fw_mem.vmem.State = .{};
    try pbookBindPaged(&psrc, &vs, &objs, &vm, std.mem.asBytes(&b_inst));

    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_prefetch_chapter(&psrc, 1));

    var h0: u32 = 0;
    var m0: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &h0, &m0, null).code());
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_read(&psrc, node1_off, &probe[0], rlen));
    var h1: u32 = 0;
    var m1: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &h1, &m1, null).code());
    try std.testing.expect(h1 > h0);
    try std.testing.expectEqual(m0, m1);

    var rsrc: fw_book.BookSrc = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &b_inst, @sizeOf(PBook)));
    var res: [pbook_render_cap]u8 = @splat(0);
    var pag: [pbook_render_cap]u8 = @splat(0);
    var r_len: usize = 0;
    var p_len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(&rsrc, 1, &res, res.len, &r_len));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_chapter_text_src(&psrc, 1, &pag, pag.len, &p_len));
    try std.testing.expect(r_len > 0);
    try std.testing.expectEqual(r_len, p_len);
    try std.testing.expectEqualSlices(u8, res[0..r_len], pag[0..r_len]);

    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_prefetch_chapter(null, 0));
    try std.testing.expectEqual(k_ra8_err_invalid_state, fw_book.book_src_prefetch_chapter(&rsrc, 0));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fw_book.book_src_prefetch_chapter(&psrc, b_inst.hdr.chapter_count));
}
