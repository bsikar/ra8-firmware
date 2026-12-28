//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `sdhi` (kept external symbols only; pure-Zig implementation in `direct/sdhi.zig`).

const options = @import("ra8_hal_options");
const impl = @import("direct/sdhi.zig").WithNs(options.periph_ns_alias);
const sdhi = @import("internal/sdhi.zig");

export fn ra8_sdhi_init(instance: u8) u16 {
    return impl.ra8_sdhi_init(instance);
}

export fn ra8_sdhi_deinit(instance: u8) u16 {
    return impl.ra8_sdhi_deinit(instance);
}

export fn ra8_sdhi_send_command(instance: u8, cmd: u32, arg: u32, out_rsp_opt: ?[*]u32) u16 {
    return impl.ra8_sdhi_send_command(instance, cmd, arg, out_rsp_opt);
}

export fn ra8_sdhi_set_clock(instance: u8, divider: u32) u16 {
    return impl.ra8_sdhi_set_clock(instance, divider);
}

export fn ra8_sdhi_set_bus_width_4bit(instance: u8, rca: u16) u16 {
    return impl.ra8_sdhi_set_bus_width_4bit(instance, rca);
}

export fn ra8_sdhi_get_status(instance: u8, out_mask_opt: ?*u32) u16 {
    return impl.ra8_sdhi_get_status(instance, out_mask_opt);
}

export fn ra8_sdhi_read_block(instance: u8, lba: u32, buf_opt: ?[*]u8, block_count: u32) u16 {
    return impl.ra8_sdhi_read_block(instance, lba, buf_opt, block_count);
}

export fn ra8_sdhi_write_block(instance: u8, lba: u32, buf_opt: ?[*]const u8, block_count: u32) u16 {
    return impl.ra8_sdhi_write_block(instance, lba, buf_opt, block_count);
}
