//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C ABI struct layouts, error codes, and bounded string helpers for
//! `rabook_compile`. Mirrors `book.h`, `rabook_compile.h`, `xml.h`, `epub.h`,
//! `fw_imgdec*.h`, and `ra8_rabook_*.h`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_imgdec = @import("fw_imgdec");
const xml = @import("fw_xml");

pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_no_mem: ra8_err_t = 0x102;
pub const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
pub const k_ra8_err_invalid_state: ra8_err_t = 0x104;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x105;
pub const k_ra8_err_not_found: ra8_err_t = 0x106;
pub const k_ra8_err_empty: ra8_err_t = 0x10D;
pub const k_ra8_err_validation_failed: ra8_err_t = 0x501;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;

pub const k_book_format_version: u32 = 1;
pub const k_book_nil: u32 = 0xFFFFFFFF;
pub const k_book_node_element: u8 = 0;
pub const k_book_node_text: u8 = 1;
pub const k_book_image_gray4: u8 = 0;
pub const k_book_image_svg: u8 = 1;
pub const k_book_pixfmt_gray4: u8 = 0;
pub const k_book_pixfmt_gray8: u8 = 1;

pub const k_book_sizeof_header: u32 = 100;
pub const k_book_sizeof_chapter: u32 = 12;
pub const k_book_sizeof_node: u32 = 24;
pub const k_book_sizeof_attr: u32 = 8;
pub const k_book_sizeof_stylesheet: u32 = 8;
pub const k_book_sizeof_image: u32 = 24;
pub const k_book_container_magic_len: u32 = 4;
pub const k_book_container_header_len: u32 = 24;
pub const k_book_container_entry_len: u32 = 8;

pub const k_rabook_pool_none: u8 = 0;
pub const k_rabook_pool_internal: u8 = 1;
pub const k_rabook_pool_external: u8 = 2;

pub const k_c_max_align: usize = @max(@alignOf(u64), @alignOf(c_longdouble));

pub fn logError(tag: [*:0]const u8, message: [*:0]const u8) void {
    fw_core.log.emitError(tag, message);
}

pub const BookHeader = extern struct {
    magic: [8]u8 = @splat(0),
    format_version: u32 = 0,
    total_size: u32 = 0,
    flags: u32 = 0,
    title_off: u32 = 0,
    author_off: u32 = 0,
    language_off: u32 = 0,
    identifier_off: u32 = 0,
    cover_image_index: u32 = 0,
    chapter_count: u32 = 0,
    chapter_off: u32 = 0,
    node_count: u32 = 0,
    node_off: u32 = 0,
    attr_count: u32 = 0,
    attr_off: u32 = 0,
    stylesheet_count: u32 = 0,
    stylesheet_off: u32 = 0,
    image_count: u32 = 0,
    image_off: u32 = 0,
    string_off: u32 = 0,
    string_size: u32 = 0,
    image_pool_off: u32 = 0,
    image_pool_size: u32 = 0,
    crc32_val: u32 = 0,
};

pub const BookChapter = extern struct {
    title_off: u32 = 0,
    href_off: u32 = 0,
    root_node: u32 = 0,
};

pub const BookNode = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    attr_count: u16 = 0,
    name_off: u32 = 0,
    text_off: u32 = 0,
    first_attr: u32 = 0,
    first_child: u32 = 0,
    next_sibling: u32 = 0,
};

pub const BookAttr = extern struct {
    name_off: u32 = 0,
    value_off: u32 = 0,
};

pub const BookStylesheet = extern struct {
    source_off: u32 = 0,
    scope_chapter: u32 = 0,
};

pub const BookImage = extern struct {
    id_off: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
    pixel_format: u8 = 0,
    reserved2: u16 = 0,
    data_off: u32 = 0,
    data_size: u32 = 0,
    raw_size: u32 = 0,
};

pub const Buffers = extern struct {
    chapters: ?[*]BookChapter = null,
    nodes: ?[*]BookNode = null,
    attrs: ?[*]BookAttr = null,
    stylesheets: ?[*]BookStylesheet = null,
    images: ?[*]BookImage = null,
    string_pool: ?[*]u8 = null,
    image_pool: ?[*]u8 = null,
    out: ?[*]u8 = null,
    chapter_cap: u32 = 0,
    node_cap: u32 = 0,
    attr_cap: u32 = 0,
    stylesheet_cap: u32 = 0,
    image_cap: u32 = 0,
    string_cap: u32 = 0,
    image_pool_cap: u32 = 0,
    out_cap: u32 = 0,
};

pub const Ctx = extern struct {
    buf: Buffers = .{},
    chapter_count: u32 = 0,
    node_count: u32 = 0,
    attr_count: u32 = 0,
    stylesheet_count: u32 = 0,
    image_count: u32 = 0,
    string_size: u32 = 0,
    image_pool_size: u32 = 0,
    title_off: u32 = 0,
    author_off: u32 = 0,
    language_off: u32 = 0,
    identifier_off: u32 = 0,
    cover_image_index: u32 = 0,
    flags: u32 = 0,
    image_pool_mode: u8 = 0,
    failed: bool = false,
};

