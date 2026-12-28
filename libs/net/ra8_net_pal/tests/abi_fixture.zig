//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test fake for `ra8_net_pal.Hooks` (zero link-time exports).

const abi = @import("abi");

pub const EthHandler = abi.EthHandler;
const EthLink = abi.EthLink;

const link_not_ready: u16 = 0x010F;

var eth_init_result: u16 = 0;
var eth_deinit_result: u16 = 0;
var eth_init_calls: u32 = 0;
var eth_deinit_calls: u32 = 0;
var eth_attach_calls: u32 = 0;
var attached_handler: EthHandler = null;
var eth_link_result: u16 = 0;
var eth_link_up: u8 = 0;
var eth_link_calls: u32 = 0;
var log_error_calls: u32 = 0;
var log_info_calls: u32 = 0;
var log_error_val_calls: u32 = 0;
var log_last_error_message: [:0]const u8 = "";
var log_last_error_value: u32 = 0;

fn ethInit() u16 {
    eth_init_calls += 1;
    return eth_init_result;
}

fn ethDeinit() u16 {
    eth_deinit_calls += 1;
    return eth_deinit_result;
}

fn ethAttachHandler(handler: EthHandler, ctx: ?*anyopaque) void {
    _ = ctx;
    eth_attach_calls += 1;
    attached_handler = handler;
}

fn ethLinkStatus(out_status: *EthLink) u16 {
    eth_link_calls += 1;
    if (eth_link_result != 0) return eth_link_result;
    out_status.* = .{ .link_up = eth_link_up, .speed_mbps = 0, .full_duplex = 0, .bmsr = 0 };
    return 0;
}

fn logEmitError(tag: [:0]const u8, message: [:0]const u8) void {
    _ = tag;
    log_error_calls += 1;
    log_last_error_message = message;
}

fn logEmitInfo(tag: [:0]const u8, message: [:0]const u8) void {
    _ = tag;
    _ = message;
    log_info_calls += 1;
}

fn logEmitErrorVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    _ = tag;
    log_error_val_calls += 1;
    log_last_error_message = message;
    log_last_error_value = value;
}

pub fn hooks() abi.Hooks {
    return .{
        .eth_init = ethInit,
        .eth_deinit = ethDeinit,
        .eth_attach_handler = ethAttachHandler,
        .eth_link_status = ethLinkStatus,
        .log_error = logEmitError,
        .log_error_val = logEmitErrorVal,
        .log_info = logEmitInfo,
    };
}

pub fn reset() void {
    eth_init_result = 0;
    eth_deinit_result = 0;
    eth_init_calls = 0;
    eth_deinit_calls = 0;
    eth_attach_calls = 0;
    attached_handler = null;
    eth_link_result = link_not_ready;
    eth_link_up = 0;
    eth_link_calls = 0;
    log_error_calls = 0;
    log_info_calls = 0;
    log_error_val_calls = 0;
    log_last_error_message = "";
    log_last_error_value = 0;
}

pub fn setEthInitResult(result: u16) void {
    eth_init_result = result;
}

pub fn setEthDeinitResult(result: u16) void {
    eth_deinit_result = result;
}

pub fn setEthLinkResult(result: u16) void {
    eth_link_result = result;
}

pub fn setEthLinkUp(link_up: u8) void {
    eth_link_up = link_up;
}

pub fn ethInitCalls() u32 {
    return eth_init_calls;
}

pub fn ethDeinitCalls() u32 {
    return eth_deinit_calls;
}

pub fn ethAttachCalls() u32 {
    return eth_attach_calls;
}

pub fn ethLinkCalls() u32 {
    return eth_link_calls;
}

pub fn attachedHandler() EthHandler {
    return attached_handler;
}

pub fn logErrorCalls() u32 {
    return log_error_calls;
}

pub fn logInfoCalls() u32 {
    return log_info_calls;
}

pub fn logErrorValCalls() u32 {
    return log_error_val_calls;
}

pub fn logLastErrorMessage() []const u8 {
    return log_last_error_message;
}

pub fn logLastErrorValue() u32 {
    return log_last_error_value;
}
