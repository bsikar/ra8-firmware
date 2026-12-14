//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `libs/ra8_keyboard/inc/ra8_keyboard.h`. The layout and
//! typing logic lives in `internal/root.zig`; this file owns the exported
//! symbols, the pointer guards in their original order, the `ra8_err_t`
//! mapping, and the diagnostic lines the C emitted through
//! `RA8_CHECK_NULL_PTR`.
//!
//! Two contract details are preserved deliberately. `ra8_kbd_layout_init`
//! rejects `kb` before `frame`, and both before the zero-area frame, so the
//! host suite can tell a null argument from a bad rectangle. And the hit test
//! still calls `ra8_ui_rect_contains` as an external symbol rather than
//! reimplementing it, so the rectangle contract stays owned by `ra8_ui` and the
//! host suites keep substituting the real implementation at link time.

const std = @import("std");
const ra8_core = @import("ra8_core");
const ra8_ui = @import("ra8_ui_core");
const implementation = @import("internal/root.zig");

comptime {
    std.debug.assert(@sizeOf(Rect) == 16);
    std.debug.assert(@sizeOf(Key) == 20);
    std.debug.assert(@sizeOf(Layout) == 820);
    std.debug.assert(@offsetOf(Layout, "frame") == 804);
    std.debug.assert(@sizeOf(Text) == 66);
}

/// Rectangle in framebuffer pixels (`ra8_ui_rect_t`).
pub const Rect = implementation.Rect;
/// One key descriptor (`ra8_kbd_key_t`).
pub const Key = implementation.Key;
/// Key grid for the active layer (`ra8_kbd_layout_t`).
pub const Layout = implementation.Layout;
/// Caller-owned text state (`ra8_kbd_text_t`).
pub const Text = implementation.Text;
/// Active layer (`ra8_kbd_layer_t`).
pub const Layer = implementation.Layer;
/// Key behaviour (`ra8_kbd_key_kind_t`).
pub const KeyKind = implementation.KeyKind;
/// `ra8_kbd_hit` "no key" sentinel.
pub const no_hit = implementation.no_hit;

/// Subset of `ra8_err_t` this library returns.
pub const KeyboardError = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    null_ptr = 0x504,
};

/// Component tag on the library's log lines, matching the C's `s_tag`.
const tag: [*:0]const u8 = "KBD";

pub const RealSeams = struct {
    pub fn emitError(tag_text: [*:0]const u8, message: [*:0]const u8) void {
        ra8_core.log.emitError(tag_text, message);
    }
    pub fn rectContains(r: ?*const Rect, px: i32, py: i32) bool {
        const rect = r orelse return false;
        return (@as(*const ra8_ui.Rect, @ptrCast(rect))).contains(px, py);
    }
};

pub fn For(comptime Seams: type) type {
    return struct {
        fn containsSeam(r: ?*const Rect, px: i32, py: i32) callconv(.c) bool {
            return Seams.rectContains(r, px, py);
        }

        fn rejectNull(message: [*:0]const u8) u16 {
            Seams.emitError(tag, message);
            return @backingInt(KeyboardError.null_ptr);
        }

        pub fn layoutInit(kb: ?*Layout, frame: ?*const Rect) u16 {
            const layout = kb orelse return rejectNull("kb must not be nullptr");
            const rect = frame orelse return rejectNull("frame must not be nullptr");
            implementation.layoutInit(layout, rect) catch |fault| return switch (fault) {
                error.NoArea => @backingInt(KeyboardError.invalid_arg),
            };
            return @backingInt(KeyboardError.ok);
        }

        pub fn hit(kb: ?*const Layout, px: i32, py: i32) u8 {
            const layout = kb orelse return implementation.no_hit;
            return implementation.hit(layout, px, py, containsSeam);
        }

        pub fn keyGlyph(kb: ?*const Layout, key_idx: u8) c_char {
            const layout = kb orelse return 0;
            return @bitCast(implementation.glyphOf(layout, key_idx));
        }

        pub fn textInit(t: ?*Text) u16 {
            const text = t orelse return rejectNull("t must not be nullptr");
            implementation.textInit(text);
            return @backingInt(KeyboardError.ok);
        }

        pub fn apply(t: ?*Text, kb: ?*Layout, key_idx: u8) u16 {
            const text = t orelse return rejectNull("t must not be nullptr");
            const layout = kb orelse return rejectNull("kb must not be nullptr");
            implementation.applyKey(text, layout, key_idx);
            return @backingInt(KeyboardError.ok);
        }
    };
}
