//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `fw_jpeg.abi.swEncode` used by `fw_camera`
//! standalone backend tests (replaces link-time `export fn fw_jpeg_sw_encode`).

pub const Encoder = struct {
    calls: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    quality: u8 = 0,
    capacity: u32 = 0,
    first_workspace_byte: u8 = 0,
    produced: u32 = 4,
    result: u16 = 0,
};

pub var encoder: Encoder = .{};

pub const abi = struct {
    pub fn swEncode(
        rgb_buf: ?[*]const u8,
        width: u16,
        height: u16,
        quality: u8,
        out_buf: ?[*]u8,
        out_capacity: u32,
        out_bytes: ?*u32,
    ) u16 {
        encoder.calls += 1;
        encoder.width = width;
        encoder.height = height;
        encoder.quality = quality;
        encoder.capacity = out_capacity;
        if (rgb_buf) |src| {
            encoder.first_workspace_byte = src[0];
        }
        if (encoder.result != 0) {
            return encoder.result;
        }
        if (out_buf) |dst| {
            var index: u32 = 0;
            while (index < encoder.produced) : (index += 1) {
                dst[index] = @truncate(0xD8 + index);
            }
        }
        if (out_bytes) |slot| {
            slot.* = encoder.produced;
        }
        return 0;
    }
};
