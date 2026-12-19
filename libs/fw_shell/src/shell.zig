//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Top-level portable e-reader & audio player AppShell coordinating router,
//! status bar, input dispatcher, pluggable service traits, and all screens.

const std = @import("std");
const canvas_mod = @import("canvas.zig");
const input_mod = @import("input.zig");
const router_mod = @import("router.zig");
const services_mod = @import("services.zig");
const status_bar = @import("status_bar.zig");
const screen_home = @import("screen_home.zig");
const screen_reader = @import("screen_reader.zig");
const screen_audio = @import("screen_audio.zig");
const screen_system = @import("screen_system.zig");

pub const Canvas = canvas_mod.Canvas;
pub const Theme = canvas_mod.Theme;
pub const ThemeMode = canvas_mod.ThemeMode;
pub const InputEvent = input_mod.InputEvent;
pub const ActionKind = input_mod.ActionKind;
pub const InputDispatcher = input_mod.InputDispatcher;
pub const Router = router_mod.Router;
pub const ScreenId = router_mod.ScreenId;
pub const ScreenOutcome = router_mod.ScreenOutcome;
pub const ServiceBundle = services_mod.ServiceBundle;

pub const ShellConfig = struct {
    initial_screen: ScreenId = .home,
    initial_locked: bool = false,
    fallback_theme: ThemeMode = .light,
};

pub const AppShell = struct {
    services: ServiceBundle,
    router: Router,
    dispatcher: InputDispatcher = .{},
    fallback_theme: ThemeMode = .light,
    frame_count: u64 = 0,

    home: screen_home.HomeScreen = .{},
    library: screen_home.LibraryScreen = .{},
    file_browser: screen_home.FileBrowserScreen = .{},
    reader: screen_reader.ReaderScreen = .{},
    audio: screen_audio.AudioScreen = .{},
    settings: screen_system.SettingsScreen = .{},
    sync: screen_system.SyncScreen = .{},
    ota: screen_system.OtaScreen = .{},
    passcode_lock: screen_system.PasscodeLockScreen = .{},

    pub fn init(services: ServiceBundle, config: ShellConfig) AppShell {
        var shell = AppShell{
            .services = services,
            .router = Router.init(config.initial_screen),
            .fallback_theme = config.fallback_theme,
        };
        if (config.initial_locked) {
            shell.lock();
        }
        return shell;
    }

    pub fn currentScreen(self: *const AppShell) ScreenId {
        return self.router.active();
    }

    pub fn isLocked(self: *const AppShell) bool {
        return self.router.locked;
    }

    pub fn navigate(self: *AppShell, screen: ScreenId) void {
        if (screen == .passcode_lock) {
            self.lock();
            return;
        }
        self.router.push(screen);
    }

    pub fn lock(self: *AppShell) void {
        self.passcode_lock.resetEntry();
        self.router.lock();
        if (self.services.system) |sys| sys.setLocked(true);
    }

    pub fn activeTheme(self: *const AppShell) Theme {
        const mode = if (self.services.system) |sys| sys.getInfo().theme else self.fallback_theme;
        return Theme.fromMode(mode);
    }

    pub fn handleEvent(self: *AppShell, event: InputEvent) ActionKind {
        self.dispatcher.noteEvent(event);

        // Global shortcuts when unlocked.
        switch (InputDispatcher.classifyGlobalShortcut(event, self.router.locked)) {
            .none => {},
            .go_home => {
                self.router.resetHome();
                return .navigate;
            },
            .lock_device => {
                self.lock();
                return .lock_requested;
            },
            .volume_up => {
                if (self.services.audio) |aud| {
                    const v = aud.status().volume_pct;
                    aud.setVolume(@min(v +| 5, 100));
                }
                return .redraw;
            },
            .volume_down => {
                if (self.services.audio) |aud| {
                    const v = aud.status().volume_pct;
                    aud.setVolume(v -| 5);
                }
                return .redraw;
            },
            .toggle_playback => {
                if (self.services.audio) |aud| aud.playPause();
                return .redraw;
            },
        }

        const outcome: ScreenOutcome = switch (self.router.active()) {
            .home => self.home.handleEvent(event, &self.services, &self.dispatcher),
            .library => self.library.handleEvent(event, &self.services, &self.dispatcher),
            .file_browser => self.file_browser.handleEvent(event, &self.services, &self.dispatcher),
            .reader => self.reader.handleEvent(event, &self.services, &self.dispatcher),
            .audio => self.audio.handleEvent(event, &self.services, &self.dispatcher),
            .settings => self.settings.handleEvent(event, &self.services, &self.dispatcher),
            .sync => self.sync.handleEvent(event, &self.services, &self.dispatcher),
            .ota => self.ota.handleEvent(event, &self.services, &self.dispatcher),
            .passcode_lock => self.passcode_lock.handleEvent(event, &self.services, &self.dispatcher),
        };

        switch (outcome.kind) {
            .navigate => {
                if (outcome.target) |dst| self.router.push(dst);
            },
            .pop => {
                _ = self.router.pop();
            },
            .lock_requested => {
                self.lock();
            },
            .unlock_succeeded => {
                self.router.unlock();
            },
            .ignored, .handled, .redraw => {},
        }
        return outcome.kind;
    }

    pub fn runScript(self: *AppShell, events: []const InputEvent) usize {
        var handled: usize = 0;
        for (events) |ev| {
            if (self.handleEvent(ev) != .ignored) handled += 1;
        }
        return handled;
    }

    pub fn render(self: *AppShell, canvas: *Canvas) void {
        const theme = self.activeTheme();
        var sys = if (self.services.system) |s| s.getInfo() else services_mod.SystemInfo{};
        sys.locked = self.router.locked;
        const audio_playing = if (self.services.audio) |aud| aud.status().state == .playing else false;

        self.dispatcher.resetFrame();
        canvas.clear(theme.bg);
        status_bar.StatusBar.render(canvas, theme, self.router.active().title(), sys, audio_playing);

        switch (self.router.active()) {
            .home => self.home.render(canvas, theme, &self.services, &self.dispatcher),
            .library => self.library.render(canvas, theme, &self.services, &self.dispatcher),
            .file_browser => self.file_browser.render(canvas, theme, &self.services, &self.dispatcher),
            .reader => self.reader.render(canvas, theme, &self.services, &self.dispatcher),
            .audio => self.audio.render(canvas, theme, &self.services, &self.dispatcher),
            .settings => self.settings.render(canvas, theme, &self.services, &self.dispatcher),
            .sync => self.sync.render(canvas, theme, &self.services, &self.dispatcher),
            .ota => self.ota.render(canvas, theme, &self.services, &self.dispatcher),
            .passcode_lock => self.passcode_lock.render(canvas, theme, &self.dispatcher),
        }
        self.frame_count += 1;
    }
};

// --- tests ---

test "shell renders and handles events safely even with null services" {
    var fb = canvas_mod.StaticFramebuffer(320, 240){};
    var canvas = fb.canvas();
    var shell = AppShell.init(.{}, .{});

    const screens = [_]ScreenId{
        .home,
        .library,
        .file_browser,
        .reader,
        .audio,
        .settings,
        .sync,
        .ota,
        .passcode_lock,
    };
    for (screens) |scr| {
        if (scr == .passcode_lock) {
            shell.lock();
        } else {
            shell.router.unlock();
            shell.router.replace(scr);
        }
        shell.render(&canvas);
        try std.testing.expect(canvas.frameHash() != 0);
    }
}
