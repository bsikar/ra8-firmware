//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C-ABI `stb_image.h` compatibility implementation parameterized by
//! `include_jpeg` so firmware targets with a dedicated JPEG backend can link
//! only PNG/GIF/BMP without duplicating logic.

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");

extern fn ra8_img_arena_malloc(bytes: usize) callconv(.c) ?*anyopaque;
extern fn ra8_img_arena_free(ptr: ?*anyopaque) callconv(.c) void;

pub fn exports(comptime include_jpeg: bool) type {
    return struct {
        var s_last_reason: [*:0]const u8 = "";

        fn setReason(err: anyerror) void {
            s_last_reason = switch (err) {
                error.UnsupportedFormat => "unsupported format",
                error.TruncatedData => "truncated image",
                error.CorruptData => "corrupt image",
                error.InvalidDimensions => "invalid dimensions",
                error.OutOfScratch => "outofmem",
                error.DestinationTooSmall => "destination too small",
                error.InvalidArgument => "invalid argument",
                else => "decode failed",
            };
        }

        pub export fn stbi_failure_reason() callconv(.c) [*:0]const u8 {
            return s_last_reason;
        }

        pub export fn stbi_image_free(retval_from_stbi_load: ?*anyopaque) callconv(.c) void {
            ra8_img_arena_free(retval_from_stbi_load);
        }

        pub export fn stbi_info_from_memory(
            buffer: ?[*]const u8,
            len: c_int,
            x: ?*c_int,
            y: ?*c_int,
            comp: ?*c_int,
        ) callconv(.c) c_int {
            const buf = buffer orelse {
                s_last_reason = "null buffer";
                return 0;
            };
            if (len <= 0) {
                s_last_reason = "empty buffer";
                return 0;
            }
            const info = imgdec.probeSelected(buf[0..@intCast(len)], include_jpeg) catch |err| {
                setReason(err);
                return 0;
            };
            if (info.width > std.math.maxInt(c_int) or info.height > std.math.maxInt(c_int)) {
                s_last_reason = "invalid dimensions";
                return 0;
            }
            if (x) |px| px.* = @intCast(info.width);
            if (y) |py| py.* = @intCast(info.height);
            // Upstream stb_image always reports 4 channels for GIFs (RGBA in stbi__gif_info).
            const compat_comp: u32 = if (info.format == .gif) 4 else info.components;
            if (comp) |pc| pc.* = @intCast(compat_comp);
            return 1;
        }

        const SinkCtx = struct {
            dst: [*]u8,
            stride: usize,
            height: u32,
            cap: usize,
            gray_alpha: bool,
        };

        fn sinkOnRow(raw_ctx: ?*anyopaque, row_y: u32, row: []const u8) imgdec.DecodeError!void {
            const ctx: *SinkCtx = @ptrCast(@alignCast(raw_ctx.?));
            if (row_y >= ctx.height) return error.CorruptData;
            const row_off = @as(usize, row_y) * ctx.stride;
            if (ctx.gray_alpha) {
                const px_w = ctx.stride / 2;
                if (row_off + ctx.stride > ctx.cap or row.len < px_w * 4) return error.DestinationTooSmall;
                var x: usize = 0;
                while (x < px_w) : (x += 1) {
                    const s_off = x * 4;
                    ctx.dst[row_off + x * 2] = imgdec.pixel.rgbToGray8(row[s_off], row[s_off + 1], row[s_off + 2]);
                    ctx.dst[row_off + x * 2 + 1] = row[s_off + 3];
                }
            } else {
                if (row.len != ctx.stride or row_off + row.len > ctx.cap) return error.DestinationTooSmall;
                @memcpy(ctx.dst[row_off .. row_off + row.len], row);
            }
        }

        pub export fn stbi_load_from_memory(
            buffer: ?[*]const u8,
            len: c_int,
            x: ?*c_int,
            y: ?*c_int,
            channels_in_file: ?*c_int,
            desired_channels: c_int,
        ) callconv(.c) ?[*]u8 {
            const buf = buffer orelse {
                s_last_reason = "null buffer";
                return null;
            };
            if (len <= 0 or desired_channels < 0 or desired_channels > 4) {
                s_last_reason = "invalid argument";
                return null;
            }
            const slice = buf[0..@intCast(len)];
            const info = imgdec.probeSelected(slice, include_jpeg) catch |err| {
                setReason(err);
                return null;
            };
            if (info.width == 0 or info.height == 0 or
                info.width > std.math.maxInt(c_int) or info.height > std.math.maxInt(c_int))
            {
                s_last_reason = "invalid dimensions";
                return null;
            }

            const compat_comp: u32 = if (info.format == .gif) 4 else info.components;
            const file_ch: c_int = @intCast(compat_comp);
            const out_ch: u32 = if (desired_channels == 0) compat_comp else @intCast(desired_channels);
            const px_count = std.math.mul(usize, info.width, info.height) catch {
                s_last_reason = "too large";
                return null;
            };
            const out_bytes = std.math.mul(usize, px_count, out_ch) catch {
                s_last_reason = "too large";
                return null;
            };

            const out_raw = ra8_img_arena_malloc(out_bytes) orelse {
                s_last_reason = "outofmem";
                return null;
            };
            const out_ptr: [*]u8 = @ptrCast(out_raw);

            const scratch_caps = [_]usize{ 128 * 1024, 64 * 1024, 48 * 1024, 40 * 1024, 32 * 1024, 24 * 1024, 16 * 1024, 12 * 1024, 8 * 1024, 4 * 1024 };
            var scratch_raw: ?*anyopaque = null;
            var scratch_cap: usize = 0;
            for (scratch_caps) |cand| {
                if (ra8_img_arena_malloc(cand)) |ptr| {
                    scratch_raw = ptr;
                    scratch_cap = cand;
                    break;
                }
            }
            const s_ptr_raw = scratch_raw orelse {
                ra8_img_arena_free(out_raw);
                s_last_reason = "outofmem";
                return null;
            };
            defer ra8_img_arena_free(s_ptr_raw);

            const s_ptr: [*]u8 = @ptrCast(s_ptr_raw);
            var scratch = imgdec.ScratchArena.init(s_ptr[0..scratch_cap]);

            const px_fmt: imgdec.PixelFormat = switch (out_ch) {
                1 => .gray8,
                2, 4 => .rgba8888,
                3 => .rgb888,
                else => {
                    ra8_img_arena_free(out_raw);
                    s_last_reason = "bad channels";
                    return null;
                },
            };
            var sink_ctx = SinkCtx{
                .dst = out_ptr,
                .stride = @as(usize, info.width) * @as(usize, out_ch),
                .height = info.height,
                .cap = out_bytes,
                .gray_alpha = (out_ch == 2),
            };
            _ = imgdec.decodeRowsSelected(slice, &scratch, .{ .pixel_format = px_fmt }, .{
                .ctx = &sink_ctx,
                .on_row = sinkOnRow,
            }, include_jpeg) catch |err| {
                setReason(err);
                ra8_img_arena_free(out_raw);
                return null;
            };

            if (x) |px| px.* = @intCast(info.width);
            if (y) |py| py.* = @intCast(info.height);
            if (channels_in_file) |pc| pc.* = file_ch;
            return out_ptr;
        }
    };
}
