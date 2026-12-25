//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Paged book-source layer: copy-out reads over fw_vmem (RA8FW-1249).
//! Ported 1:1 from apps/shared_libs/fw_book/src/book_paged.c, deleted in the
//! same commit. A source is either resident (a validated blob base; reads
//! are a memcpy) or paged (an fw_vmem cache fronting an ra8_vsource
//! object; reads fault frames in and copy the requested slice out).
//! book_src_read is the single primitive the image and DOM-walk paths build
//! on, and the paged path pins at most one frame at a time, so the resident
//! working set stays bounded by the cache budget.
//!
//! The seven C ABI symbols (book_src_resident, book_src_paged,
//! book_src_read, book_src_image, book_src_image_rect,
//! book_chapter_text_src, book_src_prefetch_chapter) stay exported for the
//! C test suites (test_book_paged_edge.c, test_book_image_rect.c) and every
//! C caller. The shared leaf seams (priv_book_is_block,
//! priv_book_emit_text, priv_book_emit_break) and the resident fast path
//! (book_chapter_text) still live in book_xhtml.c / book.c, which stay C;
//! the port externs them until those TUs port, and the vmem cache API
//! stays extern to libs/fw_mem.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
pub const wire = @import("book_stream_wire.zig");
const xhtml = @import("book_xhtml.zig");

// ---- ra8_err_t (`fw_core` error codes) --------------
const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;

/// Byte length of one record and the fixed 100-byte header.
const k_book_sizeof_header: u32 = 100;
const k_book_sizeof_chapter: u32 = 12;
const k_book_sizeof_node: u32 = 24;
const k_book_sizeof_image: u32 = 24;

/// Absent index.
const k_book_nil: u32 = 0xFFFFFFFF;
const k_book_node_text: u8 = 1;
const k_book_image_gray4: u8 = 0;
const k_book_pixfmt_gray4: u8 = 0;
const k_book_pixfmt_gray8: u8 = 1;

// ---- Loop-bound headroom (book_paged_bound_t, NASA Rule 2) -----------------
/// A copy of `len` bytes spans at most `ceil(len/frame_bytes) + 1` frames
/// (a leading partial frame plus full frames); the +2 guard covers the
/// partial head and tail so the bounded loop can never spin.
const k_book_paged_span_pad: u32 = 2;
/// Smallest accepted frame size (Rule-2 bound).
const k_book_paged_min_frame: u32 = 2;

// ---- 4bpp nibble packing + the per-read pixel budget (no magic numbers) ----
const k_book_gray4_nib_lo: u8 = 0x0F;
const k_book_gray4_nib_sh: u3 = 4;
const k_book_gray4_ppb: u32 = 2;
const k_book_rect_chunk_px: u32 = 512;
const k_book_rect_chunk_pad: u32 = 2;

// ---- Staging sizes and loop bounds for the paged text walk -----------------
const k_book_paged_strbuf: u32 = 256;
const k_book_paged_tagbuf: u32 = 64;
const k_book_paged_pad: u32 = 2;
const k_book_xhtml_stack: u32 = 512;
const k_book_xhtml_iter_x: u32 = 4;

/// `fw_vmem_t` stays opaque: the cache lives in libs/fw_mem (pure Zig).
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

pub const BookChapter = extern struct {
    title_off: u32 = 0,
    href_off: u32 = 0,
    root_node: u32 = 0,
};

/// Host-order mirror of `book_src_t`.
pub const BookSrc = extern struct {
    base: ?[*]const u8 = null,
    vm: ?*anyopaque = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u32 = 0,
    hdr: wire.BookHeader = .{},

    comptime {
        const hdr_offset = @sizeOf(?[*]const u8) + @sizeOf(?*anyopaque) + 4 + 4 + 4;
        if (@offsetOf(@This(), "hdr") != hdr_offset or
            @sizeOf(@This()) != hdr_offset + k_book_sizeof_header)
        {
            @compileError("book_src_t layout drift");
        }
    }
};

// The shared leaf seams and the resident fast path live in book_xhtml.zig
// (RA8FW-1250); the port externs them through the unchanged C ABI.
pub const RealSeams = struct {
    pub const isBlock = xhtml.priv_book_is_block;
    pub const emitText = xhtml.priv_book_emit_text;
    pub const emitBreak = xhtml.priv_book_emit_break;
    pub const chapterText = xhtml.book_chapter_text;
    pub fn vmemGet(vm: *anyopaque, object_id: u32, offset: u64, out_page: *?*anyopaque) ra8_err_t {
        if (!std.mem.isAligned(@intFromPtr(vm), @alignOf(fw_mem.vmem.State))) return k_ra8_err_invalid_arg;
        const pager: *fw_mem.vmem.State = @ptrCast(@alignCast(vm));
        return fw_mem.Pages.get(pager, object_id, offset, out_page).code();
    }

    pub fn vmemPut(vm: *anyopaque, page: *anyopaque) ra8_err_t {
        if (!std.mem.isAligned(@intFromPtr(vm), @alignOf(fw_mem.vmem.State))) return k_ra8_err_invalid_arg;
        const pager: *fw_mem.vmem.State = @ptrCast(@alignCast(vm));
        return fw_mem.Pages.put(pager, @ptrCast(page)).code();
    }

    pub fn vmemPrefetch(vm: *anyopaque, object_id: u32, offset: u64) ra8_err_t {
        if (!std.mem.isAligned(@intFromPtr(vm), @alignOf(fw_mem.vmem.State))) return k_ra8_err_invalid_arg;
        const pager: *fw_mem.vmem.State = @ptrCast(@alignCast(vm));
        return fw_mem.Pages.prefetch(pager, object_id, offset).code();
    }
};

