//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified module graph root for the extended `.fwapp` v3 runtime surface:
//! - `api`: `fw_app_api_t` v1/v2 ABI, memory checks, sandbox, kernel, shims
//! - `appimg_pack`: host-side `.fwapp` v3 container packer
//! - `package_v3`: `.fwapp` v3 signed binary package format & verifier
//! - `syscall_abi`: versioned v1/v2/v3 syscall ABI & version-skew dispatcher
//! - `slot_installer`: atomic dual-slot (A/B) installer, USB MSC & HTTP framing
//! - `watchdog_supervisor`: watchdog-supervised lifecycle, crash reports & quarantine

pub const api = @import("app_api.zig");
pub const appimg_pack = @import("appimg_pack.zig");
pub const package_v3 = @import("package_v3.zig");
pub const syscall_abi = @import("syscall_abi.zig");
pub const slot_installer = @import("slot_installer.zig");
pub const watchdog_supervisor = @import("watchdog_supervisor.zig");
