//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed pure-Zig module facade for `fw_rabook_compile` (no `export fn`, no `extern fn`).

pub const t = @import("rabook_types");
pub const compile = @import("rabook_compile.zig");
pub const finalize = @import("fw_rabook_finalize.zig");
pub const container = @import("fw_rabook_container.zig");
pub const gray4 = @import("fw_rabook_gray4.zig");
pub const xml_shim = @import("fw_rabook_xml_shim.zig");
pub const pipeline = @import("fw_rabook_pipeline.zig");
pub const pipeline_fs = @import("fw_rabook_pipeline_fs.zig");
pub const raster = @import("fw_rabook_raster.zig");
pub const comic = @import("fw_rabook_comic.zig");

pub const ra8_err_t = t.ra8_err_t;
pub const k_ra8_ok = t.k_ra8_ok;
pub const k_ra8_err_no_mem = t.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = t.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_size = t.k_ra8_err_invalid_size;
pub const k_ra8_err_validation_failed = t.k_ra8_err_validation_failed;
pub const k_ra8_err_null_ptr = t.k_ra8_err_null_ptr;

pub const k_ra8_rabook_gray4_gray_levels: u16 = 16;
pub const k_ra8_rabook_gray4_quant_div: u16 = 17;
pub const k_ra8_rabook_gray4_round_half: u16 = 8;
pub const k_ra8_rabook_gray4_nib_max: u16 = 15;
pub const k_ra8_rabook_gray4_nib_per_byte: u16 = 2;
pub const k_ra8_rabook_comic_string_max: usize = 512;

pub const Buffers = t.Buffers;
pub const Ctx = t.Ctx;
pub const ContainerWorkspace = t.ContainerWorkspace;
pub const RasterWorkspace = t.RasterWorkspace;
pub const RasterResult = t.RasterResult;
pub const XmlShimWorkspace = t.XmlShimWorkspace;
pub const PipelineScratch = t.PipelineScratch;
pub const EpubBook = t.EpubBook;
pub const ImgdecScratch = t.ImgdecScratch;
pub const ComicMetadata = comic.ComicMetadata;
pub const ComicWorkspace = comic.ComicWorkspace;
pub const Comic = comic.Comic;
pub const WriteFn = t.WriteFn;
pub const WriteAtFn = t.WriteAtFn;
pub const FlatReadFn = t.FlatReadFn;
pub const ImageReadFn = t.ImageReadFn;
pub const ComicWriteAtFn = t.ComicWriteAtFn;

pub const fw_rabook_ctx_t = t.Ctx;
pub const fw_rabook_buffers_t = t.Buffers;
pub const fw_rabook_xml_workspace_t = t.XmlShimWorkspace;
pub const fw_rabook_container_workspace_t = t.ContainerWorkspace;
pub const fw_rabook_raster_workspace_t = t.RasterWorkspace;
pub const fw_rabook_raster_result_t = t.RasterResult;
pub const fw_rabook_comic_t = comic.Comic;
pub const fw_rabook_comic_workspace_t = comic.ComicWorkspace;
pub const fw_rabook_comic_metadata_t = comic.ComicMetadata;
pub const fw_rabook_write_fn = t.WriteFn;
pub const epub_book_t = t.EpubBook;
pub const epub_mem_media_t = extern struct {
    data: ?[*]const u8 = null,
    size: usize = 0,
};

pub const rabook_compile_init = compile.rabook_compile_init;
pub const fw_rabook_intern = compile.fw_rabook_intern;
pub const fw_rabook_add_element = compile.fw_rabook_add_element;
pub const fw_rabook_add_text = compile.fw_rabook_add_text;
pub const fw_rabook_link_child = compile.fw_rabook_link_child;
pub const fw_rabook_link_sibling = compile.fw_rabook_link_sibling;
pub const fw_rabook_add_chapter = compile.fw_rabook_add_chapter;
pub const fw_rabook_add_image = compile.fw_rabook_add_image;
pub const fw_rabook_add_image_external = compile.fw_rabook_add_image_external;
pub const fw_rabook_add_stylesheet = compile.fw_rabook_add_stylesheet;
pub const fw_rabook_set_metadata = compile.fw_rabook_set_metadata;

pub const fw_rabook_finalize_stream = finalize.fw_rabook_finalize_stream;
pub const fw_rabook_finalize = finalize.fw_rabook_finalize;
pub const fw_rabook_container_write = container.fw_rabook_container_write;

pub const fw_rabook_gray4_output_dims = gray4.fw_rabook_gray4_output_dims;
pub const fw_rabook_gray4_downscale = gray4.fw_rabook_gray4_downscale;
pub const fw_rabook_gray4_encode = gray4.fw_rabook_gray4_encode;
pub const fw_rabook_gray8_encode = gray4.fw_rabook_gray8_encode;

pub const fw_rabook_xml_parse_chapter = xml_shim.fw_rabook_xml_parse_chapter;
pub const priv_ra8_rabook_xml_select_unvalidated_test = xml_shim.priv_ra8_rabook_xml_select_unvalidated_test;
pub const priv_ra8_rabook_xml_emit_unvalidated_test = xml_shim.priv_ra8_rabook_xml_emit_unvalidated_test;

pub const priv_rabook_pipeline_check_common = pipeline.priv_rabook_pipeline_check_common;
pub const rabook_compile_from_epub_to_buffer = pipeline.rabook_compile_from_epub_to_buffer;
pub const rabook_compile_from_epub = pipeline_fs.rabook_compile_from_epub;
pub const fw_rabook_raster_encode = raster.fw_rabook_raster_encode;

pub const fw_rabook_comic_init = comic.fw_rabook_comic_init;
pub const fw_rabook_comic_add_page = comic.fw_rabook_comic_add_page;
pub const fw_rabook_comic_finish = comic.fw_rabook_comic_finish;

pub const abi = struct {
    pub fn rabook_compile_from_epub(
        book: ?*anyopaque,
        bufs: ?*const anyopaque,
        scr: ?*const anyopaque,
        mount: ?*anyopaque,
        out_path: ?[*:0]const u8,
    ) t.ra8_err_t {
        return pipeline_fs.rabook_compile_from_epub(
            @ptrCast(@alignCast(book)),
            @ptrCast(@alignCast(bufs)),
            @ptrCast(@alignCast(scr)),
            mount,
            out_path,
        );
    }

    pub fn rabook_compile_from_epub_to_buffer(
        book: ?*anyopaque,
        bufs: ?*const anyopaque,
        scr: ?*const anyopaque,
        out_blob: ?*?*const anyopaque,
        out_len: ?*u32,
    ) t.ra8_err_t {
        const len_ptr = out_len orelse return t.k_ra8_err_null_ptr;
        var typed_blob: ?[*]const u8 = null;
        const err = pipeline.rabook_compile_from_epub_to_buffer(
            @ptrCast(@alignCast(book)),
            @ptrCast(@alignCast(bufs)),
            @ptrCast(@alignCast(scr)),
            if (out_blob != null) &typed_blob else return t.k_ra8_err_null_ptr,
            len_ptr,
        );
        if (out_blob) |dst| dst.* = if (typed_blob) |p| @ptrCast(p) else null;
        return err;
    }

    pub const fw_rabook_gray4_output_dims = gray4.fw_rabook_gray4_output_dims;
    pub const fw_rabook_gray4_downscale = gray4.fw_rabook_gray4_downscale;
    pub const fw_rabook_gray4_encode = gray4.fw_rabook_gray4_encode;
    pub const fw_rabook_gray8_encode = gray4.fw_rabook_gray8_encode;
};