pub fn For(comptime Seams: type) type {
    return struct {
        const Self = @This();
        // ---- Source binding --------------------------------------------------------

        /// Bind a resident (already-inflated, fully resident) book as a source: the
        /// zero-copy fast path, reads become `base + off`.
        pub fn book_src_resident(out: ?*BookSrc, base: ?*const anyopaque, size: u32) ra8_err_t {
            const o = out orelse return k_ra8_err_null_ptr;
            const raw_base = base orelse return k_ra8_err_null_ptr;
            if (size < k_book_sizeof_header) return k_ra8_err_invalid_size;
            const raw: [*]const u8 = @ptrCast(raw_base);
            o.base = raw;
            o.vm = null;
            o.object_id = 0;
            o.frame_bytes = 0;
            o.size = size;
            @memcpy(std.mem.asBytes(&o.hdr), raw[0..k_book_sizeof_header]);
            return k_ra8_ok;
        }

        /// Bind a paged book source over an fw_vmem cache + ra8_vsource object:
        /// reads fault frames in through the cache and copy the requested slice out.
        pub fn book_src_paged(out: ?*BookSrc, vm: ?*anyopaque, object_id: u32, frame_bytes: u32, size: u32) ra8_err_t {
            const o = out orelse return k_ra8_err_null_ptr;
            const v = vm orelse return k_ra8_err_null_ptr;
            // frame_bytes >= 2 keeps the copy-out loop bound (len/frame_bytes + 2)
            // provably non-overflowing for any uint32_t len.
            if ((size == 0) or (frame_bytes < k_book_paged_min_frame)) {
                return k_ra8_err_invalid_size;
            }
            o.base = null;
            o.vm = v;
            o.object_id = object_id;
            o.frame_bytes = frame_bytes;
            o.size = size;
            // Cache the header so its fields never fault during a walk.
            return Self.book_src_read(o, 0, @ptrCast(&o.hdr), k_book_sizeof_header);
        }

        // ---- Copy-out reads --------------------------------------------------------

        /// Copy a byte range out of a paged source, frame by frame: walks `len`
        /// bytes at `off` through the cache, pinning the frame holding the current
        /// offset, copying the overlapping slice, and releasing it before advancing.
        fn internalBookSrcReadPaged(src: *const BookSrc, off: u32, dst: [*]u8, len: u32) ra8_err_t {
            const vm = src.vm orelse return k_ra8_err_invalid_state;
            if (src.frame_bytes < k_book_paged_min_frame) return k_ra8_err_invalid_state;
            var d = dst;
            var cur: u32 = off;
            var remaining: u32 = len;
            const max_iter: u32 = (len / src.frame_bytes) + k_book_paged_span_pad;
            var it: u32 = 0;
            while ((it < max_iter) and (remaining > 0)) : (it += 1) {
                var page: ?*anyopaque = null;
                const ge = Seams.vmemGet(vm, src.object_id, cur, &page);
                if (ge != k_ra8_ok) return ge;
                const page_ptr = page orelse return k_ra8_err_invalid_state;
                const in_frame: u32 = cur % src.frame_bytes;
                const avail: u32 = src.frame_bytes - in_frame;
                const n: u32 = if (remaining < avail) remaining else avail;
                const bytes: [*]const u8 = @ptrCast(page_ptr);
                @memcpy(d[0..n], bytes[in_frame..][0..n]);
                const pe = Seams.vmemPut(vm, page_ptr);
                if (pe != k_ra8_ok) return pe;
                d += n;
                cur += n;
                remaining -= n;
            }
            return if (remaining == 0) k_ra8_ok else k_ra8_err_out_of_range;
        }

        /// The single copy-out primitive the walkers build on: resident mode is a
        /// memcpy, paged mode faults frames in one at a time.
        pub fn book_src_read(src: ?*const BookSrc, off: u32, dst: ?*anyopaque, len: u32) ra8_err_t {
            const s = src orelse return k_ra8_err_null_ptr;
            const d_raw = dst orelse return k_ra8_err_null_ptr;
            if ((@as(u64, off) + @as(u64, len)) > s.size) return k_ra8_err_out_of_range;
            if (len == 0) return k_ra8_ok;
            if (s.base) |b| {
                const d: [*]u8 = @ptrCast(d_raw);
                @memcpy(d[0..len], b[off..][0..len]);
                return k_ra8_ok;
            }
            if (s.vm == null) return k_ra8_err_invalid_state;
            return internalBookSrcReadPaged(s, off, @ptrCast(d_raw), len);
        }

        // ---- Image sub-rect reads --------------------------------------------------
        // The image-pool addressing contract -- descriptor stride, pool base, 4bpp
        // nibble packing, and odd-width parity -- lives here in the library that
        // owns the format, not open-coded in every image renderer.

        /// Unpack one horizontal gray4 run `[x, x+w)` of source row `ry` to gray8.
        /// The high nibble is the even flat index, the low nibble the odd; a 4-bit
        /// sample expands to gray8 by replicating the nibble into both halves.
        fn internalBookImageRow(src: *const BookSrc, img: *const BookImage, x: u32, ry: u32, w: u32, out: [*]u8) ra8_err_t {
            const row_flat: u32 = (ry *% @as(u32, img.width)) +% x;
            var packed_buf: [(k_book_rect_chunk_px / k_book_gray4_ppb) + 1]u8 = undefined;
            var done: u32 = 0;
            const max_iter: u32 = (w / k_book_rect_chunk_px) + k_book_rect_chunk_pad;
            var it: u32 = 0;
            while (it < max_iter) : (it += 1) {
                if (done >= w) {
                    break; // whole run unpacked; the count bound above is the loop invariant
                }
                const remain: u32 = w - done;
                const cpx: u32 = if (remain < k_book_rect_chunk_px) remain else k_book_rect_chunk_px;
                const flat0: u32 = std.math.add(u32, row_flat, done) catch return k_ra8_err_out_of_range;
                const flat_end: u32 = std.math.add(u32, flat0, cpx - 1) catch return k_ra8_err_out_of_range;
                const first: u32 = flat0 >> 1;
                const last: u32 = flat_end >> 1;
                const n: u32 = (last - first) + 1;
                if (n > packed_buf.len) return k_ra8_err_out_of_range;
                const off: u64 = @as(u64, src.hdr.image_pool_off) + @as(u64, img.data_off) + @as(u64, first);
                if ((off + n) > src.size) {
                    return k_ra8_err_out_of_range; // descriptor / geometry points past the blob
                }
                const re = Self.book_src_read(src, @intCast(off), @ptrCast(&packed_buf), n);
                if (re != k_ra8_ok) {
                    return re;
                }
                var i: u32 = 0;
                while (i < cpx) : (i += 1) {
                    const flat: u32 = flat0 +% i;
                    const byte: u8 = packed_buf[(flat >> 1) - first];
                    const nib: u8 = if ((flat & 1) != 0) (byte & k_book_gray4_nib_lo) else (byte >> k_book_gray4_nib_sh);
                    out[done + i] = (nib << k_book_gray4_nib_sh) | nib;
                }
                done += cpx;
            }
            return if (done == w) k_ra8_ok else k_ra8_err_out_of_range;
        }

        /// Copy one horizontal gray8 run `[x, x+w)` of source row `ry` into `out`:
        /// no nibble packing, the run maps to a single contiguous pool span.
        fn internalBookImageRowGray8(src: *const BookSrc, img: *const BookImage, x: u32, ry: u32, w: u32, out: [*]u8) ra8_err_t {
            const row_flat: u32 = (ry *% @as(u32, img.width)) +% x;
            const off: u64 = @as(u64, src.hdr.image_pool_off) + @as(u64, img.data_off) + @as(u64, row_flat);
            // Single exit: a span leaving the blob is an out-of-range read.
            var re: ra8_err_t = k_ra8_err_out_of_range;
            if ((off + w) <= src.size) {
                re = Self.book_src_read(src, @intCast(off), @ptrCast(out), w);
            }
            return re;
        }

        /// Copy one image descriptor out of the blob's image table by index.
        pub fn book_src_image(src: ?*const BookSrc, idx: u32, out_img: ?*BookImage) ra8_err_t {
            const s = src orelse return k_ra8_err_null_ptr;
            const oi = out_img orelse return k_ra8_err_null_ptr;
            if (idx >= s.hdr.image_count) return k_ra8_err_invalid_arg;
            const off64: u64 = @as(u64, s.hdr.image_off) + @as(u64, idx) * @as(u64, k_book_sizeof_image);
            if (off64 > std.math.maxInt(u32)) return k_ra8_err_invalid_arg;
            const off: u32 = @intCast(off64);
            return Self.book_src_read(s, off, oi, k_book_sizeof_image);
        }

        /// Read a sub-rectangle of a bound image as unpacked gray8: gray4
        /// nibble-unpacks 2px/byte, gray8 copies 1px/byte verbatim; SVG has no
        /// pixel grid and is refused.
        pub fn book_src_image_rect(src: ?*const BookSrc, img: ?*const BookImage, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) ra8_err_t {
            const s = src orelse return k_ra8_err_null_ptr;
            const im = img orelse return k_ra8_err_null_ptr;
            const out_ptr = out orelse return k_ra8_err_null_ptr;
            // Readable raster of a known depth (one decision, single exit):
            // book_validate() already refuses any other depth; this also guards a
            // corrupt descriptor.
            const pf: u8 = im.pixel_format;
            if ((im.format != k_book_image_gray4) or
                ((pf != k_book_pixfmt_gray4) and (pf != k_book_pixfmt_gray8)))
            {
                return k_ra8_err_invalid_arg;
            }
            if ((w == 0) or (h == 0) or (out_stride < w)) return k_ra8_err_invalid_arg;
            if ((@as(u64, x) + @as(u64, w)) > im.width or
                (@as(u64, y) + @as(u64, h)) > im.height)
            {
                return k_ra8_err_out_of_range; // sub-rect not fully inside the image
            }
            const is_gray8 = pf == k_book_pixfmt_gray8;
            var row: u32 = 0;
            while (row < h) : (row += 1) {
                const dst = out_ptr + (@as(usize, row) * @as(usize, out_stride));
                const re = if (is_gray8)
                    internalBookImageRowGray8(s, im, x, y + row, w, dst)
                else
                    internalBookImageRow(s, im, x, y + row, w, dst);
                if (re != k_ra8_ok) return re;
            }
            return k_ra8_ok;
        }

        // ---- Paged plain-text extraction ------------------------------------------
        // Same output as book_chapter_text but the DOM is read frame-by-frame
        // through a book_src_t / fw_vmem cache, so a book that exceeds the
        // resident budget is walked with a bounded working set. The resident path
        // delegates to the untouched, byte-identical fast path in book.c.

        /// Read one DOM node record out of a paged/resident book source by index.
        fn internalPagedNode(src: *const BookSrc, idx: u32, out: *BookNode) ra8_err_t {
            const off64: u64 = @as(u64, src.hdr.node_off) + @as(u64, idx) * @as(u64, k_book_sizeof_node);
            if (off64 > std.math.maxInt(u32)) return k_ra8_err_invalid_arg;
            const off: u32 = @intCast(off64);
            return Self.book_src_read(src, off, @ptrCast(out), k_book_sizeof_node);
        }

        /// Copy a short NUL-terminated string (a tag name) out into a buffer, NUL-
        /// terminating at the first embedded NUL or at the buffer end.
        fn internalPagedStrShort(src: *const BookSrc, abs_off: u32, buf: [*]u8, cap: u32) ra8_err_t {
            if (cap == 0) return k_ra8_err_invalid_size;
            if (abs_off >= src.size) return k_ra8_err_out_of_range;
            const remain: u32 = src.size - abs_off;
            const want: u32 = cap - 1;
            const chunk: u32 = if (remain < want) remain else want;
            const re = Self.book_src_read(src, abs_off, @ptrCast(buf), chunk);
            if (re != k_ra8_ok) {
                return re;
            }
            var nlen: u32 = 0;
            while ((nlen < chunk) and (buf[nlen] != 0)) {
                nlen += 1;
            }
            buf[nlen] = 0;
            return k_ra8_ok;
        }

        /// Emit one text run from a paged source, collapsing whitespace: streams
        /// the NUL-terminated run at `abs_off` through a staging buffer in
        /// strbuf-sized chunks, calling the shared priv_book_emit_text on each.
        fn internalPagedEmitRun(src: *const BookSrc, abs_off: u32, out: [*]u8, cap: usize, pos: *usize, at_break: *bool, io_err: *ra8_err_t) bool {
            var buf: [k_book_paged_strbuf]u8 = undefined;
            var off: u32 = abs_off;
            const max_iter: u32 = (src.size / (k_book_paged_strbuf - 1)) + k_book_paged_pad;
            var it: u32 = 0;
            while (it < max_iter) : (it += 1) {
                if (off >= src.size) {
                    return true; // Ran to blob end without a NUL (degenerate); treat as done.
                }
                const remain: u32 = src.size - off;
                const want: u32 = k_book_paged_strbuf - 1;
                const chunk: u32 = if (remain < want) remain else want;
                const re = Self.book_src_read(src, off, @ptrCast(&buf), chunk);
                if (re != k_ra8_ok) {
                    io_err.* = re;
                    return false;
                }
                var nlen: u32 = 0;
                while ((nlen < chunk) and (buf[nlen] != 0)) {
                    nlen += 1;
                }
                buf[nlen] = 0;
                if (!Seams.emitText(out, cap, pos, @ptrCast(&buf), at_break)) {
                    return false; // Output overflow.
                }
                if (nlen < chunk) {
                    return true; // Hit the real NUL terminator.
                }
                off += nlen; // nlen == chunk: advance and read the next chunk.
            }
            return true;
        }

        /// Process one popped node in the paged text walk: reads the node, pushes
        /// its sibling, then either emits a text run or, for an element, inserts a
        /// block break (priv_book_is_block over a staged tag name) and pushes its
        /// first child.
        fn internalPagedVisitNode(src: *const BookSrc, n: u32, out: [*]u8, cap: usize, pos: *usize, at_break: *bool, stack: [*]u32, sp: *usize, io_err: *ra8_err_t) bool {
            var node: BookNode = std.mem.zeroes(BookNode);
            const ne = internalPagedNode(src, n, &node);
            if (ne != k_ra8_ok) {
                io_err.* = ne;
                return false;
            }
            if (sp.* >= k_book_xhtml_stack) {
                return false;
            }
            stack[sp.*] = node.next_sibling; // sibling chain after this subtree
            sp.* += 1;
            if (node.kind == k_book_node_text) {
                const str_off = std.math.add(u32, src.hdr.string_off, node.text_off) catch return false;
                return internalPagedEmitRun(src, str_off, out, cap, pos, at_break, io_err);
            }
            var tag: [k_book_paged_tagbuf]u8 = std.mem.zeroes([k_book_paged_tagbuf]u8);
            const tag_off = std.math.add(u32, src.hdr.string_off, node.name_off) catch return false;
            const te = internalPagedStrShort(src, tag_off, &tag, k_book_paged_tagbuf);
            if (te != k_ra8_ok) {
                io_err.* = te;
                return false;
            }
            var ok = true;
            if (Seams.isBlock(@ptrCast(&tag))) {
                ok = Seams.emitBreak(out, cap, pos, at_break);
            }
            if (ok and (sp.* < k_book_xhtml_stack)) {
                stack[sp.*] = node.first_child; // descend, pre-order
                sp.* += 1;
            }
            return ok;
        }

        /// Explicit DFS stack (2 KiB) kept in module-static storage so the walk
        /// frame stays within the stack-usage budget; iterative (no recursion) and
        /// single-threaded, so the shared buffer never overlaps.
        var s_paged_stack: [k_book_xhtml_stack]u32 = undefined;

        /// Bounded pre-order text walk over a paged book source: identical
        /// iterative, recursion-free pre-order traversal as the resident walk,
        /// dispatching each popped node through the paged visitors. At most one
        /// cache frame is pinned at a time.
        fn internalWalkTextPaged(src: *const BookSrc, root: u32, node_count: u32, out: [*]u8, cap: usize, pos: *usize, io_err: *ra8_err_t) bool {
            const stack: [*]u32 = &s_paged_stack;
            var sp: usize = 0;
            var ok = true;
            var at_break = true;
            stack[0] = root;
            sp += 1;

            const max_iter: u32 = (node_count *| k_book_xhtml_iter_x) +| k_book_xhtml_stack;
            var guard: u32 = 0;
            while ((sp > 0) and ok and (guard < max_iter)) {
                guard += 1;
                sp -= 1;
                const n = stack[sp];
                if (n == k_book_nil) {
                    continue;
                }
                ok = internalPagedVisitNode(src, n, out, cap, pos, &at_break, stack, &sp, io_err);
            }
            return ok and (guard < max_iter);
        }

        /// Chapter plain text over a bound source: resident sources delegate to
        /// the untouched fast path (book_chapter_text), paged sources read the
        /// chapter record then walk the DOM frame-by-frame.
        pub fn book_chapter_text_src(src: ?*const BookSrc, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) ra8_err_t {
            const s = src orelse return k_ra8_err_null_ptr;
            const out_ptr = out orelse return k_ra8_err_null_ptr;
            const out_len_ptr = out_len orelse return k_ra8_err_null_ptr;
            if (chapter_idx >= s.hdr.chapter_count) return k_ra8_err_invalid_arg;
            // Resident source: delegate to the untouched, byte-identical fast path.
            if (s.base) |b| return Seams.chapterText(b, chapter_idx, out_ptr, cap, out_len_ptr);
            // Paged source: read the chapter record, then walk the DOM frame-by-frame.
            var chap: BookChapter = std.mem.zeroes(BookChapter);
            const coff64: u64 = @as(u64, s.hdr.chapter_off) + @as(u64, chapter_idx) * @as(u64, k_book_sizeof_chapter);
            if (coff64 > std.math.maxInt(u32)) return k_ra8_err_invalid_arg;
            const coff: u32 = @intCast(coff64);
            const ce = Self.book_src_read(s, coff, @ptrCast(&chap), k_book_sizeof_chapter);
            if (ce != k_ra8_ok) return ce;
            var pos: usize = 0;
            var io_err: ra8_err_t = k_ra8_ok;
            if (!internalWalkTextPaged(s, chap.root_node, s.hdr.node_count, out_ptr, cap, &pos, &io_err)) {
                return if (io_err != k_ra8_ok) io_err else k_ra8_err_invalid_size;
            }
            out_len_ptr.* = pos;
            return k_ra8_ok;
        }

        /// Warm a paged cache for a chapter: resolves the chapter's root DOM node
        /// (the first content range the walk reads) and prefetches it; a resident
        /// (or unbound) source has no cache.
        pub fn book_src_prefetch_chapter(src: ?*const BookSrc, chapter_idx: u32) ra8_err_t {
            const s = src orelse return k_ra8_err_null_ptr;
            // Prefetch warms a paged cache; a resident (or unbound) source has none.
            const vm = s.vm orelse return k_ra8_err_invalid_state;
            if (chapter_idx >= s.hdr.chapter_count) return k_ra8_err_invalid_arg;
            var chap: BookChapter = std.mem.zeroes(BookChapter);
            const coff64: u64 = @as(u64, s.hdr.chapter_off) + @as(u64, chapter_idx) * @as(u64, k_book_sizeof_chapter);
            if (coff64 > std.math.maxInt(u32)) return k_ra8_err_invalid_arg;
            const coff: u32 = @intCast(coff64);
            const ce = Self.book_src_read(s, coff, @ptrCast(&chap), k_book_sizeof_chapter);
            if (ce != k_ra8_ok) return ce;
            // u64 offset math cannot overflow; an out-of-range root_node simply
            // faults in the loader and is returned verbatim (best-effort).
            const noff: u64 = @as(u64, s.hdr.node_off) + (@as(u64, chap.root_node) * k_book_sizeof_node);
            return Seams.vmemPrefetch(vm, s.object_id, noff);
        }
    };
}

