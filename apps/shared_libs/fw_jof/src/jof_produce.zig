//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streaming JOF atlas producer (JPEG / PNG / WebP) and dimension probe.

const std = @import("std");
const compress = @import("fw_compress");
const fw_imgdec = @import("fw_imgdec");
const fw_jpeg = @import("fw_jpeg");
const webp = @import("fw_webp");
const jof_types = @import("jof_types.zig");
const parse = @import("jof_parse.zig");
const png = @import("jof_png.zig");

const priv_jof_bump_take = parse.priv_jof_bump_take;
const jof_stored_bound = parse.jof_stored_bound;
const priv_jof_png_rows = png.priv_jof_png_rows;
const fw_compress = compress.abi.fw_compress;

comptime {
    if (@sizeOf(jof_types.tdefl_compressor) != @sizeOf(compress.TdeflCompressor)) @compileError("tdefl_compressor size mismatch");
    if (@sizeOf(jof_types.ra8_webp_arena_t) != @sizeOf(fw_imgdec.Scratch)) @compileError("ra8_webp_arena_t size mismatch");
}

pub export fn jof_webp_work_bytes(max_width: u16, max_height: u16, max_src_bytes: u32) callconv(.c) u32 {
    const k_jof_webp_bpp: u64 = 4;
    const k_jof_webp_scratch_mult: u64 = 2;
    const k_jof_webp_scratch_slack: u64 = 1 * 1024 * 1024;
    const max_dim = jof_types.k_ra8_webp_max_dim;
    if (max_width == 0 or max_width > max_dim or
        max_height == 0 or max_height > max_dim or
        max_src_bytes == 0)
    {
        return 0;
    }
    const frame: u64 = @as(u64, max_width) * @as(u64, max_height) * k_jof_webp_bpp;
    const scratch: u64 = k_jof_webp_scratch_mult * frame + k_jof_webp_scratch_slack;
    const total: u64 = @as(u64, max_src_bytes) + frame + scratch + @as(u64, jof_types.k_jof_carve_slack);
    if (total > std.math.maxInt(u32)) {
        return 0;
    }
    return @intCast(total);
}

pub const bpp: u32 = 4; // k_jof_webp_bpp: WebP decodes to RGBA8888.

/// Band a decoded RGBA frame through the shared tile path, feeding
/// priv_jof_on_rows in tile_h slices so the WebP path emits byte-identical
/// output with the streaming decoders. Ports internal_webp_feed verbatim.
fn internal_webp_feed(
    st: *jof_types.jof_prod_state_t,
    frame: [*]const u8,
    w: c_ushort,
    h: c_ushort,
) callconv(.c) jof_types.ra8_err_t {
    const stride: u32 = @as(u32, w) * bpp;
    const th: u32 = @intCast(st.*.cfg.?.*.tile_h);
    var y: u32 = 0;
    while (y < @as(u32, h)) {
        const nrows: u32 = if ((@as(u32, h) - y) < th) @as(u32, h) - y else th;
        const err = priv_jof_on_rows(
            st,
            frame + @as(usize, y) * @as(usize, stride),
            w,
            @intCast(y),
            @intCast(nrows),
            @intCast(bpp),
        );
        if (err != jof_types.k_ra8_ok) {
            return err;
        }
        y += nrows;
    }
    return jof_types.k_ra8_ok;
}

/// Pull the whole compressed WebP source into the webp_work arena, replaying
/// the sniffed prefix before the live source. Fails closed with
/// k_ra8_err_invalid_size when the arena fills without an end of stream.
/// Ports internal_webp_pull_all verbatim.
fn internal_webp_pull_all(
    pfx: *jof_types.jof_prefix_pull_t,
    dst: [*]u8,
    cap: usize,
    out_len: *usize,
) callconv(.c) jof_types.ra8_err_t {
    var len: usize = 0;
    while (len < cap) {
        var got: usize = 0;
        const err = priv_jof_prefix_pull(pfx, @ptrCast(dst + len), cap - len, &got);
        if (err != jof_types.k_ra8_ok) {
            return err;
        }
        if (got == 0) {
            out_len.* = len;
            return jof_types.k_ra8_ok;
        }
        len += got;
    }
    // The arena filled without hitting end of stream: the source is at least
    // as large as the whole arena, so there is no room for frame + scratch.
    return jof_types.k_ra8_err_invalid_size;
}

