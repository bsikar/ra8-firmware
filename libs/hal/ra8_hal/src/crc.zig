//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for CRC. Module-stop control lives in mstp.zig.

const common = @import("hal_common.zig");
const crc = @import("internal/crc.zig");

const tag = "CRC";
const block = crc.Block{};
/// k_ra8_mstp_crc: MSTPCRC bit 1 (k_ra8_mstp_reg_c = 2).
const mstp_crc: u16 = (2 << 8) | 1;

export fn ra8_crc_init(poly: u8) u16 {
    const err = common.ra8_mstp_enable(mstp_crc);
    if (err != common.k_ra8_ok) {
        common.logError(tag, "crc_init: mstp enable");
        common.logErrorVal(tag, "Error", err);
        return err;
    }
    block.select(poly);
    block.snoopOff();
    common.logInfoVal(tag, "crc_init poly", poly);
    return common.k_ra8_ok;
}

export fn ra8_crc_reset() void {
    block.reset();
}

export fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) u16 {
    const bytes = data orelse {
        common.logError(tag, "data must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    const out = out_crc orelse {
        common.logError(tag, "out_crc must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    out.* = block.compute(bytes[0..len]);
    return common.k_ra8_ok;
}

export fn ra8_crc_deinit() u16 {
    block.clear();
    return common.ra8_mstp_disable(mstp_crc);
}

export fn ra8_crc_set_poly(poly: u8) u16 {
    block.select(poly);
    return common.k_ra8_ok;
}

export fn ra8_crc_get_status(out_poly: ?*u8) u16 {
    const out = out_poly orelse {
        common.logError(tag, "out_poly must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    out.* = block.crccr0();
    return common.k_ra8_ok;
}

export fn ra8_crc_enter_stop() u16 {
    block.stop();
    return common.ra8_mstp_disable(mstp_crc);
}

export fn ra8_crc_exit_stop() u16 {
    return common.ra8_mstp_enable(mstp_crc);
}