const prod = For(RealSeams);

pub fn book_src_resident(out: ?*BookSrc, base: ?*const anyopaque, size: u32) callconv(.c) ra8_err_t {
    return prod.book_src_resident(out, base, size);
}

pub fn book_src_paged(out: ?*BookSrc, vm: ?*anyopaque, object_id: u32, frame_bytes: u32, size: u32) callconv(.c) ra8_err_t {
    return prod.book_src_paged(out, vm, object_id, frame_bytes, size);
}

pub fn book_src_read(src: ?*const BookSrc, off: u32, dst: ?*anyopaque, len: u32) callconv(.c) ra8_err_t {
    return prod.book_src_read(src, off, dst, len);
}

pub fn book_src_image(src: ?*const BookSrc, idx: u32, out_img: ?*BookImage) callconv(.c) ra8_err_t {
    return prod.book_src_image(src, idx, out_img);
}

pub fn book_src_image_rect(src: ?*const BookSrc, img: ?*const BookImage, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) callconv(.c) ra8_err_t {
    return prod.book_src_image_rect(src, img, x, y, w, h, out, out_stride);
}

pub fn book_chapter_text_src(src: ?*const BookSrc, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t {
    return prod.book_chapter_text_src(src, chapter_idx, out, cap, out_len);
}

pub fn book_src_prefetch_chapter(src: ?*const BookSrc, chapter_idx: u32) callconv(.c) ra8_err_t {
    return prod.book_src_prefetch_chapter(src, chapter_idx);
}

const test_sut = @This();

const impl = test_sut.For(FakeSeams);

// ---- Shared leaf seams (book_xhtml.zig since RA8FW-1250) -------------------
// Faithful mirrors so the walk output matches the resident behaviour the C
// tests pin; this test module links no archive and imports no other book
// TU, so it carries its own copies.

fn internalEmit(out: [*]u8, cap: usize, pos: *usize, bytes: []const u8) bool {
    if (pos.* + bytes.len > cap) return false;
    @memcpy(out[pos.*..][0..bytes.len], bytes);
    pos.* += bytes.len;
    return true;
}

fn stubIsBlock(name: [*:0]const u8) callconv(.c) bool {
    const blocks = [_][]const u8{
        "p",      "h1",         "h2",      "h3",    "h4",     "h5",      "h6",         "li",
        "ul",     "ol",         "div",     "br",    "hr",     "section", "tr",         "pre",
        "header", "blockquote", "article", "aside", "footer", "figure",  "figcaption",
    };
    const s = std.mem.span(name);
    for (blocks) |b| {
        if (std.mem.eql(u8, s, b)) return true;
    }
    return false;
}

fn stubEmitText(out: [*]u8, cap: usize, pos: *usize, str: [*:0]const u8, at_break: *bool) callconv(.c) bool {
    var i: usize = 0;
    while (str[i] != 0) : (i += 1) {
        const c = str[i];
        const ws = (c == ' ') or (c == '\t') or (c == '\n') or (c == '\r');
        if (!ws) {
            if (!internalEmit(out, cap, pos, &[1]u8{c})) return false;
            at_break.* = false;
            continue;
        }
        if (at_break.*) continue;
        if (!internalEmit(out, cap, pos, " ")) return false;
        at_break.* = true;
    }
    return true;
}

fn stubEmitBreak(out: [*]u8, cap: usize, pos: *usize, at_break: *bool) callconv(.c) bool {
    while ((pos.* > 0) and (out[pos.* - 1] == ' ')) {
        pos.* -= 1;
    }
    at_break.* = true;
    if ((pos.* > 0) and (out[pos.* - 1] == '\n')) {
        return true;
    }
    return internalEmit(out, cap, pos, "\n");
}

fn stubChapterText(base: [*]const u8, chapter_idx: u32, out: [*]u8, cap: usize, out_len: *usize) callconv(.c) u16 {
    _ = base;
    _ = chapter_idx;
    const s = "RESIDENT";
    if (cap < s.len) return k_ra8_err_invalid_size;
    @memcpy(out[0..s.len], s);
    out_len.* = s.len;
    return k_ra8_ok;
}

// ---- Fake fw_vmem: one static frame cache over a backing blob -------------

const FakeVm = struct {
    backing: []const u8 = &.{},
    frame_bytes: u32 = 4,
    fault_code: u16 = 0,
    puts: u32 = 0,
    frame: [256]u8 = undefined,
    prefetches: [8]u64 = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
    prefetch_count: usize = 0,
};

var g_vm = FakeVm{};

const FakeSeams = struct {
    pub const isBlock = stubIsBlock;
    pub const emitText = stubEmitText;
    pub const emitBreak = stubEmitBreak;
    pub const chapterText = stubChapterText;
    pub fn vmemGet(vm: *anyopaque, object_id: u32, offset: u64, out_page: *?*anyopaque) u16 {
        _ = vm;
        _ = object_id;
        if (g_vm.fault_code != 0) {
            const e = g_vm.fault_code;
            g_vm.fault_code = 0;
            return e;
        }
        const fb: u64 = g_vm.frame_bytes;
        const start: u64 = offset - (offset % fb);
        var i: u64 = 0;
        while (i < fb) : (i += 1) {
            const idx = start + i;
            g_vm.frame[@intCast(i)] = if (idx < g_vm.backing.len) g_vm.backing[@intCast(idx)] else 0;
        }
        out_page.* = @ptrCast(&g_vm.frame);
        return k_ra8_ok;
    }

    pub fn vmemPut(vm: *anyopaque, page: *anyopaque) u16 {
        _ = vm;
        _ = page;
        g_vm.puts += 1;
        return k_ra8_ok;
    }

    pub fn vmemPrefetch(vm: *anyopaque, object_id: u32, offset: u64) u16 {
        _ = vm;
        _ = object_id;
        g_vm.prefetches[g_vm.prefetch_count % g_vm.prefetches.len] = offset;
        g_vm.prefetch_count += 1;
        return k_ra8_ok;
    }
};

// ---- Built-in-memory RABOOK1 blob ------------------------------------------

/// The interned-string pool: offset 0 the empty-string sentinel, 1 "p",
/// 3 "hello world", 15 "span".
const pool = "\x00" ++ "p\x00" ++ "hello world\x00" ++ "span\x00";
const k_str_p: u32 = 1;
const k_str_hello: u32 = 3;
const k_str_span: u32 = 15;

const k_chapter_off: usize = 100;
const k_node_off: usize = 112;
const k_image_off: usize = 184;
const k_string_off: usize = 232;
const k_pool_off: usize = 252;
const k_blob_size: usize = 268;

const pool_bytes: []const u8 = &[_]u8{
    0x12, 0x34, 0x56, 0, 0, 0, 0, 0, // image0 gray4 raster (3 bytes)
    0xA0, 0xB1, 0xC2, 0xD3, 0xE4, 0xF5, 0, 0, // image1 gray8 raster at data_off 8
};

var g_blob: [k_blob_size]u8 = undefined;

fn buildBlob() []const u8 {
    @memset(&g_blob, 0);
    var hdr: wire.BookHeader = std.mem.zeroes(wire.BookHeader);
    hdr.chapter_count = 1;
    hdr.chapter_off = k_chapter_off;
    hdr.node_count = 3;
    hdr.node_off = k_node_off;
    hdr.image_count = 2;
    hdr.image_off = k_image_off;
    hdr.string_off = k_string_off;
    hdr.string_size = pool.len;
    hdr.image_pool_off = k_pool_off;
    hdr.image_pool_size = pool_bytes.len;
    @memcpy(g_blob[0..100], std.mem.asBytes(&hdr));

    const chapters = [_]test_sut.BookChapter{
        .{ .title_off = 0, .href_off = 0, .root_node = 0 },
    };
    const nodes = [_]test_sut.BookNode{
        .{ .kind = 0, .reserved = 0, .attr_count = 0, .name_off = k_str_p, .text_off = 0, .first_attr = k_book_nil, .first_child = 1, .next_sibling = 2 },
        .{ .kind = 1, .reserved = 0, .attr_count = 0, .name_off = 0, .text_off = k_str_hello, .first_attr = k_book_nil, .first_child = k_book_nil, .next_sibling = k_book_nil },
        .{ .kind = 0, .reserved = 0, .attr_count = 0, .name_off = k_str_span, .text_off = 0, .first_attr = k_book_nil, .first_child = k_book_nil, .next_sibling = k_book_nil },
    };
    const images = [_]test_sut.BookImage{
        .{ .id_off = 0, .width = 3, .height = 2, .format = 0, .pixel_format = 0, .reserved2 = 0, .data_off = 0, .data_size = 3, .raw_size = 3 },
        .{ .id_off = 0, .width = 3, .height = 2, .format = 0, .pixel_format = 1, .reserved2 = 0, .data_off = 8, .data_size = 6, .raw_size = 6 },
    };
    @memcpy(g_blob[k_chapter_off..][0..12], std.mem.asBytes(&chapters));
    @memcpy(g_blob[k_node_off..][0..72], std.mem.asBytes(&nodes));
    @memcpy(g_blob[k_image_off..][0..48], std.mem.asBytes(&images));
    @memcpy(g_blob[k_string_off..][0..pool.len], pool);
    @memcpy(g_blob[k_pool_off..][0..pool_bytes.len], pool_bytes);
    return g_blob[0..];
}

fn bindResident(src: *test_sut.BookSrc, blob: []const u8) !void {
    const err = impl.book_src_resident(src, @ptrCast(blob.ptr), @intCast(blob.len));
    try std.testing.expectEqual(k_ra8_ok, err);
}

fn bindPaged(src: *test_sut.BookSrc, blob: []const u8, frame_bytes: u32) !void {
    g_vm = .{ .backing = blob, .frame_bytes = frame_bytes };
    const err = impl.book_src_paged(src, @ptrCast(&g_vm), 7, frame_bytes, @intCast(blob.len));
    try std.testing.expectEqual(k_ra8_ok, err);
}

// ---- Tests -----------------------------------------------------------------

test "book_src_resident gates" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_resident(null, @ptrCast(blob.ptr), @intCast(blob.len)));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_resident(&src, null, @intCast(blob.len)));
    try std.testing.expectEqual(k_ra8_err_invalid_size, impl.book_src_resident(&src, @ptrCast(blob.ptr), 0));
}

