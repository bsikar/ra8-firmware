//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public API root for `fw_audio` pure-Zig freestanding zero-heap lossy &
//! audiobook decoders (RA8FW-1676..1685):
//! - Ogg page/packet demuxer & OpusHead/OpusTags parser (`ogg`)
//! - Opus RFC 6716 range coder, fixed-point CELT, SILK & Hybrid combiner (`opus*`)
//! - MP3 MPEG-1/2 Layer III decoder + Xing/VBRI VBR seek & ID3v1/v2 (`mp3*`)
//! - ISO BMFF / MP4 (M4A/M4B) demuxer with sample-accurate seek & chapters (`mp4`)
//! - AAC-LC ADTS & raw bitstream decoder (`aac*`)

const std = @import("std");

pub const bitstream = @import("bitstream.zig");
pub const fixed = @import("fixed.zig");
pub const ogg = @import("ogg.zig");
pub const opus_range = @import("opus_range.zig");
pub const opus_celt = @import("opus_celt.zig");
pub const opus_silk = @import("opus_silk.zig");
pub const opus = @import("opus.zig");
pub const mp3_tables = @import("mp3_tables.zig");
pub const mp3 = @import("mp3.zig");
pub const mp3_meta = @import("mp3_meta.zig");
pub const mp4 = @import("mp4.zig");
pub const aac_tables = @import("aac_tables.zig");
pub const aac = @import("aac.zig");

// --- tests ---

test {
    std.testing.refAllDecls(@This());
}
