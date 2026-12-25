//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic host PPM golden rendering suite covering all fw_shell screens
//! and interactive overlays (RA8FW-1825).

const std = @import("std");
const fw_shell = @import("fw_shell");

const AppShell = fw_shell.AppShell;
const Canvas = fw_shell.Canvas;
const MockPlatform = fw_shell.MockPlatform;
const StaticFramebuffer = fw_shell.StaticFramebuffer;

const width: u16 = 320;
const height: u16 = 240;

const GoldenCase = struct {
    name: []const u8,
    path: []const u8,
    expected: []const u8,
};

const goldens = [_]GoldenCase{
    .{ .name = "home", .path = "tests/golden/home.ppm", .expected = @embedFile("golden/home.ppm") },
    .{ .name = "library", .path = "tests/golden/library.ppm", .expected = @embedFile("golden/library.ppm") },
    .{ .name = "file_browser", .path = "tests/golden/file_browser.ppm", .expected = @embedFile("golden/file_browser.ppm") },
    .{ .name = "reader", .path = "tests/golden/reader.ppm", .expected = @embedFile("golden/reader.ppm") },
    .{ .name = "reader_dictionary", .path = "tests/golden/reader_dictionary.ppm", .expected = @embedFile("golden/reader_dictionary.ppm") },
    .{ .name = "audio_now_playing", .path = "tests/golden/audio_now_playing.ppm", .expected = @embedFile("golden/audio_now_playing.ppm") },
    .{ .name = "audio_eq", .path = "tests/golden/audio_eq.ppm", .expected = @embedFile("golden/audio_eq.ppm") },
    .{ .name = "settings", .path = "tests/golden/settings.ppm", .expected = @embedFile("golden/settings.ppm") },
    .{ .name = "sync_wifi", .path = "tests/golden/sync_wifi.ppm", .expected = @embedFile("golden/sync_wifi.ppm") },
    .{ .name = "ota", .path = "tests/golden/ota.ppm", .expected = @embedFile("golden/ota.ppm") },
    .{ .name = "passcode_lock", .path = "tests/golden/passcode_lock.ppm", .expected = @embedFile("golden/passcode_lock.ppm") },
};

fn setupCase(index: usize, mock: *MockPlatform, shell: *AppShell) void {
    switch (index) {
        0 => {
            // Home dashboard.
        },
        1 => {
            shell.navigate(.library);
        },
        2 => {
            _ = mock.fsService().enterDir("books");
            shell.navigate(.file_browser);
        },
        3 => {
            _ = mock.bookService().openBook(1);
            shell.navigate(.reader);
        },
        4 => {
            _ = mock.bookService().openBook(1);
            shell.navigate(.reader);
            _ = shell.handleEvent(.{ .key = .dict });
        },
        5 => {
            shell.navigate(.audio);
        },
        6 => {
            mock.audioService().applyEqPreset(.bass);
            shell.navigate(.audio);
            shell.audio.tab = .eq;
            shell.audio.eq_band_selected = 2;
        },
        7 => {
            shell.navigate(.settings);
        },
        8 => {
            shell.navigate(.sync);
        },
        9 => {
            mock.otaService().checkUpdate();
            mock.otaService().startDownload();
            shell.navigate(.ota);
        },
        10 => {
            shell.lock();
            _ = shell.handleEvent(.{ .key = .digit_2 });
            _ = shell.handleEvent(.{ .key = .digit_4 });
        },
        else => unreachable,
    }
}

fn checkOrUpdateGolden(case: GoldenCase, rendered: []const u8) !void {
    const allocator = std.testing.allocator;
    if (std.testing.environ.getAlloc(allocator, "RA8_SHELL_UPDATE_GOLDENS")) |val| {
        defer allocator.free(val);
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = case.path, .data = rendered });
        return;
    } else |_| {}
    try std.testing.expectEqualSlices(u8, case.expected, rendered);
}

