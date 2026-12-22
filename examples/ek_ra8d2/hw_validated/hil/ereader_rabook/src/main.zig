//! Headless HIL gate: load a compiled `.rabook` and render it (small to large).

const std = @import("std");
const abi = @import("reflow_api.zig");
const rabook = @import("rabook_fixture.zig");
extern const k_ahem_ttf: u8;
extern const k_ahem_ttf_len: u32;
extern const k_rabook_gray8_fixture: u8;
extern const k_rabook_gray8_fixture_len: u32;

const k_ra8_ok: u32 = 0;
const k_ra8_gfx_format_rgb565: u8 = 2;
const k_book_image_gray4: u8 = 0;
const k_book_pixfmt_gray8: u8 = 1;

const k_erb_fb_w: u16 = 128;
const k_erb_fb_h: u16 = 160;
const k_erb_font_px: u16 = 16;
const k_erb_ink: u32 = 0xFF101010;
const k_erb_link_col: u32 = 0xFF2A52BE;
const k_erb_bg: u32 = 0xF4F0E8;
const k_erb_xhtml_cap: usize = 2048;
const k_erb_uart_baud: u32 = 115200;
const k_erb_fnv_offset: u32 = 2166136261;
const k_erb_fnv_prime: u32 = 16777619;

const k_erb_gray4_levels: u32 = 16;
const k_erb_level_count: usize = 256;
const k_erb_img_max_px: u32 = 96 * 48;