/// Whole-frame WebP transcode: pull the source, bind geometry, carve the
/// arena (source, aligned; frame; scratch for the libwebp decode), decode to
/// RGBA8888, and band the frame out through the shared tile path. Ports
/// priv_jof_webp_transcode verbatim.
fn priv_jof_webp_transcode(
    st: *jof_types.jof_prod_state_t,
    pfx: *jof_types.jof_prefix_pull_t,
) callconv(.c) jof_types.ra8_err_t {
    const cfg: *const jof_types.jof_produce_cfg_t = @ptrCast(st.*.cfg);
    const arena_raw = cfg.webp_work;
    if (arena_raw == null) {
        return jof_types.k_ra8_err_not_supported; // WebP source but no whole-frame arena
    }
    const arena: [*]u8 = @ptrCast(arena_raw.?);
    const acap: usize = cfg.webp_work_cap;
    var src_len: usize = 0;
    var err = internal_webp_pull_all(pfx, arena, acap, &src_len);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    var w: c_uint = 0;
    var h: c_uint = 0;
    err = webp.abi.fw_webp_get_info(@ptrCast(arena), src_len, &w, &h);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    err = priv_jof_on_geom(st, @intCast(w), @intCast(h), @intCast(bpp));
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    const mask: usize = @as(usize, @intCast(jof_types.k_jof_bump_align)) - 1;
    const used: usize = (src_len + mask) & ~mask;
    const frame64: u64 = @as(u64, w) * @as(u64, h) * @as(u64, bpp);
    if (used >= acap or frame64 >= @as(u64, acap - used)) {
        return jof_types.k_ra8_err_invalid_size; // no room for frame + at least some scratch
    }
    const frame_n: usize = @intCast(frame64);
    const frame: [*]u8 = arena + used;
    const scr_off: usize = used + frame_n;
    var wa = jof_types.ra8_webp_arena_t{
        .base = @ptrCast(arena + scr_off),
        .cap = acap - scr_off,
        .offset = 0,
        .live = 0,
        .high_water = 0,
    };
    err = webp.abi.fw_webp_decode_rgba(
        @ptrCast(arena),
        src_len,
        @ptrCast(&wa),
        @ptrCast(frame),
        @as(usize, w) * @as(usize, bpp),
        frame_n,
        null,
        null,
    );
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    return internal_webp_feed(st, frame, @intCast(w), @intCast(h));
}

// Producer body slice 1 (RA8FW-1151): sink accounting, the prefix-replay
// pull, header emission, the pixel-path carve and the geometry bind.

/// Store a uint16 little-endian at buf. Ports internal_wr_u16 (the C
/// mask/shift come from k_jof_byte_mask and k_jof_le_sh8, TU-private there).
fn internal_wr_u16(buf: [*]u8, v: u16) callconv(.c) void {
    buf[0] = @truncate(v & 0xFF);
    buf[1] = @truncate(@as(u32, v) >> 8);
}

/// Store a uint32 little-endian at buf. Ports internal_wr_u32.
fn internal_wr_u32(buf: [*]u8, v: u32) callconv(.c) void {
    buf[0] = @truncate(v & 0xFF);
    buf[1] = @truncate((v >> 8) & 0xFF);
    buf[2] = @truncate((v >> 16) & 0xFF);
    buf[3] = @truncate((v >> 24) & 0xFF);
}

/// Append bytes to the caller sink, tracking the atlas offset. Guards the
/// u32 atlas size cap before delegating to the caller sink. Ports
/// internal_sink.
fn internal_sink(
    st: *jof_types.jof_prod_state_t,
    buf: ?[*]const u8,
    len: usize,
) callconv(.c) jof_types.ra8_err_t {
    if (@as(u64, len) > @as(u64, std.math.maxInt(u32)) - @as(u64, st.*.written)) {
        return jof_types.k_ra8_err_invalid_size;
    }
    const err = (st.*.cfg.?.*.sink.?)(st.*.cfg.?.*.sink_ctx, buf, len);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    st.*.written += @intCast(len);
    return jof_types.k_ra8_ok;
}

/// Pull adapter: replay the sniffed head, then delegate to the source.
/// Ports priv_jof_prefix_pull.
pub export fn priv_jof_prefix_pull(
    ctx: ?*anyopaque,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) jof_types.ra8_err_t {
    const pfx: *jof_types.jof_prefix_pull_t = @ptrCast(@alignCast(ctx.?));
    if (pfx.*.pos < pfx.*.head_len) {
        const left = pfx.*.head_len - pfx.*.pos;
        const take = if (cap < left) cap else left;
        @memcpy(buf.?[0..take], (pfx.*.head.? + pfx.*.pos)[0..take]);
        pfx.*.pos += take;
        got.?.* = take;
        return jof_types.k_ra8_ok;
    }
    return (pfx.*.inner.?)(pfx.*.inner_ctx, buf, cap, got);
}

