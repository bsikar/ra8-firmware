//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_keyboard`.

const core = @import("core");
const impl = core.For(core.RealSeams);

pub const Layout = core.Layout;
pub const Rect = core.Rect;
pub const Text = core.Text;
pub const KeyKind = core.KeyKind;
pub const KeyboardError = core.KeyboardError;

pub export fn ra8_kbd_layout_init(kb: ?*Layout, frame: ?*const Rect) callconv(.c) u16 {
    return impl.layoutInit(kb, frame);
}
pub export fn ra8_kbd_hit(kb: ?*const Layout, px: i32, py: i32) callconv(.c) u8 {
    return impl.hit(kb, px, py);
}
pub export fn ra8_kbd_key_glyph(kb: ?*const Layout, key_idx: u8) callconv(.c) c_char {
    return impl.keyGlyph(kb, key_idx);
}
pub export fn ra8_kbd_text_init(t: ?*Text) callconv(.c) u16 {
    return impl.textInit(t);
}
pub export fn ra8_kbd_apply(t: ?*Text, kb: ?*Layout, key_idx: u8) callconv(.c) u16 {
    return impl.apply(t, kb, key_idx);
}
