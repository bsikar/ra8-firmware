//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `sci` (kept external symbols only; pure-Zig implementation in `direct/sci.zig`).

const impl = @import("direct/sci.zig");
const sci = @import("internal/sci.zig");
const sd = @import("internal/sci_dma_isr.zig");

export var ra8_sci_state: [sci.channel_count]sd.State = @splat(.{});

export fn ra8_sci_init(channel: u8, cfg: ?*const anyopaque) u16 {
    return impl.ra8_sci_init(channel, cfg);
}

export fn ra8_sci_putc_polling(channel: u8, byte: u8) u16 {
    return impl.ra8_sci_putc_polling(channel, byte);
}

export fn ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) u16 {
    return impl.ra8_sci_getc_polling(channel, out_byte);
}

export fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return impl.ra8_sci_write_polling(channel, data, len);
}

export fn ra8_sci_flush(channel: u8) u16 {
    return impl.ra8_sci_flush(channel);
}

export fn ra8_sci_write(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return impl.ra8_sci_write(channel, data, len);
}

export fn ra8_sci_read(channel: u8, buf: ?[*]u8, len: u32) u16 {
    return impl.ra8_sci_read(channel, buf, len);
}