/// Serialize + sink the 32-byte JOF header from the bound geometry. Ports
/// internal_emit_header.
fn internal_emit_header(st: *jof_types.jof_prod_state_t) callconv(.c) jof_types.ra8_err_t {
    var hdr: [jof_types.k_jof_hdr_bytes]u8 = undefined;
    @memset(&hdr, 0);
    hdr[0] = 'J';
    hdr[1] = 'O';
    hdr[2] = 'F';
    hdr[3] = '1';
    internal_wr_u16(hdr[jof_types.k_jof_ofs_width..].ptr, st.*.w);
    internal_wr_u16(hdr[jof_types.k_jof_ofs_height..].ptr, st.*.h);
    internal_wr_u16(hdr[jof_types.k_jof_ofs_tile_w..].ptr, st.*.cfg.?.*.tile_w);
    internal_wr_u16(hdr[jof_types.k_jof_ofs_tile_h..].ptr, st.*.cfg.?.*.tile_h);
    hdr[jof_types.k_jof_ofs_bpp] = st.*.bpp;
    hdr[jof_types.k_jof_ofs_codec] = st.*.cfg.?.*.codec;
    internal_wr_u32(hdr[jof_types.k_jof_ofs_tile_count..].ptr, st.*.tile_count);
    return internal_sink(st, &hdr, hdr.len);
}

/// Carve the band, stage, index and compressed-tile buffers. Sizes are
/// computed in 64-bit and checked against the u32 format cap before any
/// carve; arena exhaustion fails closed. Ports internal_carve_pixel_path.
fn internal_carve_pixel_path(st: *jof_types.jof_prod_state_t) callconv(.c) jof_types.ra8_err_t {
    const tw: u16 = st.*.cfg.?.*.tile_w;
    const th: u16 = st.*.cfg.?.*.tile_h;
    const band_bytes: u64 = @as(u64, st.*.w) * @as(u64, th) * @as(u64, st.*.bpp);
    const tw_eff: u32 = if (tw < st.*.w) tw else st.*.w;
    const th_eff: u32 = if (th < st.*.h) th else st.*.h;
    const stage_bytes: u64 = @as(u64, tw_eff) * @as(u64, th_eff) * @as(u64, st.*.bpp);
    // mcdc-deactivated: stage_bytes = tw_eff*th_eff*bpp with tw_eff <= w and
    // th_eff <= tile_h, so stage_bytes <= w*tile_h*bpp = band_bytes always;
    // the stage-overflow arm cannot flip independently of the band arm
    // (which the guards test drives true via a 32768-wide RGBA source and a
    // 65535-tall tile).
    if ((band_bytes > std.math.maxInt(u32)) or (stage_bytes > std.math.maxInt(u32))) {
        return jof_types.k_ra8_err_invalid_size;
    }
    st.*.band = @ptrCast(priv_jof_bump_take(st.*.bump, @intCast(band_bytes)));
    st.*.stage = @ptrCast(priv_jof_bump_take(st.*.bump, @intCast(stage_bytes)));
    st.*.idx = @ptrCast(priv_jof_bump_take(
        st.*.bump,
        @as(usize, st.*.tile_count) * @as(usize, jof_types.k_jof_index_entry),
    ));
    if ((st.*.band == null) or (st.*.stage == null) or (st.*.idx == null)) {
        return jof_types.k_ra8_err_invalid_size;
    }
    if (st.*.cfg.?.*.codec == jof_types.k_jof_codec_deflate) {
        st.*.cmp_cap = jof_stored_bound(@intCast(stage_bytes));
        st.*.cmp = @ptrCast(priv_jof_bump_take(st.*.bump, @as(usize, st.*.cmp_cap)));
        if (st.*.cmp == null) {
            return jof_types.k_ra8_err_invalid_size;
        }
    }
    return jof_types.k_ra8_ok;
}

/// Bind the source geometry: validate caps, carve buffers, emit the header.
/// Fires once per transcode (from either decoder). Rejects, fail closed:
/// dimensions above the caps, a tile grid above the format cap, and any
/// carve the arena cannot fit. On success the 32-byte JOF header has been
/// sunk. Ports priv_jof_on_geom.
pub export fn priv_jof_on_geom(
    ctx: ?*anyopaque,
    width: u16,
    height: u16,
    channels: u8,
) callconv(.c) jof_types.ra8_err_t {
    const st: *jof_types.jof_prod_state_t = @ptrCast(@alignCast(ctx.?));
    if (st.*.geom_done != 0) {
        return jof_types.k_ra8_err_invalid_state;
    }
    if ((width == 0) or (width > st.*.cap_w) or (height == 0) or (height > st.*.cap_h)) {
        return jof_types.k_ra8_err_invalid_size;
    }
    const cols: u32 = (@as(u32, width) +% @as(u32, st.*.cfg.?.*.tile_w) -% 1) /
        @as(u32, st.*.cfg.?.*.tile_w);
    const rows: u32 = (@as(u32, height) +% @as(u32, st.*.cfg.?.*.tile_h) -% 1) /
        @as(u32, st.*.cfg.?.*.tile_h);
    if ((cols *% rows) > @as(u32, @intCast(jof_types.k_jof_max_tiles))) {
        return jof_types.k_ra8_err_invalid_size;
    }
    st.*.w = width;
    st.*.h = height;
    st.*.bpp = channels;
    st.*.tile_cols = @truncate(cols);
    st.*.tile_rows = @truncate(rows);
    st.*.tile_count = cols *% rows;
    var err = internal_carve_pixel_path(st);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    err = internal_emit_header(st);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    st.*.geom_done = 1;
    return jof_types.k_ra8_ok;
}