test "book_src_resident binds and copies the header" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    try std.testing.expect(src.base != null);
    try std.testing.expect(src.vm == null);
    try std.testing.expectEqual(@as(u32, @intCast(blob.len)), src.size);
    try std.testing.expectEqual(@as(u32, 0), src.object_id);
    try std.testing.expectEqualSlices(u8, blob[0..100], std.mem.asBytes(&src.hdr));
}

test "book_src_paged gates" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_paged(null, @ptrCast(&g_vm), 7, 4, @intCast(blob.len)));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_paged(&src, null, 7, 4, @intCast(blob.len)));
    try std.testing.expectEqual(k_ra8_err_invalid_size, impl.book_src_paged(&src, @ptrCast(&g_vm), 7, 4, 0));
    try std.testing.expectEqual(k_ra8_err_invalid_size, impl.book_src_paged(&src, @ptrCast(&g_vm), 7, 1, @intCast(blob.len)));
}

test "book_src_paged binds and caches the header" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindPaged(&src, blob, 4);
    try std.testing.expect(src.base == null);
    try std.testing.expect(src.vm != null);
    try std.testing.expectEqual(@as(u32, 7), src.object_id);
    try std.testing.expectEqualSlices(u8, blob[0..100], std.mem.asBytes(&src.hdr));
}

