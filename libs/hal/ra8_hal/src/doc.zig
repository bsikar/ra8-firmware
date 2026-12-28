//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `doc` forwarding to `direct/doc.zig`.

const impl = @import("direct/doc.zig");

export fn ra8_doc_init() u16 {
    return impl.ra8_doc_init();
}

export fn ra8_doc_add16(a: u16, b: u16, out_sum: ?*u16) u16 {
    return impl.ra8_doc_add16(a, b, out_sum);
}

export fn ra8_doc_sub16(a: u16, b: u16, out_diff: ?*u16) u16 {
    return impl.ra8_doc_sub16(a, b, out_diff);
}

export fn ra8_doc_set_window(lower: u16, upper: u16, polarity: u8) u16 {
    return impl.ra8_doc_set_window(lower, upper, polarity);
}

export fn ra8_doc_window_compare(value: u16, out_flag: ?*bool) u16 {
    return impl.ra8_doc_window_compare(value, out_flag);
}
