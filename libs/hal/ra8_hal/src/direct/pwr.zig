//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the power-management glue (internal/pwr.zig,
//! RA8FW-570). Built as its own object in libra8_hal.a (RA8FW-542).

const common = @import("../hal_common.zig");
const lpm = @import("../internal/lpm.zig");
const lpm_direct = @import("lpm.zig");
const pwr = @import("../internal/pwr.zig");

const tag = "PWR";
const block = pwr.Block{};

inline fn ra8_mstp_init() u16 {
    const target = @import("../mstp.zig").ra8_mstp_init;
    return common.coerceRet(u16, target());
}
const ra8_cgc_get_clock_hz = @import("cgc.zig").ra8_cgc_get_clock_hz;

/// `ra8_err_t ra8_pwr_init(void)`.
pub fn ra8_pwr_init() u16 {
    common.logInfo(tag, "ra8_pwr_init");
    const err = ra8_mstp_init();
    if (err != common.ok) {
        common.logErrorVal(tag, "mstp init failed", err);
        return err;
    }
    block.clearAll();
    return common.ok;
}

/// `ra8_err_t ra8_pwr_module_request(Ra8Mstp id)`.
pub fn ra8_pwr_module_request(id: u16) u16 {
    return common.ra8_mstp_enable(id);
}

/// `ra8_err_t ra8_pwr_module_release(Ra8Mstp id)`.
pub fn ra8_pwr_module_release(id: u16) u16 {
    return common.ra8_mstp_disable(id);
}

/// `ra8_err_t ra8_pwr_set_wake_source(ra8_pwr_wake_t source)`.
pub fn ra8_pwr_set_wake_source(source: u16) u16 {
    const w = pwr.Wake.decode(source) orelse {
        common.logErrorVal(tag, "set_wake: invalid source", source);
        return common.err_invalid_arg;
    };
    block.enable(w);
    return common.ok;
}

/// `ra8_err_t ra8_pwr_clear_wake_source(ra8_pwr_wake_t source)`.
pub fn ra8_pwr_clear_wake_source(source: u16) u16 {
    const w = pwr.Wake.decode(source) orelse {
        common.logErrorVal(tag, "clear_wake: invalid source", source);
        return common.err_invalid_arg;
    };
    block.disable(w);
    return common.ok;
}

/// `ra8_err_t ra8_pwr_wake_source_is_enabled(ra8_pwr_wake_t, bool*)`.
pub fn ra8_pwr_wake_source_is_enabled(source: u16, out_enabled: ?*bool) u16 {
    const out = out_enabled orelse {
        common.logError(tag, "wake_source_is_enabled: out_enabled");
        return common.err_null_ptr;
    };
    const w = pwr.Wake.decode(source) orelse return common.err_invalid_arg;
    out.* = block.isEnabled(w);
    return common.ok;
}

/// `void ra8_pwr_enter_sleep(void)`.
pub fn ra8_pwr_enter_sleep() void {
    pwr.waitForInterrupt();
}

/// `ra8_err_t ra8_pwr_enter_software_standby(void)`.
/// On RA8D2/RA8P1, Software Standby is entered via LPSCR.LPMD = 0x5 (PRCR.PRC1)
/// and SCB.SCR.SLEEPDEEP = 1 before DSB+WFI (HUM Ch 11.2.18/11.2.20), not
/// legacy SBYCR.SSBY (RA8FW-2455).
pub fn ra8_pwr_enter_software_standby() u16 {
    if (!block.anyArmed()) {
        common.logError(tag, "software_standby with no wake source armed");
        return common.err_invalid_state;
    }
    return lpm_direct.enterSleepMasked(lpm.software_standby);
}

/// `ra8_err_t ra8_pwr_get_clock_hz(ra8_clock_id_t id, uint32_t* out_hz)`.
pub fn ra8_pwr_get_clock_hz(id: u8, out_hz: ?*u32) u16 {
    return ra8_cgc_get_clock_hz(id, out_hz);
}