test "book_src_read resident: whole blob, range gate, zero len, null gates" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    var buf: [k_blob_size]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_read(null, 0, &buf, 4));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_read(&src, 0, null, 4));
    try std.testing.expectEqual(k_ra8_err_out_of_range, impl.book_src_read(&src, @intCast(blob.len - 1), &buf, 2));
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_read(&src, 0, &buf, 0));
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_read(&src, 0, &buf, @intCast(blob.len)));
    try std.testing.expectEqualSlices(u8, blob, buf[0..blob.len]);
}

test "book_src_read unbound source is invalid state" {
    var src: test_sut.BookSrc = std.mem.zeroes(test_sut.BookSrc);
    src.size = k_blob_size;
    var buf: [4]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_invalid_state, impl.book_src_read(&src, 0, &buf, 4));
}

test "book_src_read paged: frames span the copy" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindPaged(&src, blob, 4);
    var buf: [16]u8 = undefined;
    // A 7-byte read at offset 2 crosses four frames (2..9): the bounded
    // copy-out must reassemble it byte-for-byte.
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_read(&src, 2, &buf, 7));
    try std.testing.expectEqualSlices(u8, blob[2..9], buf[0..7]);
    try std.testing.expect(g_vm.puts >= 4);
}

test "book_src_read paged: vmem fault propagates verbatim" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindPaged(&src, blob, 4);
    var buf: [4]u8 = undefined;
    g_vm.fault_code = k_ra8_err_out_of_range;
    try std.testing.expectEqual(k_ra8_err_out_of_range, impl.book_src_read(&src, 0, &buf, 4));
    try std.testing.expectEqual(k_ra8_ok, g_vm.fault_code); // consumed
}

