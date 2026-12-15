// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig `.rabook` image-pool source adapter (`inc/zoom_book.h`, RA8FW-1259),
//! importing `book` directly for `BookImage` and the pool readers.

const std = @import("std");
const book = @import("fw_book");

pub const zoom = @import("zoom.zig");
pub const BookImage = book.BookImage;

const Err = zoom.Err;
const Source = zoom.Source;

comptime {
    if (@offsetOf(BookSrc, "img") != @sizeOf(?*const anyopaque) or
        @sizeOf(BookSrc) != @sizeOf(?*const anyopaque) + @sizeOf(BookImage))
    {
        @compileError("BookSrc layout parity with zoom_book_src_t broken");
    }
    if (@backingInt(Err.null_ptr) != 0x504) {
        @compileError("zoom_book null_ptr code drifted from k_ra8_err_null_ptr");
    }
}

pub const BookSrc = extern struct {
    src: ?*const anyopaque,
    img: BookImage,
};

const s_tag: [*:0]const u8 = "zoom_book";
const book_gray4: u8 = 0;

fn logErr(comptime msg: [:0]const u8) void {
    zoom.emitLogTag(s_tag, msg.ptr);
}

pub const RealSeams = struct {
    pub fn bookSrcImage(src: ?*const anyopaque, idx: u32, out_img: ?*BookImage) Err {
        return @fromBackingInt(@intCast(book.book_src_image(@ptrCast(@alignCast(src)), idx, out_img)));
    }
    pub fn bookSrcImageRect(src: ?*const anyopaque, img: ?*const BookImage, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
        return @fromBackingInt(@intCast(book.book_src_image_rect(@ptrCast(@alignCast(src)), img, x, y, w, h, out, out_stride)));
    }
};

pub fn For(comptime Seams: type) type {
    return struct {
        pub fn srcInit(bs: ?*BookSrc, src: ?*const anyopaque, img_idx: u32) Err {
            if (bs == null) {
                logErr("binding must not be nullptr");
                return .null_ptr;
            }
            if (src == null) {
                logErr("book source must not be nullptr");
                return .null_ptr;
            }
            var img: BookImage = std.mem.zeroes(BookImage);
            const img_err = Seams.bookSrcImage(src, img_idx, &img);
            if (img_err != .ok) {
                logErr("image descriptor read");
                return img_err;
            }
            if (img.format != book_gray4) {
                logErr("vector images are not magnifiable by the raster viewer");
                return .not_supported;
            }
            if (img.width == 0 or img.height == 0) {
                logErr("image descriptor has a zero extent");
                return .invalid_arg;
            }
            bs.?.src = src;
            bs.?.img = img;
            return .ok;
        }

        pub fn srcBind(bs: ?*BookSrc, out: ?*Source) Err {
            if (bs == null) {
                logErr("binding must not be nullptr");
                return .null_ptr;
            }
            if (out == null) {
                logErr("source out must not be nullptr");
                return .null_ptr;
            }
            if (bs.?.src == null) {
                logErr("binding was never initialised");
                return .null_ptr;
            }
            return zoom.sourceInit(out, readAdapter, bs, bs.?.img.width, bs.?.img.height);
        }

        fn readAdapter(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: [*]u8, out_stride: u32) callconv(.c) Err {
            return read(ctx, x, y, w, h, out, out_stride);
        }

        pub fn read(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
            if (ctx == null) {
                logErr("read ctx must not be nullptr");
                return .null_ptr;
            }
            if (out == null) {
                logErr("read destination must not be nullptr");
                return .null_ptr;
            }
            const bs: *const BookSrc = @ptrCast(@alignCast(ctx.?));
            if (bs.src == null) {
                logErr("binding was never initialised");
                return .null_ptr;
            }
            return Seams.bookSrcImageRect(bs.src, &bs.img, x, y, w, h, out, out_stride);
        }
    };
}
