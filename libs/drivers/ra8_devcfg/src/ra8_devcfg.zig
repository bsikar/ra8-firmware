//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module root for `ra8_devcfg` (zero `export fn` / `extern fn` emissions).

pub const core = @import("internal/root.zig");
pub const constants = core;
pub const devcfg = @import("devcfg.zig");
pub const store_mram = @import("store_extra_mram.zig");

pub const Body = core.Body;
pub const Record = core.Record;
pub const FactoryToken = core.FactoryToken;
pub const flag_provisioned = core.flag_provisioned;
pub const flag_vcom_valid = core.flag_vcom_valid;
pub const flag_touch_valid = core.flag_touch_valid;
pub const RawErr = devcfg.RawErr;
pub const CfgError = devcfg.CfgError;
pub const ReadFn = devcfg.ReadFn;
pub const WriteFn = devcfg.WriteFn;
pub const Store = devcfg.Store;

pub const ra8_devcfg_load = devcfg.ra8_devcfg_load;
pub const ra8_devcfg_get_vcom_mv = devcfg.ra8_devcfg_get_vcom_mv;
pub const ra8_devcfg_get_body = devcfg.ra8_devcfg_get_body;
pub const ra8_devcfg_is_blank = devcfg.ra8_devcfg_is_blank;
pub const ra8_devcfg_commit = devcfg.ra8_devcfg_commit;
pub const ra8_devcfg_reset = devcfg.ra8_devcfg_reset;
pub const ra8_devcfg_get_provision_challenge = devcfg.ra8_devcfg_get_provision_challenge;
pub const ra8_devcfg_provision = devcfg.ra8_devcfg_provision;
pub const ra8_devcfg_build_token = devcfg.ra8_devcfg_build_token;
pub const ra8_devcfg_set_token_pubkey_for_test = devcfg.ra8_devcfg_set_token_pubkey_for_test;
pub const ra8_devcfg_set_challenge_for_test = devcfg.ra8_devcfg_set_challenge_for_test;
pub const ra8_devcfg_default_store = store_mram.ra8_devcfg_default_store;

pub const abi = struct {
    pub const ra8_devcfg_load = devcfg.ra8_devcfg_load;
    pub const ra8_devcfg_get_vcom_mv = devcfg.ra8_devcfg_get_vcom_mv;
    pub const ra8_devcfg_get_body = devcfg.ra8_devcfg_get_body;
    pub const ra8_devcfg_is_blank = devcfg.ra8_devcfg_is_blank;
    pub const ra8_devcfg_reset = devcfg.ra8_devcfg_reset;
    pub const ra8_devcfg_get_provision_challenge = devcfg.ra8_devcfg_get_provision_challenge;
    pub const ra8_devcfg_provision = devcfg.ra8_devcfg_provision;
    pub const ra8_devcfg_default_store = store_mram.ra8_devcfg_default_store;
    pub const ra8_devcfg_build_token = devcfg.ra8_devcfg_build_token;
    pub const ra8_devcfg_set_token_pubkey_for_test = devcfg.ra8_devcfg_set_token_pubkey_for_test;
};