test "book_src_image: gates, index gate, descriptor copy" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    var img: test_sut.BookImage = undefined;
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_image(null, 0, &img));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_image(&src, 0, null));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, impl.book_src_image(&src, 2, &img));
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image(&src, 1, &img));
    try std.testing.expectEqual(@as(u16, 3), img.width);
    try std.testing.expectEqual(@as(u8, 1), img.pixel_format);
    try std.testing.expectEqual(@as(u32, 8), img.data_off);
}

test "book_src_image_rect: argument and geometry gates" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    var img: test_sut.BookImage = undefined;
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image(&src, 0, &img));
    var out: [9]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_image_rect(null, &img, 0, 0, 1, 1, &out, 3));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_image_rect(&src, null, 0, 0, 1, 1, &out, 3));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_image_rect(&src, &img, 0, 0, 1, 1, null, 3));
    // SVG has no pixel grid; a corrupt pixel_format is refused too.
    var svg = img;
    svg.format = 1;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, impl.book_src_image_rect(&src, &svg, 0, 0, 1, 1, &out, 3));
    var bad_pf = img;
    bad_pf.pixel_format = 2;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, impl.book_src_image_rect(&src, &bad_pf, 0, 0, 1, 1, &out, 3));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, impl.book_src_image_rect(&src, &img, 0, 0, 0, 1, &out, 3));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, impl.book_src_image_rect(&src, &img, 0, 0, 1, 1, &out, 0));
    try std.testing.expectEqual(k_ra8_err_out_of_range, impl.book_src_image_rect(&src, &img, 2, 0, 2, 1, &out, 3));
    try std.testing.expectEqual(k_ra8_err_out_of_range, impl.book_src_image_rect(&src, &img, 0, 1, 1, 2, &out, 3));
}

