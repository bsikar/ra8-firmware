//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Device Lifecycle Management (DLM).

const impl = @import("../internal/dlm.zig");
const unit = @import("../dlm.zig");

pub const DlmStatus = impl.DlmStatus;
pub const DlmHw = impl.DlmHw;
pub const DebugAuthRequest = impl.DebugAuthRequest;

pub const lifecycle_unknown = impl.lifecycle_unknown;
pub const lifecycle_oem_open = impl.lifecycle_oem_open;
pub const lifecycle_oem_auth = impl.lifecycle_oem_auth;
pub const lifecycle_oem_locked = impl.lifecycle_oem_locked;
pub const lifecycle_oem_default = impl.lifecycle_oem_default;

pub const al0_locked = impl.al0_locked;
pub const al1_auth = impl.al1_auth;
pub const al2_auth = impl.al2_auth;
pub const al_other = impl.al_other;

pub const isOptInEnabled = unit.ra8_dlm_is_opt_in_enabled;
pub const defaultHw = unit.ra8_dlm_default_hw;
pub const getStatusHw = unit.ra8_dlm_get_status_hw;
pub const getStatus = unit.ra8_dlm_get_status;
pub const lockdownDebugPortsHw = unit.ra8_dlm_lockdown_debug_ports_hw;
pub const lockdownDebugPorts = unit.ra8_dlm_lockdown_debug_ports;
pub const transitionRecoverableHw = unit.ra8_dlm_transition_recoverable_hw;
pub const transitionRecoverable = unit.ra8_dlm_transition_recoverable;
pub const isDebuggerAttachedHw = unit.ra8_dlm_is_debugger_attached_hw;
pub const isDebuggerAttached = unit.ra8_dlm_is_debugger_attached;
pub const authenticateDebugHw = unit.ra8_dlm_authenticate_debug_hw;
pub const authenticateDebug = unit.ra8_dlm_authenticate_debug;
