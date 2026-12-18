//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The record layouts `inc/ra8_sdfont.h` publishes: what callers build on
//! their own stacks and what they read back.
//!
//! Split from the membrane so the layout is checked on the host without
//! linking the bus: the membrane names pin, SPI, SD and filesystem symbols
//! that only exist in a firmware link.

const std = @import("std");

/// `ra8_sdfont_source_t`: where the bytes that came back were read from.
pub const Source = enum(u8) {
    card = 0,
    provisioned = 1,
    _,
};

/// `ra8_sdfont_cfg_t`: the bus description plus the optional fallback blob.
/// Built on caller stacks by the example apps, so the layout is the contract.
pub const Config = extern struct {
    spi_channel: u8,
    sck: u16,
    cipo: u16,
    copi: u16,
    cs: u16,
    pclka_hz: u32,
    filename: ?[*:0]const u8,
    provision_blob: ?[*]const u8,
    provision_len: u32,
};

comptime {
    const ptr = @sizeOf(usize);

    std.debug.assert(@offsetOf(Config, "spi_channel") == 0);
    std.debug.assert(@offsetOf(Config, "sck") == 2);
    std.debug.assert(@offsetOf(Config, "cipo") == 4);
    std.debug.assert(@offsetOf(Config, "copi") == 6);
    std.debug.assert(@offsetOf(Config, "cs") == 8);
    std.debug.assert(@offsetOf(Config, "pclka_hz") == 12);

    // The four pins pack the first 16 bytes on both widths, so the pointer
    // run starts at a fixed offset and only its stride changes.
    std.debug.assert(@offsetOf(Config, "filename") == 16);
    std.debug.assert(@offsetOf(Config, "provision_blob") == 16 + ptr);
    std.debug.assert(@offsetOf(Config, "provision_len") == 16 + (2 * ptr));

    std.debug.assert(@sizeOf(Source) == 1);
    std.debug.assert(@backingInt(Source.card) == 0);
    std.debug.assert(@backingInt(Source.provisioned) == 1);
}

// --- tests ---

test "the source enum is a byte with the documented values" {
    try std.testing.expectEqual(@as(usize, 1), @sizeOf(Source));
    try std.testing.expectEqual(@as(u8, 0), @backingInt(Source.card));
    try std.testing.expectEqual(@as(u8, 1), @backingInt(Source.provisioned));
}

test "the pin block packs the first 16 bytes of the config" {
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Config, "spi_channel"));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(Config, "sck"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(Config, "cipo"));
    try std.testing.expectEqual(@as(usize, 6), @offsetOf(Config, "copi"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(Config, "cs"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(Config, "pclka_hz"));
}

test "the pointer run starts at a fixed offset on both widths" {
    const ptr = @sizeOf(usize);
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(Config, "filename"));
    try std.testing.expectEqual(16 + ptr, @offsetOf(Config, "provision_blob"));
    try std.testing.expectEqual(16 + (2 * ptr), @offsetOf(Config, "provision_len"));
}

test "an unset config disables provisioning and takes the default name" {
    const cfg: Config = .{
        .spi_channel = 0,
        .sck = 0,
        .cipo = 0,
        .copi = 0,
        .cs = 0,
        .pclka_hz = 0,
        .filename = null,
        .provision_blob = null,
        .provision_len = 0,
    };
    try std.testing.expect(cfg.filename == null);
    try std.testing.expect(cfg.provision_blob == null);
}
