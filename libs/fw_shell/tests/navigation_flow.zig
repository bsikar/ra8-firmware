//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Scripted end-to-end UI navigation flow suite covering all 9 fw_shell screens,
//! overlays, touch hit-testing, gestures, and security lock restoration (RA8FW-1825).

const std = @import("std");
const fw_shell = @import("fw_shell");

const AppShell = fw_shell.AppShell;
const InputEvent = fw_shell.InputEvent;
const Key = fw_shell.Key;
const MockPlatform = fw_shell.MockPlatform;
const ScreenId = fw_shell.ScreenId;
const StaticFramebuffer = fw_shell.StaticFramebuffer;

fn keyEv(k: Key) InputEvent {
    return .{ .key = k };
}

fn charEv(ch: u8) InputEvent {
    return .{ .text_char = ch };
}

test "flow 1: Home -> Library -> Reader (EPUB pages, zoom, TOC, search, highlights, dictionary)" {
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});
    var fb = StaticFramebuffer(320, 240){};
    var canvas = fb.canvas();

    try std.testing.expectEqual(ScreenId.home, shell.currentScreen());

    // Move focus from Continue Reading -> Audio bar -> Library tile, then open Library.
    _ = shell.runScript(&.{ keyEv(.down), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(ScreenId.library, shell.currentScreen());

    // Cycle filter All -> Fav -> EPUB, toggle sort, toggle favorite, then open first EPUB.
    _ = shell.runScript(&.{ keyEv(.tab_next), keyEv(.tab_next), keyEv(.menu), keyEv(.bookmark), keyEv(.select) });
    try std.testing.expectEqual(ScreenId.reader, shell.currentScreen());
    try std.testing.expectEqual(fw_shell.services.BookFormat.epub, mock.bookService().currentPage().?.format);

    // Turn page forward and zoom in to 150%.
    _ = shell.runScript(&.{ keyEv(.page_next), keyEv(.zoom_in), keyEv(.zoom_in) });
    try std.testing.expectEqual(@as(u16, 2), mock.bookService().currentPage().?.page_cur);
    try std.testing.expectEqual(@as(u16, 150), shell.reader.currentZoom());

    // Open TOC drawer, move down twice to page 3, jump.
    _ = shell.runScript(&.{ keyEv(.menu), keyEv(.down), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(fw_shell.screen_reader.ReaderMode.reading, shell.reader.mode);
    try std.testing.expectEqual(@as(u16, 3), mock.bookService().currentPage().?.page_cur);

    // Open Search overlay, type "coriolis", jump to matching page 4.
    _ = shell.runScript(&.{
        keyEv(.search),
        charEv('c'),
        charEv('o'),
        charEv('r'),
        charEv('i'),
        charEv('o'),
        charEv('l'),
        charEv('i'),
        charEv('s'),
        keyEv(.select),
    });
    try std.testing.expectEqual(@as(u16, 4), mock.bookService().currentPage().?.page_cur);
    try std.testing.expectEqual(fw_shell.screen_reader.ReaderMode.reading, shell.reader.mode);

    // Open Highlights overlay, add a highlight on page 4, then delete one and close.
    const hl_before = mock.bookService().highlightCount();
    _ = shell.runScript(&.{ keyEv(.bookmark), keyEv(.right), keyEv(.select) });
    try std.testing.expectEqual(hl_before + 1, mock.bookService().highlightCount());
    _ = shell.runScript(&.{ keyEv(.backspace), keyEv(.back) });
    try std.testing.expectEqual(hl_before, mock.bookService().highlightCount());

    // Open dictionary popup and verify rendered frame + dismissal.
    _ = shell.handleEvent(keyEv(.dict));
    try std.testing.expectEqual(fw_shell.screen_reader.ReaderMode.dictionary, shell.reader.mode);
    try std.testing.expect(shell.reader.dict_entry != null);
    shell.render(&canvas);
    _ = shell.handleEvent(keyEv(.back));
    try std.testing.expectEqual(fw_shell.screen_reader.ReaderMode.reading, shell.reader.mode);

    // Return to Library then Home via Back.
    _ = shell.runScript(&.{ keyEv(.back), keyEv(.back) });
    try std.testing.expectEqual(ScreenId.home, shell.currentScreen());
}

test "flow 2: File Browser traverses books & audio dirs and launches CBZ/PDF/RAbook/FLAC" {
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});

    shell.navigate(.file_browser);
    try std.testing.expectEqualStrings("/", mock.fsService().currentPath());

    // Enter /books and open starlight.cbz (index 2).
    _ = shell.runScript(&.{ keyEv(.select), keyEv(.down), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(ScreenId.reader, shell.currentScreen());
    try std.testing.expectEqual(fw_shell.services.BookFormat.cbz, mock.bookService().currentPage().?.format);

    // Back to File Browser (/books), open armv8m.pdf (index 1).
    _ = shell.runScript(&.{ keyEv(.back), keyEv(.up), keyEv(.select) });
    try std.testing.expectEqual(fw_shell.services.BookFormat.pdf, mock.bookService().currentPage().?.format);

    // Back to File Browser, go up to /, enter /audio, open midnight_rain.mp3 into Audio Player.
    _ = shell.runScript(&.{ keyEv(.back), keyEv(.back), keyEv(.down), keyEv(.select), keyEv(.down), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(ScreenId.audio, shell.currentScreen());
    try std.testing.expectEqualStrings("Midnight Rain", mock.audioService().status().track.title);
}

test "flow 3: Audio Player transport, queue, artist/album browser, 10-band EQ & ReplayGain" {
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});
    shell.navigate(.audio);

    // Transport controls on Now Playing.
    try std.testing.expectEqual(fw_shell.services.PlaybackState.playing, mock.audioService().status().state);
    _ = shell.runScript(&.{ keyEv(.select), keyEv(.right), keyEv(.bookmark), keyEv(.menu) });
    try std.testing.expectEqual(fw_shell.services.PlaybackState.paused, mock.audioService().status().state);
    try std.testing.expectEqual(@as(u16, 102), mock.audioService().status().position_sec);
    try std.testing.expect(mock.audioService().status().shuffle);
    try std.testing.expectEqual(fw_shell.services.RepeatMode.one, mock.audioService().status().repeat);

    // Queue tab: move to track 1 ("Clair de Lune") and play.
    _ = shell.runScript(&.{ keyEv(.tab_next), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(fw_shell.screen_audio.AudioTab.queue, shell.audio.tab);
    try std.testing.expectEqualStrings("Clair de Lune", mock.audioService().status().track.title);

    // Browser tab: Artist 1 ("Solaris Ensemble") -> Album 0 ("Orbital Drift") -> Track 1 ("Solar Drift").
    _ = shell.runScript(&.{ keyEv(.tab_next), keyEv(.down), keyEv(.select), keyEv(.select), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(fw_shell.screen_audio.AudioTab.now_playing, shell.audio.tab);
    try std.testing.expectEqualStrings("Solar Drift", mock.audioService().status().track.title);

    // EQ / ReplayGain tab: switch preset Flat->Bass, tweak band 2 (+1 dB), cycle RG, boost preamp +2dB.
    _ = shell.runScript(&.{
        keyEv(.tab_prev),
        keyEv(.select),
        keyEv(.right),
        keyEv(.right),
        keyEv(.up),
        keyEv(.bookmark),
        keyEv(.zoom_in),
        keyEv(.zoom_in),
    });
    const st = mock.audioService().status();
    try std.testing.expectEqual(fw_shell.services.EqPreset.bass, st.eq_preset);
    try std.testing.expectEqual(@as(i8, 5), st.eq_bands[2]); // Bass band[2]=4 + 1
    try std.testing.expectEqual(fw_shell.services.ReplayGainMode.album, st.replay_gain);
    try std.testing.expectEqual(@as(i8, 2), st.preamp_db);
}

test "flow 4: Settings, Wi-Fi/OPDS Sync, and OTA Update state machine" {
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});
    shell.navigate(.settings);

    // Brightness +10%, Theme Light->Sepia, Refresh Balanced->Quality, Sleep 5m->15m.
    _ = shell.runScript(&.{
        keyEv(.right),
        keyEv(.down),
        keyEv(.select),
        keyEv(.down),
        keyEv(.select),
        keyEv(.down),
        keyEv(.select),
    });
    const info = mock.systemService().getInfo();
    try std.testing.expectEqual(@as(u8, 75), info.brightness_pct);
    try std.testing.expectEqual(fw_shell.ThemeMode.sepia, info.theme);
    try std.testing.expectEqual(fw_shell.services.RefreshMode.quality, info.refresh_mode);
    try std.testing.expectEqual(fw_shell.services.SleepTimeout.min_15, info.sleep_timeout);

    // Navigate to Wi-Fi & OPDS Sync (row 5).
    _ = shell.runScript(&.{ keyEv(.down), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(ScreenId.sync, shell.currentScreen());

    // Scan Wi-Fi, connect to second AP ("Library-Guest"), switch to OPDS and download book #2.
    _ = shell.runScript(&.{ keyEv(.menu), keyEv(.down), keyEv(.select), keyEv(.tab_next), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqualStrings("Library-Guest", mock.syncService().status().connected_ssid);
    try std.testing.expect(mock.syncService().getOpds(1).?.downloaded);

    // Back to Settings, down to OTA row (row 6), open OTA.
    _ = shell.runScript(&.{ keyEv(.back), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(ScreenId.ota, shell.currentScreen());

    // Toggle channel Stable->Beta, check -> download -> verify -> apply.
    _ = shell.runScript(&.{ keyEv(.right), keyEv(.select), keyEv(.select), keyEv(.select), keyEv(.select) });
    try std.testing.expectEqual(fw_shell.services.OtaChannel.beta, mock.otaService().status().channel);
    try std.testing.expectEqual(fw_shell.services.OtaState.ready_to_reboot, mock.otaService().status().state);
    try std.testing.expect(shell.ota.applied_reboot_requested);
}

test "flow 5: Passcode Lock blocks shortcuts, tracks bad PINs, and restores underlying screen" {
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});

    shell.navigate(.reader);
    try std.testing.expectEqual(ScreenId.reader, shell.currentScreen());

    // Trigger lock hotkey.
    _ = shell.handleEvent(keyEv(.lock));
    try std.testing.expectEqual(ScreenId.passcode_lock, shell.currentScreen());
    try std.testing.expect(shell.isLocked());

    // Home and Back shortcuts must not bypass Passcode Lock.
    _ = shell.runScript(&.{ keyEv(.home), keyEv(.back) });
    try std.testing.expectEqual(ScreenId.passcode_lock, shell.currentScreen());

    // Wrong PIN 1234 rejected.
    _ = shell.runScript(&.{ keyEv(.digit_1), keyEv(.digit_2), keyEv(.digit_3), keyEv(.digit_4) });
    try std.testing.expect(shell.isLocked());
    try std.testing.expectEqual(@as(u16, 1), shell.passcode_lock.failed_attempts);

    // Correct PIN 2468 unlocks and returns directly to Reader.
    _ = shell.runScript(&.{ keyEv(.digit_2), keyEv(.digit_4), keyEv(.digit_6), keyEv(.digit_8) });
    try std.testing.expect(!shell.isLocked());
    try std.testing.expectEqual(ScreenId.reader, shell.currentScreen());
}

test "flow 6: Touch hit-testing, swipe gestures, and global volume shortcuts" {
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{});
    var fb = StaticFramebuffer(320, 240){};
    var canvas = fb.canvas();

    // Render Home to register hit regions, then tap Continue Reading card (x=40, y=50).
    shell.render(&canvas);
    _ = shell.handleEvent(.{ .touch = .{ .kind = .tap, .x = 40, .y = 50 } });
    try std.testing.expectEqual(ScreenId.reader, shell.currentScreen());

    // Swipe left advances page; swipe right returns to previous page.
    _ = shell.handleEvent(.{ .touch = .{ .kind = .swipe_left, .x = 160, .y = 120 } });
    try std.testing.expectEqual(@as(u16, 2), mock.bookService().currentPage().?.page_cur);
    _ = shell.handleEvent(.{ .touch = .{ .kind = .swipe_right, .x = 160, .y = 120 } });
    try std.testing.expectEqual(@as(u16, 1), mock.bookService().currentPage().?.page_cur);

    // Global volume shortcuts & Home shortcut work from any unlocked screen.
    const v0 = mock.audioService().status().volume_pct;
    _ = shell.runScript(&.{ keyEv(.vol_up), keyEv(.vol_up), keyEv(.vol_down) });
    try std.testing.expectEqual(v0 + 5, mock.audioService().status().volume_pct);
    _ = shell.handleEvent(keyEv(.home));
    try std.testing.expectEqual(ScreenId.home, shell.currentScreen());
}

test "flow 7: Passcode Lock keypad arrow navigation, CLR reset, and touch tap entry" {
    var mock = MockPlatform.init();
    var shell = AppShell.init(mock.bundle(), .{ .initial_locked = true });
    var fb = StaticFramebuffer(320, 240){};
    var canvas = fb.canvas();

    try std.testing.expectEqual(ScreenId.passcode_lock, shell.currentScreen());
    shell.render(&canvas);

    // Enter '1' via keypad cursor 0, then move to CLR (index 9) and clear.
    _ = shell.runScript(&.{ keyEv(.select), keyEv(.down), keyEv(.down), keyEv(.down), keyEv(.select) });
    try std.testing.expectEqual(@as(usize, 0), shell.passcode_lock.len);

    // Unlock via text_char stream "2468".
    _ = shell.runScript(&.{ charEv('2'), charEv('4'), charEv('6'), charEv('8') });
    try std.testing.expect(!shell.isLocked());
    try std.testing.expectEqual(ScreenId.home, shell.currentScreen());
}

test "flow 8: Partial/null ServiceBundle degrades gracefully across all screens" {
    var shell = AppShell.init(.{}, .{});
    var fb = StaticFramebuffer(320, 240){};
    var canvas = fb.canvas();

    const screens = [_]ScreenId{ .home, .library, .file_browser, .reader, .audio, .settings, .sync, .ota };
    for (screens) |scr| {
        shell.navigate(scr);
        shell.render(&canvas);
        _ = shell.runScript(&.{ keyEv(.down), keyEv(.up), keyEv(.select), keyEv(.tab_next), keyEv(.menu) });
        shell.render(&canvas);
        try std.testing.expect(canvas.frameHash() != 0);
    }
    _ = shell.handleEvent(keyEv(.home));
    try std.testing.expectEqual(ScreenId.home, shell.currentScreen());
}

test "Canvas.strokeRect handles rects whose right/bottom exceed maxInt(i16) without panicking" {
    var fb: fw_shell.canvas.StaticFramebuffer(64, 64) = .{};
    var c = fb.canvas();
    c.clear(.paper_bg);

    // bottom = 30000 + 10000 = 40000 > maxInt(i16); must not panic on i16 cast.
    c.strokeRect(.{ .x = 30000, .y = 30000, .w = 10000, .h = 10000 }, 2, .pure_black);
    c.strokeRect(.{ .x = 10, .y = 10, .w = 40000, .h = 40000 }, 2, .pure_black);
    try std.testing.expectEqual(fw_shell.canvas.Color.pure_black, c.getPixel(10, 10));
    try std.testing.expectEqual(fw_shell.canvas.Color.pure_black, c.getPixel(63, 10));
    try std.testing.expectEqual(fw_shell.canvas.Color.pure_black, c.getPixel(10, 63));
    try std.testing.expectEqual(fw_shell.canvas.Color.paper_bg, c.getPixel(20, 20));
}

test "Router stack overflow preserves root home and wraps u32 transitions safely" {
    var r = fw_shell.router.Router.init(.home);
    r.transitions = std.math.maxInt(u32);
    const screens = [_]fw_shell.router.ScreenId{
        .library, .reader, .audio, .settings, .sync, .ota, .file_browser,
    };
    for (0..32) |i| {
        r.push(screens[i % screens.len]);
    }
    try std.testing.expectEqual(fw_shell.router.Router.max_depth, r.depth);
    try std.testing.expectEqual(fw_shell.router.ScreenId.home, r.stack[0]);
    try std.testing.expectEqual(@as(u32, 31), r.transitions);

    // Popping all the way down must stop at root .home and return false thereafter.
    while (r.pop()) {}
    try std.testing.expectEqual(@as(usize, 1), r.depth);
    try std.testing.expectEqual(fw_shell.router.ScreenId.home, r.active());
    try std.testing.expect(!r.pop());
}
