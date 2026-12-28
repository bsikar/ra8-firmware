//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `sdramc` forwarding to `direct/sdramc.zig`.

const impl = @import("direct/sdramc.zig");

export fn ra8_sdramc_init() u16 {
    return impl.ra8_sdramc_init();
}

export fn ra8_sdramc_deinit() u16 {
    return impl.ra8_sdramc_deinit();
}

export fn ra8_sdramc_set_refresh_interval(sdrfcr: u16) u16 {
    return impl.ra8_sdramc_set_refresh_interval(sdrfcr);
}

export fn ra8_sdramc_get_status(out_enabled: ?*u8) u16 {
    return impl.ra8_sdramc_get_status(out_enabled);
}

export fn ra8_sdramc_enter_stop() u16 {
    return impl.ra8_sdramc_enter_stop();
}

export fn ra8_sdramc_exit_stop() u16 {
    return impl.ra8_sdramc_exit_stop();
}

export fn ra8_sdramc_enter_self_refresh() u16 {
    return impl.ra8_sdramc_enter_self_refresh();
}

export fn ra8_sdramc_exit_self_refresh() u16 {
    return impl.ra8_sdramc_exit_self_refresh();
}
