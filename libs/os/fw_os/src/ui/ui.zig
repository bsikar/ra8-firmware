//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_os.ui` -- reusable zero-heap E-Ink UI ergonomics & shell primitives.

const std = @import("std");

pub const theme = @import("theme.zig");
pub const modal = @import("modal.zig");
pub const keyboard = @import("keyboard.zig");
pub const shade = @import("shade.zig");
pub const list = @import("list.zig");
pub const grid = @import("grid.zig");

pub const ThemeMode = theme.ThemeMode;
pub const Theme = theme.Theme;
pub const TextMetrics = theme.TextMetrics;
pub const FontRenderer = theme.FontRenderer;

pub const ModalKind = modal.ModalKind;
pub const ModalResult = modal.ModalResult;
pub const ModalDialog = modal.ModalDialog;
pub const Toast = modal.Toast;
pub const ToastQueue = modal.ToastQueue;
pub const Notification = modal.Notification;
pub const NotificationTray = modal.NotificationTray;
pub const OverlayManager = modal.OverlayManager;

pub const KeyboardLayer = keyboard.KeyboardLayer;
pub const InputValidatorFn = keyboard.InputValidatorFn;
pub const KeyboardEvent = keyboard.KeyboardEvent;
pub const VirtualKeyboard = keyboard.VirtualKeyboard;

pub const ShadeSnapshot = shade.ShadeSnapshot;
pub const ShadeAction = shade.ShadeAction;
pub const QuickShade = shade.QuickShade;

pub const ListView = list.ListView;
pub const GridView = grid.GridView;

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(theme);
    std.testing.refAllDecls(modal);
    std.testing.refAllDecls(keyboard);
    std.testing.refAllDecls(shade);
    std.testing.refAllDecls(list);
    std.testing.refAllDecls(grid);
}
