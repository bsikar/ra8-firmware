//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_shell`: portable, freestanding, zero-heap Zig e-reader & audio player
//! UI shell library with trait-based service backends and deterministic canvas
//! rendering.

pub const font = @import("font.zig");
pub const canvas = @import("canvas.zig");
pub const input = @import("input.zig");
pub const services = @import("services.zig");
pub const status_bar = @import("status_bar.zig");
pub const router = @import("router.zig");
pub const screen_home = @import("screen_home.zig");
pub const screen_reader = @import("screen_reader.zig");
pub const screen_audio = @import("screen_audio.zig");
pub const screen_system = @import("screen_system.zig");
pub const shell = @import("shell.zig");
pub const mock = @import("mock.zig");

pub const AppShell = shell.AppShell;
pub const ShellConfig = shell.ShellConfig;
pub const Canvas = canvas.Canvas;
pub const StaticFramebuffer = canvas.StaticFramebuffer;
pub const Theme = canvas.Theme;
pub const ThemeMode = canvas.ThemeMode;
pub const ScreenId = router.ScreenId;
pub const InputEvent = input.InputEvent;
pub const Key = input.Key;
pub const TouchEvent = input.TouchEvent;
pub const TouchKind = input.TouchKind;
pub const ServiceBundle = services.ServiceBundle;
pub const MockPlatform = mock.MockPlatform;

// --- tests ---

test {
    _ = font;
    _ = canvas;
    _ = input;
    _ = services;
    _ = status_bar;
    _ = router;
    _ = screen_home;
    _ = screen_reader;
    _ = screen_audio;
    _ = screen_system;
    _ = shell;
    _ = mock;
}