pub const ImageReadFn = *const fn (?*anyopaque, u32, ?[*]u8, u32, ?*u32) callconv(.c) ra8_err_t;
pub const WriteFn = *const fn (?*anyopaque, ?[*]const u8, u32, ?*u32) callconv(.c) ra8_err_t;
pub const FlatReadFn = *const fn (?*anyopaque, u32, ?[*]u8, u32, ?*u32) callconv(.c) ra8_err_t;
pub const WriteAtFn = *const fn (?*anyopaque, u64, ?[*]const u8, u32, ?*u32) callconv(.c) ra8_err_t;
pub const ComicWriteAtFn = *const fn (?*anyopaque, u32, ?[*]const u8, u32, ?*u32) callconv(.c) ra8_err_t;

pub const ContainerWorkspace = extern struct {
    input: ?[*]u8 = null,
    compressed: ?[*]u8 = null,
    compressor: ?*anyopaque = null,
    offsets: ?[*]u64 = null,
    input_cap: u32 = 0,
    compressed_cap: u32 = 0,
    compressor_cap: u32 = 0,
    offset_cap: u32 = 0,
};

pub const ImgdecScratch = fw_imgdec.Scratch;

pub const RasterWorkspace = extern struct {
    stb_arena: ?*ImgdecScratch = null,
    webp_arena: ?*ImgdecScratch = null,
    rgba: ?[*]u8 = null,
    rgba_cap: usize = 0,
    gray: ?[*]u8 = null,
    gray_cap: usize = 0,
};

pub const RasterResult = extern struct {
    encoded_size: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    pixel_format: u8 = 0,
};

pub const k_xml_workspace_frames: usize = 512;
pub const k_rabook_xml_max_attributes: usize = 32;
pub const k_rabook_xml_body_siblings: u16 = 256;

pub const k_xml_event_none: u8 = 0;
pub const k_xml_event_start: u8 = 1;
pub const k_xml_event_end: u8 = 2;
pub const k_xml_event_text: u8 = 3;

pub const XmlSpan = extern struct {
    offset: u32 = 0,
    length: u32 = 0,
};

pub const XmlFrame = extern struct {
    name_offset: u32 = 0,
    name_length: u16 = 0,
    consumer: u16 = 0,
};

pub const XmlWorkspace = extern struct {
    frames: [k_xml_workspace_frames]XmlFrame = @splat(.{}),
};

pub const XmlEvent = extern struct {
    markup: XmlSpan = .{},
    name: XmlSpan = .{},
    depth: u16 = 0,
    attribute_count: u16 = 0,
    kind: u8 = 0,
    self_closing: u8 = 0,
};

pub const XmlAttribute = extern struct {
    name: XmlSpan = .{},
    value: XmlSpan = .{},
};

pub const XmlAttrCursor = extern struct {
    position: u32 = 0,
    emitted: u16 = 0,
};

pub const XmlReader = extern struct {
    source: ?[*]const u8 = null,
    source_len: usize = 0,
    position: usize = 0,
    workspace: ?*XmlWorkspace = null,
    stack_size: u16 = 0,
    root_count: u8 = 0,
    root_closed: u8 = 0,
    declaration_seen: u8 = 0,
    doctype_seen: u8 = 0,
    finished: u8 = 0,
};

pub const XmlShimWorkspace = extern struct {
    xml: XmlWorkspace = .{},
    element_nodes: [k_xml_workspace_frames]u32 = @splat(0),
    last_children: [k_xml_workspace_frames]u32 = @splat(0),
    attributes: [k_rabook_xml_max_attributes]BookAttr = @splat(.{}),
};

pub const k_epub_max_chapters: usize = 64;
pub const k_epub_max_toc: usize = 64;
pub const k_epub_max_path_len: usize = 192;
pub const k_epub_meta_len: usize = 128;
pub const k_epub_max_fonts: usize = 8;
pub const k_epub_max_manifest: usize = 96;
pub const k_epub_id_len: usize = 64;
pub const k_epub_media_len: usize = 48;
pub const k_epub_zip_archive_bytes: usize = 256;

pub const EpubMinizArena = extern struct {
    base: ?[*]u8 = null,
    capacity: usize = 0,
    initialized: u8 = 0,
};

pub const EpubMinizWorkspace = extern struct {
    bytes: [163840]u8 align(k_c_max_align) = undefined,
};

pub const EpubXmlWorkspace = extern struct {
    reader: XmlWorkspace = .{},
    references: [k_epub_max_chapters]XmlSpan = @splat(.{}),
    legacy_cover_id: XmlSpan = .{},
    reference_count: u16 = 0,
};

