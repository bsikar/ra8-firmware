//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `libs/fw_fmt`: exposes the streaming I/O
//! contract types and extern C ABI entry points without exporting symbols.

pub const c_abi = @import("c_abi");

pub const Ra8Err = c_abi.Ra8Err;
pub const PreadFn = c_abi.PreadFn;
pub const SourceValidateFn = c_abi.SourceValidateFn;
pub const SinkWriteFn = c_abi.SinkWriteFn;
pub const SpoolSealFn = c_abi.SpoolSealFn;
pub const TransactionCommitFn = c_abi.TransactionCommitFn;
pub const TransactionAbortFn = c_abi.TransactionAbortFn;

pub const Source = c_abi.Source;
pub const Sink = c_abi.Sink;
pub const Spool = c_abi.Spool;
pub const TransactionOps = c_abi.TransactionOps;
pub const Transaction = c_abi.Transaction;

pub const JofInfo = c_abi.JofInfo;
pub const JofInspectWorkspace = c_abi.JofInspectWorkspace;
pub const RabookInspectWorkspace = c_abi.RabookInspectWorkspace;
pub const JofConvertRequirements = c_abi.JofConvertRequirements;
pub const JofConvertWorkspace = c_abi.JofConvertWorkspace;
pub const JofVerifyRequirements = c_abi.JofVerifyRequirements;
pub const JofVerifyWorkspace = c_abi.JofVerifyWorkspace;

pub const abi = struct {
    pub extern fn fw_fmt_jof_inspect_stream(
        source: ?*const Source,
        verbose: bool,
        workspace: ?*const JofInspectWorkspace,
        report: ?*const Sink,
    ) callconv(.c) Ra8Err;
    pub extern fn fw_fmt_rabook_inspect_stream(
        source: ?*const Source,
        verbose: bool,
        workspace: ?*RabookInspectWorkspace,
        report: ?*const Sink,
    ) callconv(.c) Ra8Err;
    pub extern fn fw_fmt_jof_convert_requirements(
        source: ?*const Source,
        out: ?*JofConvertRequirements,
    ) callconv(.c) Ra8Err;
    pub extern fn fw_fmt_jof_convert_stream(
        source: ?*const Source,
        requirements: ?*const JofConvertRequirements,
        workspace: ?*const JofConvertWorkspace,
        transaction: ?*Transaction,
        report: ?*const Sink,
        output_name: ?[*:0]const u8,
    ) callconv(.c) Ra8Err;
    pub extern fn fw_fmt_jof_verify_requirements(
        source: ?*const Source,
        out: ?*JofVerifyRequirements,
    ) callconv(.c) Ra8Err;
    pub extern fn fw_fmt_jof_verify_stream(
        reference_source: ?*const Source,
        banded_source: ?*const Source,
        requirements: ?*const JofVerifyRequirements,
        workspace: ?*JofVerifyWorkspace,
        reference_spool: ?*Spool,
        banded_spool: ?*Spool,
        dump: ?*Transaction,
        dump_name: ?[*:0]const u8,
        report: ?*const Sink,
    ) callconv(.c) Ra8Err;
};
