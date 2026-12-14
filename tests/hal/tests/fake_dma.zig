// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-test DMA transfer fake bindings (`mocks/src/ra8_fake_dma.zig`).

pub fn forC(comptime C: type) type {
    return struct {
        pub extern fn ra8_fake_dma_memcpy(channel: u8) callconv(.c) C.ra8_err_t;
        pub extern fn ra8_fake_dma_complete(channel: u8) callconv(.c) C.ra8_err_t;
    };
}