pub const EpubStreamReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, u32, ?*u32) callconv(.c) ra8_err_t;

pub const EpubStreamMedia = extern struct {
    read: ?EpubStreamReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};

pub const EpubManifestItem = extern struct {
    id: [k_epub_id_len]u8 = @splat(0),
    href: [k_epub_max_path_len]u8 = @splat(0),
    media_type: [k_epub_media_len]u8 = @splat(0),
};

pub const EpubTocEntry = extern struct {
    title: [k_epub_meta_len]u8 = @splat(0),
    href: [k_epub_max_path_len]u8 = @splat(0),
    depth: u8 = 0,
};

pub const EpubMetadata = extern struct {
    title: ?[*:0]const u8 = null,
    author: ?[*:0]const u8 = null,
    language: ?[*:0]const u8 = null,
    identifier: ?[*:0]const u8 = null,
};

pub const EpubBook = extern struct {
    zip_bytes: ?[*]const u8 = null,
    zip_size: usize = 0,
    zip_archive_storage: [k_epub_zip_archive_bytes]u8 align(k_c_max_align) = undefined,
    zip_archive_active: u8 = 0,
    miniz_arena: EpubMinizArena = .{},
    miniz_workspace: EpubMinizWorkspace = .{},
    xml_workspace: EpubXmlWorkspace = .{},
    stream_media: EpubStreamMedia = .{},
    chapter_count: u16 = 0,
    chapter_paths: [k_epub_max_chapters][k_epub_max_path_len]u8 = undefined,
    title: [k_epub_meta_len]u8 = @splat(0),
    author: [k_epub_meta_len]u8 = @splat(0),
    language: [k_epub_meta_len]u8 = @splat(0),
    identifier: [k_epub_meta_len]u8 = @splat(0),
    cover_path: [k_epub_max_path_len]u8 = @splat(0),
    embedded_font_count: u16 = 0,
    embedded_font_paths: [k_epub_max_fonts][k_epub_max_path_len]u8 = undefined,
    manifest_count: u16 = 0,
    manifest: [k_epub_max_manifest]EpubManifestItem = undefined,
    opf_dir: [k_epub_max_path_len]u8 = @splat(0),
    toc_path: [k_epub_max_path_len]u8 = @splat(0),
    toc_kind: u8 = 0,
    toc_count: u16 = 0,
    toc: [k_epub_max_toc]EpubTocEntry = undefined,
    font_data: ?[*]const u8 = null,
    font_size: usize = 0,
    in_use: u8 = 0,
};

pub const PipelineScratch = extern struct {
    xhtml: ?[*]u8 = null,
    xhtml_cap: usize = 0,
    image_raw: ?[*]u8 = null,
    image_cap: usize = 0,
    img_arena: ?*ImgdecScratch = null,
    gray: ?[*]u8 = null,
    gray_cap: u32 = 0,
    css: ?[*]u8 = null,
    css_cap: usize = 0,
    skip_images: bool = false,
    max_image_edge: u16 = 0,
    pixel_format: u8 = 0,
    xml_workspace: ?*XmlShimWorkspace = null,
};

/// Return the NUL-terminated byte slice of a fixed C char buffer.
pub fn fixedCStr(buf: []const u8) []const u8 {
    return std.mem.sliceTo(buf, 0);
}

/// Compare two NUL-terminated fixed C char buffers for equality.
pub fn fixedCStrEq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, fixedCStr(a), fixedCStr(b));
}

comptime {
    std.debug.assert(@sizeOf(BookHeader) == k_book_sizeof_header);
    std.debug.assert(@sizeOf(BookChapter) == k_book_sizeof_chapter);
    std.debug.assert(@sizeOf(BookNode) == k_book_sizeof_node);
    std.debug.assert(@sizeOf(BookAttr) == k_book_sizeof_attr);
    std.debug.assert(@sizeOf(BookStylesheet) == k_book_sizeof_stylesheet);
    std.debug.assert(@sizeOf(BookImage) == k_book_sizeof_image);
    std.debug.assert(@sizeOf(ImgdecScratch) == 5 * @sizeOf(usize));
}

test "rabook_types: ABI struct sizes match binary format constants" {
    const testing = std.testing;
    try testing.expectEqual(@as(usize, k_book_sizeof_header), @sizeOf(BookHeader));
    try testing.expectEqual(@as(usize, k_book_sizeof_chapter), @sizeOf(BookChapter));
    try testing.expectEqual(@as(usize, k_book_sizeof_node), @sizeOf(BookNode));
    try testing.expectEqual(@as(usize, k_book_sizeof_attr), @sizeOf(BookAttr));
    try testing.expectEqual(@as(usize, k_book_sizeof_stylesheet), @sizeOf(BookStylesheet));
    try testing.expectEqual(@as(usize, k_book_sizeof_image), @sizeOf(BookImage));
}
