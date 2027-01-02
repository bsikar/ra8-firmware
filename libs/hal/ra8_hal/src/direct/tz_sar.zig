//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-bound Secure-only TrustZone SAR and `NVIC_ITNS0..3` bindings over
//! `internal/tz_sar.zig` (`RA8FW-2682`). Always accesses Secure `0x40xx_xxxx`
//! and `0xE000_E380` addresses via `common.SecureAbsMmio` with `DSB`/`ISB`
//! completion barriers.

const common = @import("../hal_common.zig");
pub const internal = @import("../internal/tz_sar.zig");
const impl = internal;

pub const Config = impl.Config;
pub const PsarBank = impl.PsarBank;
pub const PsarConfig = impl.PsarConfig;
pub const IcuSarConfig = impl.IcuSarConfig;
pub const SyscSarConfig = impl.SyscSarConfig;
pub const BusSarConfig = impl.BusSarConfig;
pub const MemSarConfig = impl.MemSarConfig;
pub const DmaElcSarConfig = impl.DmaElcSarConfig;
pub const PmsarEntry = impl.PmsarEntry;
pub const NvicItnsConfig = impl.NvicItnsConfig;
pub const default_boot_config = impl.default_boot_config;

/// Secure-only unshifted MMIO binder (never aliased to `0x50xx_xxxx`).
pub const DefaultHw = common.SecureAbsMmio;

fn mapErr(err: impl.Error) u16 {
    return switch (err) {
        error.InvalidPort, error.InvalidIrq => common.err_invalid_arg,
    };
}

/// Apply a SAR + `NVIC_ITNS0..3` configuration table on hardware with `DSB`/`ISB`.
pub fn apply(cfg: ?*const Config) u16 {
    const c = cfg orelse return common.err_null_ptr;
    impl.apply(DefaultHw{}, c) catch |e| return mapErr(e);
    common.dsb();
    common.isb();
    return common.ok;
}

/// Apply the canonical Secure-by-default boot SAR + `NVIC_ITNS0..3` baseline.
pub fn applyBootConfig() u16 {
    return apply(&default_boot_config);
}

/// OR Non-secure delegation bits into `R_PSCU.PSARB..PSARE`.
pub fn setPsarNs(bank: PsarBank, ns_mask: u32) u32 {
    const seen = impl.setPsarNs(DefaultHw{}, bank, ns_mask, true);
    common.dsb();
    common.isb();
    return seen;
}

/// Program `R_PMISC.PMSAR[port]` (`port` in `0..14`).
pub fn setPmsar(port: u8, ns_pin_mask: u16) u16 {
    impl.setPmsar(DefaultHw{}, port, ns_pin_mask, true) catch |e| return mapErr(e);
    common.dsb();
    common.isb();
    return common.ok;
}

/// Route an external IRQ (`0..127`) to Non-secure (`true`) or Secure (`false`) in `NVIC_ITNS0..3`.
pub fn setIrqTargetNs(irq: u16, non_secure: bool) u16 {
    impl.setIrqTargetNs(DefaultHw{}, irq, non_secure) catch |e| return mapErr(e);
    common.dsb();
    common.isb();
    return common.ok;
}

/// Read the current `NVIC_ITNS0..3` Non-secure routing bit for an external IRQ (`0..127`).
pub fn getIrqTargetNs(irq: u16) ?bool {
    return impl.getIrqTargetNs(DefaultHw{}, irq) catch null;
}