test "book_src_image_rect gray4: nibble parity and odd width" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    var img: test_sut.BookImage = undefined;
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image(&src, 0, &img));
    var out: [9]u8 = undefined;
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image_rect(&src, &img, 0, 0, 3, 2, &out, 3));
    // Nibble expand: high nibble even index, low nibble odd.
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 }, out[0..6]);
    // Sub-rect starting on an odd flat index keeps the parity correct.
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image_rect(&src, &img, 1, 0, 2, 1, &out, 3));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x22, 0x33 }, out[0..2]);
}

test "book_src_image_rect gray8: verbatim rows over the pool" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    var img: test_sut.BookImage = undefined;
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image(&src, 1, &img));
    var out: [9]u8 = undefined;
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image_rect(&src, &img, 0, 0, 3, 2, &out, 3));
    try std.testing.expectEqualSlices(u8, pool_bytes[8..14], out[0..6]);
    // One row mid-image.
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_image_rect(&src, &img, 0, 1, 3, 1, &out, 3));
    try std.testing.expectEqualSlices(u8, pool_bytes[11..14], out[0..3]);
}

test "book_chapter_text_src: resident delegates to the fast path" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    var buf: [32]u8 = undefined;
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_chapter_text_src(null, 0, &buf, buf.len, &len));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_chapter_text_src(&src, 0, null, buf.len, &len));
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_chapter_text_src(&src, 0, &buf, buf.len, null));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, impl.book_chapter_text_src(&src, 1, &buf, buf.len, &len));
    try std.testing.expectEqual(k_ra8_ok, impl.book_chapter_text_src(&src, 0, &buf, buf.len, &len));
    try std.testing.expectEqualStrings("RESIDENT", buf[0..len]);
}