const BookHeader = extern struct {
    magic: [8]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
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

const BookImage = extern struct {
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

comptime {
    if (@sizeOf(BookHeader) != 100) @compileError("BookHeader size mismatch");
    if (@sizeOf(BookImage) != 24) @compileError("BookImage size mismatch");
}

extern fn ra8_board_bringup(cfg: *const abi.BringupCfg, out: *abi.BringupOut) u32;
inline fn ra8_sdramc_init() u32 {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32;
extern fn ra8_isr_globals_enable() void;
inline fn fw_gfx_init(fb: *anyopaque, width: u16, height: u16, format: u8) u32 {
    const Abi = struct {
        extern fn fw_gfx_init(fb: *anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init(fb, width, height, format));
}
inline fn fw_gfx_clear(color: u32) u32 {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
inline fn fw_gfx_blit_gray8(src: [*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) u32 {
    const Abi = struct {
        extern fn fw_gfx_blit_gray8(src: [*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_blit_gray8(src, w, h, dst_x, dst_y));
}
inline fn book_validate(base: *const anyopaque, size: usize) u32 {
    const Abi = struct {
        extern fn book_validate(base: *const anyopaque, size: usize) callconv(.c) u16;
    };
    return @intCast(Abi.book_validate(base, size));
}
extern fn book_chapter_to_xhtml(
    base: *const anyopaque,
    chapter_idx: u32,
    out: [*]u8,
    cap: usize,
    out_len: *usize,
) u32;
extern fn reflow_init(
    viewport_w: u16,
    viewport_h: u16,
    font_data: [*]const u8,
    font_len: usize,
    font_px: u16,
    body_color: u32,
    link_color: u32,
    out_engine: *abi.Reflow,
) u32;
extern fn reflow_layout_chapter(
    engine: *abi.Reflow,
    xhtml_buf: [*]const u8,
    xhtml_len: usize,
    out_total_pages: *u32,
) u32;
extern fn reflow_render_page(engine: *const abi.Reflow, page_idx: u32, framebuffer: *anyopaque) u32;
extern fn reflow_get_page_count(engine: *const abi.Reflow, out_count: *u32) u32;

var s_framebuffer: [k_erb_fb_h * k_erb_fb_w]u16 align(4) linksection(".dtcm_bss") = undefined;
var s_engine: abi.Reflow = .{};
var s_xhtml: [k_erb_xhtml_cap]u8 = undefined;

fn bookHeader(base: [*]const u8) *const BookHeader {
    return @ptrCast(@alignCast(base));
}

fn bookImages(base: [*]const u8) [*]const BookImage {
    return @ptrCast(@alignCast(base + bookHeader(base).image_off));
}

fn bookImageData(base: [*]const u8, img: *const BookImage) [*]const u8 {
    return base + bookHeader(base).image_pool_off + img.data_off;
}

fn print(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt(msg: []const u8) noreturn {
    print(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn printHex(value: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    print(&buf);
}

fn printUint(v_in: u32) void {
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (v > 0 and n < 10) {
        buf[n] = @intCast('0' + (v % 10));
        n += 1;
        v /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        print(buf[n - 1 - i ..][0..1]);
    }
}

fn hashFb(seed: u32) u32 {
    const bytes = std.mem.sliceAsBytes(&s_framebuffer);
    var hsh = seed;
    for (bytes) |b| {
        hsh = (hsh ^ b) *% k_erb_fnv_prime;
    }
    return hsh;
}

fn renderAll(out_hash: *u32) u32 {
    var pages: u32 = 0;
    _ = reflow_get_page_count(&s_engine, &pages);
    var hsh: u32 = k_erb_fnv_offset;
    for (0..pages) |p| {
        _ = fw_gfx_clear(k_erb_bg);
        _ = reflow_render_page(&s_engine, @intCast(p), &s_framebuffer);
        hsh = hashFb(hsh);
    }
    out_hash.* = hsh;
    return pages;
}

fn renderChapter(book: [*]const u8, chapter_idx: u32) void {
    var xlen: usize = 0;
    if (book_chapter_to_xhtml(book, chapter_idx, &s_xhtml, k_erb_xhtml_cap, &xlen) != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL book\r\n");
    }
    var pages: u32 = 0;
    if (reflow_layout_chapter(&s_engine, &s_xhtml, xlen, &pages) != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL layout\r\n");
    }
    var hash: u32 = 0;
    const rendered = renderAll(&hash);

    print(" ch");
    printUint(chapter_idx);
    print(" p=");
    printUint(rendered);
    print(" crc=");
    printHex(hash);
}

fn distinctLevels(px: [*]const u8, n: u32) u32 {
    var seen: [k_erb_level_count]bool = @splat(false);
    var distinct: u32 = 0;
    const lim = if (n < k_erb_img_max_px) n else k_erb_img_max_px;
    for (0..lim) |i| {
        if (!seen[px[i]]) {
            seen[px[i]] = true;
            distinct += 1;
        }
    }
    return distinct;
}

fn renderImage() void {
    const img_book: [*]const u8 = @ptrCast(&k_rabook_gray8_fixture);
    if (book_validate(img_book, k_rabook_gray8_fixture_len) != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL book\r\n");
    }
    const hdr = bookHeader(img_book);
    if (hdr.image_count == 0) {
        panicHalt("ereader-rabook-hil: FAIL book\r\n");
    }
    const im = &bookImages(img_book)[0];
    const npx: u32 = @as(u32, im.width) * @as(u32, im.height);
    if (im.format != k_book_image_gray4 or
        im.pixel_format != k_book_pixfmt_gray8 or
        im.raw_size != npx or
        npx == 0 or
        npx > k_erb_img_max_px)
    {
        panicHalt("ereader-rabook-hil: FAIL book\r\n");
    }
    const px = bookImageData(img_book, im);
    if (distinctLevels(px, npx) <= k_erb_gray4_levels) {
        panicHalt("ereader-rabook-hil: FAIL book\r\n");
    }

    _ = fw_gfx_clear(k_erb_bg);
    _ = fw_gfx_blit_gray8(px, im.width, im.height, 0, 0);

    print(" img ");
    printUint(im.width);
    print("x");
    printUint(im.height);
    print(" gray8");
}

pub fn main() void {
    const bringup_cfg: abi.BringupCfg = .{ .console_baud = k_erb_uart_baud };
    var bringup_out: abi.BringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL init\r\n");
    }
    if (ra8_sdramc_init() != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL init\r\n");
    }
    ra8_isr_globals_enable();
    print("ereader-rabook-hil: boot\r\n");

    const book: [*]const u8 = &rabook.k_rabook_fixture;
    if (book_validate(book, rabook.k_rabook_fixture_len) != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL book\r\n");
    }
    const chapters = bookHeader(book).chapter_count;

    if (fw_gfx_init(&s_framebuffer, k_erb_fb_w, k_erb_fb_h, k_ra8_gfx_format_rgb565) != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL init\r\n");
    }
    if (reflow_init(
        k_erb_fb_w,
        k_erb_fb_h,
        @ptrCast(&k_ahem_ttf),
        k_ahem_ttf_len,
        k_erb_font_px,
        k_erb_ink,
        k_erb_link_col,
        &s_engine,
    ) != k_ra8_ok) {
        panicHalt("ereader-rabook-hil: FAIL init\r\n");
    }

    print("ereader-rabook-hil: chapters=");
    printUint(chapters);
    for (0..chapters) |ci| {
        renderChapter(book, @intCast(ci));
    }
    renderImage();
    print(" ok\r\n");

    while (true) {
        asm volatile ("wfi");
    }
}
