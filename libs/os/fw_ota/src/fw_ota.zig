//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public pure-Zig module root for `fw_ota` (no C-ABI exports or weak symbols).

const ota = @import("ota.zig");
const impl = ota.internal;

pub const parse = ota.parse;
pub const internal = impl;
pub const RuntimeState = ota.RuntimeState;

pub const err = impl.err;
pub const state = impl.state;
pub const chunk_bytes = impl.chunk_bytes;
pub const manifest_max_bytes = impl.manifest_max_bytes;
pub const sha256_bytes = impl.sha256_bytes;
pub const signature_max_bytes = impl.signature_max_bytes;
pub const url_max_bytes = impl.url_max_bytes;
pub const version_str_bytes = impl.version_str_bytes;
pub const max_image_bytes = impl.max_image_bytes;

pub const ResetHook = impl.ResetHook;
pub const NetIface = impl.NetIface;
pub const CryptoIface = impl.CryptoIface;
pub const FlashIface = impl.FlashIface;
pub const Cfg = impl.Cfg;
pub const Manifest = impl.Manifest;
pub const Progress = impl.Progress;

pub const init = ota.init;
pub const deinit = ota.deinit;
pub const getState = ota.getState;
pub const checkForUpdate = ota.checkForUpdate;
pub const downloadToInactiveBank = ota.downloadToInactiveBank;
pub const verifySignature = ota.verifySignature;
pub const commitAndReboot = ota.commitAndReboot;
pub const runStep = ota.runStep;
pub const runFullUpdate = ota.runFullUpdate;
pub const setState = ota.setState;
pub const setResetHook = ota.setResetHook;
pub const setErrorLogHook = ota.setErrorLogHook;
pub const stateView = ota.stateView;
pub const stateMut = ota.stateMut;
pub const pipelineState = ota.pipelineState;