// Producer body slice 2 (RA8FW-1152): tile encode, band flush and the
// row-accumulate streaming entry.

/// Encode one packed tile payload and append it to the atlas. Raw codec
/// sinks the payload verbatim; the deflate codec runs it through the
/// zero-heap fw_compress() into the bounded compressed-tile buffer. The
/// tile's index entry (absolute offset plus stored length) is recorded
/// before the bytes are sunk. Ports internal_encode_tile.
fn internal_encode_tile(st: *jof_types.jof_prod_state_t, payload: u32) callconv(.c) jof_types.ra8_err_t {
    var out_bytes: ?[*]const u8 = st.*.stage;
    var out_len: u32 = payload;
    if (st.*.cfg.?.*.codec == jof_types.k_jof_codec_deflate) {
        var clen: u32 = 0;
        if (fw_compress(st.*.stage, payload, st.*.cmp, st.*.cmp_cap, @ptrCast(st.*.dfl), st.*.dfl_len, &clen) != jof_types.k_ra8_ok) {
            return jof_types.k_ra8_err_validation_failed;
        }
        out_bytes = st.*.cmp;
        out_len = clen;
    }
    const entry: [*]u8 = st.*.idx.? + @as(usize, st.*.tiles_done) * @as(usize, jof_types.k_jof_index_entry);
    internal_wr_u32(entry + jof_types.k_jof_idx_ofs_offset, st.*.written);
    internal_wr_u32(entry + jof_types.k_jof_idx_ofs_length, out_len);
    const err = internal_sink(st, out_bytes, @as(usize, out_len));
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    st.*.tiles_done += 1;
    return jof_types.k_ra8_ok;
}

/// Cut the accumulated band into tiles and append each to the atlas.
/// Iterates the tile columns left to right (row-major tile order), packing
/// each tile's rows tightly into the stage buffer before encoding. Edge
/// columns carry their clamped width. Ports internal_flush_band.
fn internal_flush_band(st: *jof_types.jof_prod_state_t, th: u32) callconv(.c) jof_types.ra8_err_t {
    const stride: u32 = @as(u32, st.*.w) * @as(u32, st.*.bpp);
    var tx: u32 = 0;
    while (tx < @as(u32, st.*.tile_cols)) : (tx += 1) {
        const x0: u32 = tx * @as(u32, st.*.cfg.?.*.tile_w);
        const tw: u32 = if ((@as(u32, st.*.w) -% x0) < @as(u32, st.*.cfg.?.*.tile_w))
            (@as(u32, st.*.w) -% x0)
        else
            @as(u32, st.*.cfg.?.*.tile_w);
        const row_bytes: u32 = tw * @as(u32, st.*.bpp);
        var r: u32 = 0;
        while (r < th) : (r += 1) {
            @memcpy(
                st.*.stage.?[@as(usize, r) * @as(usize, row_bytes) ..][0..row_bytes],
                (st.*.band.? + @as(usize, r) * @as(usize, stride) + @as(usize, x0) * @as(usize, st.*.bpp))[0..row_bytes],
            );
        }
        const err = internal_encode_tile(st, row_bytes *% th);
        if (err != jof_types.k_ra8_ok) {
            return err;
        }
    }
    return jof_types.k_ra8_ok;
}