test "all 11 shell screens render deterministic byte-exact P6 PPM goldens" {
    var fb = StaticFramebuffer(width, height){};
    var ppm_buf: [Canvas.ppmMaxBytes(width, height)]u8 = undefined;
    var hashes: [goldens.len]u64 = undefined;

    for (goldens, 0..) |case, idx| {
        var mock = MockPlatform.init();
        var shell = AppShell.init(mock.bundle(), .{});
        setupCase(idx, &mock, &shell);

        var c = fb.canvas();
        shell.render(&c);
        const h1 = c.frameHash();
        const ppm1 = try c.encodePpm(&ppm_buf);

        // Verify valid P6 header and exact payload size.
        try std.testing.expect(std.mem.startsWith(u8, ppm1, "P6\n320 240\n255\n"));
        try std.testing.expectEqual(@as(usize, 15 + @as(usize, width) * @as(usize, height) * 3), ppm1.len);

        // Verify repeat render produces identical hash.
        shell.render(&c);
        try std.testing.expectEqual(h1, c.frameHash());

        try checkOrUpdateGolden(case, ppm1);
        hashes[idx] = h1;
    }

    // Every screen/overlay golden must be visually distinct.
    for (hashes, 0..) |hi, i| {
        for (hashes[i + 1 ..]) |hj| {
            try std.testing.expect(hi != hj);
        }
    }
}

test "themes and e-ink grayscale quantization produce deterministic distinct PPM output" {
    var fb = StaticFramebuffer(width, height){};
    var ppm_buf: [Canvas.ppmMaxBytes(width, height)]u8 = undefined;

    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});
    var c = fb.canvas();

    mock.systemService().setTheme(.light);
    shell.render(&c);
    const h_light = c.frameHash();

    mock.systemService().setTheme(.sepia);
    shell.render(&c);
    const h_sepia = c.frameHash();

    mock.systemService().setTheme(.dark);
    shell.render(&c);
    const h_dark = c.frameHash();

    try std.testing.expect(h_light != h_sepia);
    try std.testing.expect(h_sepia != h_dark);
    try std.testing.expect(h_light != h_dark);

    c.eink_grayscale = true;
    const gray_ppm = try c.encodePpm(&ppm_buf);
    const payload = gray_ppm[15..];
    var i: usize = 0;
    while (i + 3 <= payload.len) : (i += 3) {
        try std.testing.expectEqual(payload[i], payload[i + 1]);
        try std.testing.expectEqual(payload[i + 1], payload[i + 2]);
    }
}

test "all book formats and reader overlays render distinct deterministic frames" {
    var fb = StaticFramebuffer(width, height){};
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});
    shell.navigate(.reader);
    var c = fb.canvas();

    var format_hashes: [4]u64 = undefined;
    const ids = [4]u16{ 1, 2, 3, 4 };
    for (ids, 0..) |bid, i| {
        try std.testing.expect(mock.bookService().openBook(bid));
        shell.render(&c);
        format_hashes[i] = c.frameHash();
    }
    for (format_hashes, 0..) |h1, i| {
        for (format_hashes[i + 1 ..]) |h2| try std.testing.expect(h1 != h2);
    }

    try std.testing.expect(mock.bookService().openBook(1));
    const modes = [_]fw_shell.screen_reader.ReaderMode{ .reading, .toc, .search, .highlights, .dictionary };
    var mode_hashes: [5]u64 = undefined;
    for (modes, 0..) |m, i| {
        shell.reader.mode = m;
        if (m == .dictionary) shell.reader.dict_entry = mock.bookService().lookupWord("melange");
        shell.render(&c);
        mode_hashes[i] = c.frameHash();
    }
    for (mode_hashes, 0..) |h1, i| {
        for (mode_hashes[i + 1 ..]) |h2| try std.testing.expect(h1 != h2);
    }
}

test "all audio tabs and sync tabs render distinct deterministic frames" {
    var fb = StaticFramebuffer(width, height){};
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});
    var c = fb.canvas();

    shell.navigate(.audio);
    var audio_hashes: [4]u64 = undefined;
    const tabs = [_]fw_shell.screen_audio.AudioTab{ .now_playing, .queue, .browser, .eq };
    for (tabs, 0..) |t, i| {
        shell.audio.tab = t;
        shell.render(&c);
        audio_hashes[i] = c.frameHash();
    }
    for (audio_hashes, 0..) |h1, i| {
        for (audio_hashes[i + 1 ..]) |h2| try std.testing.expect(h1 != h2);
    }

    shell.navigate(.sync);
    shell.sync.tab = .wifi;
    shell.render(&c);
    const h_wifi = c.frameHash();
    shell.sync.tab = .opds;
    shell.render(&c);
    const h_opds = c.frameHash();
    try std.testing.expect(h_wifi != h_opds);
}
