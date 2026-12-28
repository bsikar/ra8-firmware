//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public configuration and provenance types for `ra8_sdfont`.

const std = @import("std");

/// Provenance of a loaded font image.
pub const Source = enum(u8) {
    card = 0,
    provisioned = 1,
};

/// Configuration for `ra8_sdfont_load`.
pub const Config = struct {
    spi_channel: u8 = 0,
    sck: u16 = 0,
    cipo: u16 = 0,
    copi: u16 = 0,
    cs: u16 = 0,
    pclka_hz: u32 = 0,
    filename: ?[*:0]const u8 = null,
    provision_blob: ?[*]const u8 = null,
    provision_len: u32 = 0,
};

test "Config defaults are zero/null and Source discriminants stay stable" {
    const cfg: Config = .{};
    try std.testing.expectEqual(@as(u8, 0), cfg.spi_channel);
    try std.testing.expectEqual(@as(?[*:0]const u8, null), cfg.filename);
    try std.testing.expectEqual(@as(u8, 0), @backingInt(Source.card));
    try std.testing.expectEqual(@as(u8, 1), @backingInt(Source.provisioned));
}