/// Streaming row entry: accumulate rows into the band buffer, flushing
/// full bands into tiles as they fill. Ports priv_jof_on_rows.
pub export fn priv_jof_on_rows(
    ctx: ?*anyopaque,
    px: ?[*]const u8,
    width: u16,
    y0: u16,
    nrows: u16,
    channels: u8,
) callconv(.c) jof_types.ra8_err_t {
    const st: *jof_types.jof_prod_state_t = @ptrCast(@alignCast(ctx.?));
    if (px == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if ((st.*.geom_done == 0) or (width != st.*.w) or (channels != st.*.bpp)) {
        return jof_types.k_ra8_err_validation_failed;
    }
    // mcdc-deactivated: row-ordering contract guard; the PNG scanline assembler emits exactly one row per call at y0 == rows_done and the JPEG stripe walker emits edge-clamped nrows >= 1 at strictly increasing MCU-row origins, so zero/duplicated/overshooting deliveries are not constructible from a public-API source.
    if ((nrows == 0) or (@as(u32, y0) != st.*.rows_seen) or
        ((@as(u32, y0) + @as(u32, nrows)) > @as(u32, st.*.h)))
    {
        return jof_types.k_ra8_err_validation_failed;
    }
    const stride: u32 = @as(u32, st.*.w) * @as(u32, st.*.bpp);
    var src: [*]const u8 = px.?;
    var left: u32 = nrows;
    while (left > 0) {
        const room: u32 = @as(u32, st.*.cfg.?.*.tile_h) - st.*.band_fill;
        const take: u32 = if (left < room) left else room;
        @memcpy(
            (st.*.band.? + @as(usize, st.*.band_fill) * @as(usize, stride))[0 .. @as(usize, take) * @as(usize, stride)],
            src[0 .. @as(usize, take) * @as(usize, stride)],
        );
        st.*.band_fill += take;
        st.*.rows_seen += take;
        src += @as(usize, take) * @as(usize, stride);
        left -= take;
        if (st.*.band_fill == @as(u32, st.*.cfg.?.*.tile_h)) {
            const err = internal_flush_band(st, st.*.band_fill);
            if (err != jof_types.k_ra8_ok) {
                return err;
            }
            st.*.band_fill = 0;
        }
    }
    return jof_types.k_ra8_ok;
}

// Producer body slice 3 (RA8FW-1153): sniff, dispatch, finish/epilogue and
// the public entries. This retires jof_produce.c entirely.

/// Container formats fw_imgdec_sniff can report (fw_imgdec.h). Translated
/// as a plain C int so the extern ABI matches the C enum exactly.
const fw_imgdec_format_t = c_int;
const k_ra8_imgdec_format_none: fw_imgdec_format_t = 0;
const k_ra8_imgdec_format_png: fw_imgdec_format_t = 2;
const k_ra8_imgdec_format_webp: fw_imgdec_format_t = 4;

/// The geometry a container declares about itself, before any decode
/// (fw_imgdec.h).
const fw_imgdec_geom_t = extern struct {
    format: fw_imgdec_format_t,
    width_px: u32,
    height_px: u32,
};

/// sizeof(tdefl_compressor), the zero-heap fw_compress scratch for this target.
const k_ra8_compress_scratch_bytes: u32 = @sizeOf(jof_types.tdefl_compressor);

/// JPEG SOI marker bytes, file-local consts in the retired jof_produce.c.
const k_jof_sniff_bytes: usize = 12; // jof_produce.c file-local: magic bytes pulled up front (WebP needs 12).
const k_jof_jpeg_soi_first: u8 = 0xFF;
const k_jof_jpeg_soi_second: u8 = 0xD8;

/// Minimum sliding window the streaming JPEG decoder accepts
/// (fw_jpeg_sw.h).
const k_ra8_jpeg_sw_stream_min_window: u32 = 131072;

/// Container sniff behind the dispatch decision: the shared
/// fw_imgdec_sniff over the pulled head, collapsed to format_none on any
/// error. Ports internal_sniffed.
fn internal_sniffed(data: [*]const u8, len: usize) callconv(.c) fw_imgdec_format_t {
    var fmt: fw_imgdec_format_t = k_ra8_imgdec_format_none;
    const n: u32 = if (len > @as(usize, 4294967295)) 4294967295 else @intCast(len);
    const rc = fw_imgdec.c_abi.fw_imgdec_sniff(data, n, @ptrCast(&fmt));
    if (rc != jof_types.k_ra8_ok) {
        return k_ra8_imgdec_format_none;
    }
    return fmt;
}

/// JPEG geometry adapter: bind geometry, then carve the MCU stripe buffer
/// sized width * stripe_rows * channels. Ports internal_jpeg_geom.
fn internal_jpeg_geom(ctx: ?*anyopaque, width: u16, height: u16, channels: u8, stripe_rows: u16, out_stripe: *?[*]u8, out_stripe_cap: *u32) callconv(.c) jof_types.ra8_err_t {
    const st: *jof_types.jof_prod_state_t = @ptrCast(@alignCast(ctx.?));
    const err = priv_jof_on_geom(st, width, height, channels);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    const row_bytes = std.math.mul(u32, @as(u32, width), @as(u32, channels)) catch return jof_types.k_ra8_err_invalid_size;
    const cap = std.math.mul(u32, row_bytes, @as(u32, stripe_rows)) catch return jof_types.k_ra8_err_invalid_size;
    const buf = priv_jof_bump_take(st.*.bump, cap);
    if (buf == null) {
        return jof_types.k_ra8_err_invalid_size;
    }
    out_stripe.* = @ptrCast(buf.?);
    out_stripe_cap.* = cap;
    return jof_types.k_ra8_ok;
}

/// Emit the tile index and footer, then fill the caller's info. Ports
/// internal_finish.
pub fn internal_finish(st: *jof_types.jof_prod_state_t, out_info: *jof_types.jof_info_t) callconv(.c) jof_types.ra8_err_t {
    if (st.*.tiles_done != st.*.tile_count) {
        return jof_types.k_ra8_err_validation_failed;
    }
    const index_off: u32 = st.*.written;
    var err = internal_sink(st, st.*.idx, @as(usize, st.*.tile_count) * @as(usize, jof_types.k_jof_index_entry));
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    var ftr: [jof_types.k_jof_footer_bytes]u8 = std.mem.zeroes([jof_types.k_jof_footer_bytes]u8);
    internal_wr_u32(ftr[jof_types.k_jof_ftr_index_off..].ptr, index_off);
    internal_wr_u32(ftr[jof_types.k_jof_ftr_tile_count..].ptr, st.*.tile_count);
    internal_wr_u32(ftr[jof_types.k_jof_ftr_total_size..].ptr, st.*.written +% @as(u32, jof_types.k_jof_footer_bytes));
    ftr[jof_types.k_jof_ftr_magic] = 'J';
    ftr[jof_types.k_jof_ftr_magic + 1] = 'O';
    ftr[jof_types.k_jof_ftr_magic + 2] = 'F';
    ftr[jof_types.k_jof_ftr_magic + 3] = 'E';
    err = internal_sink(st, &ftr, ftr.len);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    out_info.*.width = st.*.w;
    out_info.*.height = st.*.h;
    out_info.*.tile_w = st.*.cfg.?.*.tile_w;
    out_info.*.tile_h = st.*.cfg.?.*.tile_h;
    out_info.*.tile_cols = st.*.tile_cols;
    out_info.*.tile_rows = st.*.tile_rows;
    out_info.*.bpp = st.*.bpp;
    out_info.*.codec = st.*.cfg.?.*.codec;
    out_info.*.tile_count = st.*.tile_count;
    out_info.*.index_off = index_off;
    out_info.*.total_size = st.*.written;
    return jof_types.k_ra8_ok;
}

/// Validate the caller configuration's non-pointer invariants: non-zero tile
/// geometry and a known codec. Ports internal_check_cfg.
fn internal_check_cfg(cfg: *const jof_types.jof_produce_cfg_t) callconv(.c) jof_types.ra8_err_t {
    if ((cfg.*.tile_w == 0) or (cfg.*.tile_h == 0)) {
        return jof_types.k_ra8_err_invalid_arg;
    }
    if (cfg.*.codec > @as(u8, @intCast(jof_types.k_jof_codec_deflate))) {
        return jof_types.k_ra8_err_invalid_arg;
    }
    return jof_types.k_ra8_ok;
}

/// Reset the transcode state and carve the deflate scratch. Ports
/// internal_init_state.
fn internal_init_state(st: *jof_types.jof_prod_state_t, cfg: *const jof_types.jof_produce_cfg_t) callconv(.c) jof_types.ra8_err_t {
    st.* = std.mem.zeroes(jof_types.jof_prod_state_t);
    st.*.cfg = cfg;
    st.*.bump_store = .{ .base = cfg.*.work, .cap = cfg.*.work_cap, .off = 0 };
    st.*.bump = &st.*.bump_store;
    st.*.cap_w = if ((cfg.*.max_width != 0) and (@as(u32, cfg.*.max_width) < @as(u32, jof_types.k_jof_max_dim)))
        cfg.*.max_width
    else
        @intCast(jof_types.k_jof_max_dim);
    st.*.cap_h = if ((cfg.*.max_height != 0) and (@as(u32, cfg.*.max_height) < @as(u32, jof_types.k_jof_max_dim)))
        cfg.*.max_height
    else
        @intCast(jof_types.k_jof_max_dim);
    if (cfg.*.codec == jof_types.k_jof_codec_deflate) {
        st.*.dfl_len = k_ra8_compress_scratch_bytes;
        const dfl = priv_jof_bump_take(st.*.bump, st.*.dfl_len);
        if (dfl == null) {
            return jof_types.k_ra8_err_invalid_size;
        }
        st.*.dfl = @ptrCast(dfl.?);
    }
    return jof_types.k_ra8_ok;
}

/// Pull the sniff head (both formats need at least these bytes): loops the
/// pull seam until the fixed sniff length arrives. Ports internal_sniff_head.
fn internal_sniff_head(cfg: *const jof_types.jof_produce_cfg_t, head: *[k_jof_sniff_bytes]u8) callconv(.c) jof_types.ra8_err_t {
    var head_len: usize = 0;
    while (head_len < @as(usize, k_jof_sniff_bytes)) {
        var got: usize = 0;
        const err = cfg.*.pull.?(cfg.*.pull_ctx, @ptrCast(&head[head_len]), @as(usize, k_jof_sniff_bytes) - head_len, &got);
        if (err != jof_types.k_ra8_ok) {
            return err;
        }
        if (got == 0) {
            return jof_types.k_ra8_err_protocol_error; // too short to be a JPEG/PNG
        }
        head_len += got;
    }
    return jof_types.k_ra8_ok;
}

/// Dispatch the sniffed source to the matching decoder. Ports
/// internal_dispatch.
fn internal_dispatch(st: *jof_types.jof_prod_state_t, head: [*]const u8, pfx: *jof_types.jof_prefix_pull_t) callconv(.c) jof_types.ra8_err_t {
    if ((head[0] == k_jof_jpeg_soi_first) and (head[1] == k_jof_jpeg_soi_second)) {
        const window = priv_jof_bump_take(st.*.bump, k_ra8_jpeg_sw_stream_min_window);
        if (window == null) {
            return jof_types.k_ra8_err_invalid_size;
        }
        return fw_jpeg.abi.swDecodeStripes(&priv_jof_prefix_pull, pfx, @ptrCast(window.?), k_ra8_jpeg_sw_stream_min_window, &internal_jpeg_geom, &priv_jof_on_rows, st);
    }
    const sniffed = internal_sniffed(head, @as(usize, k_jof_sniff_bytes));
    if (sniffed == k_ra8_imgdec_format_png) {
        return priv_jof_png_rows(priv_jof_prefix_pull, pfx, st.*.bump, st.*.cap_w, st.*.cap_h, priv_jof_on_geom, priv_jof_on_rows, st);
    }
    if (sniffed == k_ra8_imgdec_format_webp) {
        return priv_jof_webp_transcode(st, pfx);
    }
    return jof_types.k_ra8_err_not_supported; // not a JPEG/PNG/WebP source
}

/// Sniff the container, read its declared geometry and range-check it. Ports
/// internal_probe_sniff.
fn internal_probe_sniff(data: [*]const u8, len: usize, out_w: *u16, out_h: *u16) callconv(.c) jof_types.ra8_err_t {
    if (len < @as(usize, k_jof_sniff_bytes)) {
        return jof_types.k_ra8_err_not_supported; // too short to carry any accepted magic
    }
    var w: u32 = 0;
    var h: u32 = 0;
    if ((data[0] == k_jof_jpeg_soi_first) and (data[1] == k_jof_jpeg_soi_second)) {
        return fw_jpeg.abi.swGetDimensions(data, @intCast(len), out_w, out_h);
    }
    const sniffed = internal_sniffed(data, len);
    if (sniffed == k_ra8_imgdec_format_png) {
        var geom: fw_imgdec_geom_t = std.mem.zeroes(fw_imgdec_geom_t);
        const n: u32 = if (len > @as(usize, 4294967295)) 4294967295 else @intCast(len);
        const rc = fw_imgdec.c_abi.fw_imgdec_dims(data, n, @ptrCast(&geom));
        if (rc != jof_types.k_ra8_ok) {
            return rc;
        }
        w = geom.width_px;
        h = geom.height_px;
    } else if (sniffed == k_ra8_imgdec_format_webp) {
        const rc = webp.abi.fw_webp_get_info(data, len, &w, &h);
        if (rc != jof_types.k_ra8_ok) {
            return rc;
        }
    } else {
        return jof_types.k_ra8_err_not_supported; // not a JPEG/PNG/WebP source
    }
    if ((w == 0) or (h == 0) or (w > @as(u32, jof_types.k_jof_max_dim)) or (h > @as(u32, jof_types.k_jof_max_dim))) {
        return jof_types.k_ra8_err_invalid_size;
    }
    out_w.* = @intCast(w);
    out_h.* = @intCast(h);
    return jof_types.k_ra8_ok;
}

/// Probe entry: the public null-pointer contract over internal_probe_sniff.
/// Ports jof_probe_dims.
pub export fn jof_probe_dims(data: ?[*]const u8, len: usize, out_w: ?*u16, out_h: ?*u16) callconv(.c) jof_types.ra8_err_t {
    if (data == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (out_w == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (out_h == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    return internal_probe_sniff(data.?, len, out_w.?, out_h.?);
}

/// Post-decode checks, final band flush and trailer emission. Ports
/// internal_epilogue.
fn internal_epilogue(st: *jof_types.jof_prod_state_t, out_info: *jof_types.jof_info_t) callconv(.c) jof_types.ra8_err_t {
    // mcdc-deactivated: post-decode contract guard; both in-tree decoders return success only after the geometry hook fired and every declared row was delivered (short/hostile streams abort inside the decoder), so neither condition can be flipped through the public producer entry.
    if ((st.*.geom_done == 0) or (st.*.rows_seen != @as(u32, st.*.h))) {
        return jof_types.k_ra8_err_validation_failed; // decoder under-delivered
    }
    if (st.*.band_fill > 0) {
        const err = internal_flush_band(st, st.*.band_fill);
        if (err != jof_types.k_ra8_ok) {
            return err;
        }
        st.*.band_fill = 0;
    }
    return internal_finish(st, out_info);
}

/// Reject any NULL jof_produce argument or seam. Ports
/// internal_produce_args_ok.
fn internal_produce_args_ok(cfg: ?*const jof_types.jof_produce_cfg_t, out_info: ?*const jof_types.jof_info_t) callconv(.c) jof_types.ra8_err_t {
    const c = cfg orelse return jof_types.k_ra8_err_null_ptr;
    if (out_info == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (c.pull == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (c.sink == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (c.work == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    return jof_types.k_ra8_ok;
}

/// The producer's single-instance static state (jof_produce.c carried it as
/// a function-local static; the transcode is not thread-safe or re-entrant).
var s_prod: jof_types.jof_prod_state_t = undefined;

/// Public transcode entry: validate, init, sniff, dispatch, epilogue. Ports
/// jof_produce.
pub export fn jof_produce(cfg: ?*const jof_types.jof_produce_cfg_t, out_info: ?*jof_types.jof_info_t) callconv(.c) jof_types.ra8_err_t {
    var err = internal_produce_args_ok(cfg, out_info);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    const c = cfg.?;
    err = internal_check_cfg(c);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    const st: *jof_types.jof_prod_state_t = &s_prod;
    err = internal_init_state(st, c);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    var head: [k_jof_sniff_bytes]u8 = std.mem.zeroes([k_jof_sniff_bytes]u8);
    err = internal_sniff_head(c, &head);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    var pfx: jof_types.jof_prefix_pull_t = .{
        .head = &head,
        .head_len = @sizeOf(@TypeOf(head)),
        .pos = 0,
        .inner = c.pull,
        .inner_ctx = c.pull_ctx,
    };
    err = internal_dispatch(st, &head, &pfx);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    return internal_epilogue(st, out_info.?);
}

test "jof_produce: little-endian encoders and emit_header serialize valid JOF1 header" {
    const testing = std.testing;
    var le2: [2]u8 = undefined;
    internal_wr_u16(&le2, 0x1234);
    try testing.expectEqualSlices(u8, &.{ 0x34, 0x12 }, &le2);

    var le4: [4]u8 = undefined;
    internal_wr_u32(&le4, 0x89ABCDEF);
    try testing.expectEqualSlices(u8, &.{ 0xEF, 0xCD, 0xAB, 0x89 }, &le4);

    var backing: [64]u8 = @splat(0);
    var store = jof_types.jof_memstore_t{ .buf = &backing, .cap = backing.len, .len = 0 };
    const cfg = jof_types.jof_produce_cfg_t{
        .sink = parse.jof_memstore_sink,
        .sink_ctx = &store,
        .tile_w = 16,
        .tile_h = 8,
        .codec = jof_types.k_jof_codec_raw,
    };
    var st = jof_types.jof_prod_state_t{
        .cfg = &cfg,
        .w = 32,
        .h = 16,
        .bpp = 3,
        .tile_count = 4,
    };
    try testing.expectEqual(jof_types.k_ra8_ok, internal_emit_header(&st));
    try testing.expectEqual(@as(usize, jof_types.k_jof_hdr_bytes), store.len);
    try testing.expectEqualStrings("JOF1", backing[0..4]);
    try testing.expectEqual(@as(u8, 3), backing[jof_types.k_jof_ofs_bpp]);
    try testing.expectEqual(@as(u8, jof_types.k_jof_codec_raw), backing[jof_types.k_jof_ofs_codec]);
}

test "jof_produce: priv_jof_prefix_pull replays buffered prefix before delegating" {
    const testing = std.testing;
    const Tail = struct {
        called: bool = false,
        fn pull(ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) jof_types.ra8_err_t {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.called = true;
            const take = @min(cap, 2);
            buf.?[0] = 'X';
            if (take > 1) buf.?[1] = 'Y';
            got.?.* = take;
            return jof_types.k_ra8_ok;
        }
    };
    var tail = Tail{};
    const head = [_]u8{ 'A', 'B', 'C' };
    var pfx = jof_types.jof_prefix_pull_t{
        .head = &head,
        .head_len = head.len,
        .pos = 0,
        .inner = Tail.pull,
        .inner_ctx = &tail,
    };
    var out: [4]u8 = undefined;
    var got: usize = 0;
    try testing.expectEqual(jof_types.k_ra8_ok, priv_jof_prefix_pull(&pfx, &out, 2, &got));
    try testing.expectEqual(@as(usize, 2), got);
    try testing.expectEqualStrings("AB", out[0..2]);
    try testing.expect(!tail.called);

    try testing.expectEqual(jof_types.k_ra8_ok, priv_jof_prefix_pull(&pfx, &out, 4, &got));
    try testing.expectEqual(@as(usize, 1), got);
    try testing.expectEqual(@as(u8, 'C'), out[0]);

    try testing.expectEqual(jof_types.k_ra8_ok, priv_jof_prefix_pull(&pfx, &out, 4, &got));
    try testing.expect(tail.called);
    try testing.expectEqualStrings("XY", out[0..got]);
}