test "book_chapter_text_src paged: block break then text run" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindPaged(&src, blob, 16);
    var buf: [64]u8 = undefined;
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, impl.book_chapter_text_src(&src, 0, &buf, buf.len, &len));
    try std.testing.expectEqualStrings("\nhello world", buf[0..len]);
}

test "book_chapter_text_src paged: overflow reports invalid size" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindPaged(&src, blob, 16);
    var buf: [8]u8 = undefined;
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_err_invalid_size, impl.book_chapter_text_src(&src, 0, &buf, buf.len, &len));
}

test "book_src_prefetch_chapter: gates and root-node warm" {
    var src: test_sut.BookSrc = undefined;
    const blob = buildBlob();
    try bindResident(&src, blob);
    try std.testing.expectEqual(k_ra8_err_null_ptr, impl.book_src_prefetch_chapter(null, 0));
    try std.testing.expectEqual(k_ra8_err_invalid_state, impl.book_src_prefetch_chapter(&src, 0));
    try bindPaged(&src, blob, 16);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, impl.book_src_prefetch_chapter(&src, 1));
    g_vm.prefetch_count = 0;
    try std.testing.expectEqual(k_ra8_ok, impl.book_src_prefetch_chapter(&src, 0));
    try std.testing.expectEqual(@as(usize, 1), g_vm.prefetch_count);
    // Chapter 0's root node sits at node_off + 0 * sizeof(node).
    try std.testing.expectEqual(@as(u64, k_node_off), g_vm.prefetches[0]);
}

test "RealSeams vmem wrappers reject misaligned vm pointers" {
    var raw: [64]u8 align(16) = @splat(0);
    const bad_vm: *anyopaque = @ptrCast(&raw[1]);
    var out_page: ?*anyopaque = null;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, RealSeams.vmemGet(bad_vm, 0, 0, &out_page));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, RealSeams.vmemPut(bad_vm, &raw[0]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, RealSeams.vmemPrefetch(bad_vm, 0, 0));
}

test "book_src_read paged rejects corrupted zero frame_bytes without trapping" {
    var src: test_sut.BookSrc = std.mem.zeroes(test_sut.BookSrc);
    src.vm = @ptrCast(&g_vm);
    src.size = k_blob_size;
    src.frame_bytes = 0;
    var buf: [4]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_invalid_state, impl.book_src_read(&src, 0, &buf, 4));
}
