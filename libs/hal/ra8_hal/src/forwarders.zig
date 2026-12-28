//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `forwarders` (kept external symbols only; pure-Zig implementation in `direct/forwarders.zig`).

const impl = @import("direct/forwarders.zig");

export fn ra8_ceu_capture_stop() u16 {
    return impl.ra8_ceu_capture_stop();
}

export fn ra8_flash_open(cfg: ?*const anyopaque) u16 {
    return impl.ra8_flash_open(cfg);
}

export fn ra8_flash_close() u16 {
    return impl.ra8_flash_close();
}

export fn ra8_ssie_set_fifo_threshold(channel: u8, tx_threshold: u8, rx_threshold: u8) u16 {
    return impl.ra8_ssie_set_fifo_threshold(channel, tx_threshold, rx_threshold);
}

export fn ra8_gpio_release(pin: u16) u16 {
    return impl.ra8_gpio_release(pin);
}
