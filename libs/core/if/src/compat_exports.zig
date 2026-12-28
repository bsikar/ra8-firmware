//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility export table for `libs/core/if` symbols
//! still linked by external C-ABI callers (`tests/support/zig/*`, `examples/*`).
//! Scheduled for deletion in W5C once all callers use `@import("fw_if")`.

const api = @import("fw_if_api");
const fs = api.fs;
const core = api.err;
const Err = core.Err;
const path_policy = @import("ra8_path.zig");
const clock = api.clock;
const timer = api.timer;
const pwm = api.pwm;

// ra8_path

export fn ra8_path_sanitize_segment(raw: ?[*:0]const u8, out: ?[*]u8, cap: usize, out_verbatim: ?*u8) Err {
    return path_policy.ra8_path_sanitize_segment(raw, out, cap, out_verbatim);
}

export fn ra8_path_join_under(parent: ?[*:0]const u8, seg: ?[*:0]const u8, out: ?[*]u8, cap: usize) Err {
    return path_policy.ra8_path_join_under(parent, seg, out, cap);
}

export fn ra8_path_contained(parent: ?[*:0]const u8, candidate: ?[*:0]const u8, out_contained: ?*u8) Err {
    return path_policy.ra8_path_contained(parent, candidate, out_contained);
}

// fw_clock

export fn fw_clock_bind(clk: ?*clock.Clock, iface: ?*const clock.Iface, ctx: ?*anyopaque) Err {
    return clock.bind(clk, iface, ctx);
}

export fn fw_clock_rate_for(clk: ?*const clock.Clock, module: clock.Module, out_hz: ?*u32) Err {
    return clock.rateFor(clk, module, out_hz);
}

export fn fw_clock_require(clk: ?*const clock.Clock, module: clock.Module, min_hz: u32, out_hz: ?*u32) Err {
    return clock.require(clk, module, min_hz, out_hz);
}

export fn fw_clock_enable(clk: ?*const clock.Clock, module: clock.Module) Err {
    return clock.enable(clk, module);
}

export fn fw_clock_disable(clk: ?*const clock.Clock, module: clock.Module) Err {
    return clock.disable(clk, module);
}

export fn fw_clock_has_module(clk: ?*const clock.Clock, module: clock.Module, out_present: ?*bool) Err {
    return clock.hasModule(clk, module, out_present);
}

// fw_timer

export fn fw_timer_bind(tmr: ?*timer.Timer, iface: ?*const timer.Iface, ctx: ?*anyopaque) Err {
    return timer.bind(tmr, iface, ctx);
}

export fn fw_timer_get_caps(tmr: ?*const timer.Timer, out: ?*timer.Caps) Err {
    return timer.getCaps(tmr, out);
}

export fn fw_timer_open(tmr: ?*const timer.Timer, ch: timer.Ch, mode: u8, period: u32) Err {
    return timer.open(tmr, ch, mode, period);
}

export fn fw_timer_close(tmr: ?*const timer.Timer, ch: timer.Ch) Err {
    return timer.close(tmr, ch);
}

export fn fw_timer_start(tmr: ?*const timer.Timer, ch: timer.Ch) Err {
    return timer.start(tmr, ch);
}

export fn fw_timer_stop(tmr: ?*const timer.Timer, ch: timer.Ch) Err {
    return timer.stop(tmr, ch);
}

export fn fw_timer_set_period(tmr: ?*const timer.Timer, ch: timer.Ch, period: u32) Err {
    return timer.setPeriod(tmr, ch, period);
}

export fn fw_timer_read(tmr: ?*const timer.Timer, ch: timer.Ch, out_counts: ?*u32) Err {
    return timer.read(tmr, ch, out_counts);
}

export fn fw_timer_capture_read(tmr: ?*const timer.Timer, ch: timer.Ch, out_counts: ?*u32) Err {
    return timer.captureRead(tmr, ch, out_counts);
}

export fn fw_timer_take_wrap(tmr: ?*const timer.Timer, ch: timer.Ch, out_wrapped: ?*bool) Err {
    return timer.takeWrap(tmr, ch, out_wrapped);
}

// fw_pwm

export fn fw_pwm_bind(p: ?*pwm.Pwm, iface: ?*const pwm.Iface, ctx: ?*anyopaque) Err {
    return pwm.bind(p, iface, ctx);
}

export fn fw_pwm_get_caps(p: ?*const pwm.Pwm, out: ?*pwm.Caps) Err {
    return pwm.getCaps(p, out);
}

export fn fw_pwm_open(p: ?*const pwm.Pwm, ch: pwm.Ch, period: u32, pol: u8) Err {
    return pwm.open(p, ch, period, pol);
}

export fn fw_pwm_close(p: ?*const pwm.Pwm, ch: pwm.Ch) Err {
    return pwm.close(p, ch);
}

export fn fw_pwm_start(p: ?*const pwm.Pwm, ch: pwm.Ch) Err {
    return pwm.start(p, ch);
}

export fn fw_pwm_stop(p: ?*const pwm.Pwm, ch: pwm.Ch) Err {
    return pwm.stop(p, ch);
}

export fn fw_pwm_set_period(p: ?*const pwm.Pwm, ch: pwm.Ch, period: u32) Err {
    return pwm.setPeriod(p, ch, period);
}

export fn fw_pwm_set_duty(p: ?*const pwm.Pwm, ch: pwm.Ch, duty: u32) Err {
    return pwm.setDuty(p, ch, duty);
}

// fw_fs

export fn fw_fs_path_validate(caps: ?*const core.Caps, path: ?[*:0]const u8) Err {
    return fs.fw_fs_path_validate(caps, path);
}

export fn fw_fs_bind(
    out: ?*fs.Fs,
    namespace_iface: ?*const fs.NamespaceIface,
    stream_iface: ?*const fs.StreamIface,
    transaction_iface: ?*const fs.TransactionIface,
    ctx: ?*anyopaque,
    caps: ?*const core.Caps,
) Err {
    return fs.fw_fs_bind(out, namespace_iface, stream_iface, transaction_iface, ctx, caps);
}

export fn fw_fs_get_caps(handle: ?*const fs.Fs, out: ?*core.Caps) Err {
    return fs.fw_fs_get_caps(handle, out);
}

export fn fw_fs_stat(names: ?*const fs.Namespace, path: ?[*:0]const u8, out: ?*core.Stat) Err {
    return fs.fw_fs_stat(names, path, out);
}

export fn fw_fs_listdir(
    names: ?*const fs.Namespace,
    path: ?[*:0]const u8,
    max_entries: u32,
    cb: core.ListFn,
    cb_ctx: ?*anyopaque,
    out_count: ?*u32,
    out_truncated: ?*u8,
) Err {
    return fs.fw_fs_listdir(names, path, max_entries, cb, cb_ctx, out_count, out_truncated);
}

export fn fw_fs_mkdir(names: ?*const fs.Namespace, path: ?[*:0]const u8) Err {
    return fs.fw_fs_mkdir(names, path);
}

export fn fw_fs_unlink(names: ?*const fs.Namespace, path: ?[*:0]const u8) Err {
    return fs.fw_fs_unlink(names, path);
}

export fn fw_fs_rmdir(names: ?*const fs.Namespace, path: ?[*:0]const u8) Err {
    return fs.fw_fs_rmdir(names, path);
}

export fn fw_fs_rename(
    names: ?*const fs.Namespace,
    old_path: ?[*:0]const u8,
    new_path: ?[*:0]const u8,
    replace: u8,
) Err {
    return fs.fw_fs_rename(names, old_path, new_path, replace);
}

export fn fw_fs_space(names: ?*const fs.Namespace, out: ?*core.Space) Err {
    return fs.fw_fs_space(names, out);
}

export fn fw_fs_dir_open(
    names: ?*const fs.Namespace,
    path: ?[*:0]const u8,
    directory: ?*fs.Dir,
    state: ?*anyopaque,
    state_bytes: u32,
) Err {
    return fs.fw_fs_dir_open(names, path, directory, state, state_bytes);
}

export fn fw_fs_dir_next(
    directory: ?*fs.Dir,
    out: ?*core.DirentValue,
    out_entry: ?*u8,
) Err {
    return fs.fw_fs_dir_next(directory, out, out_entry);
}

export fn fw_fs_dir_close(directory: ?*fs.Dir) Err {
    return fs.fw_fs_dir_close(directory);
}

export fn fw_fs_open(
    streams: ?*const fs.StreamPort,
    path: ?[*:0]const u8,
    mode: u8,
    file: ?*fs.File,
    state: ?*anyopaque,
    state_bytes: u32,
) Err {
    return fs.fw_fs_open(streams, path, mode, file, state, state_bytes);
}

export fn fw_fs_read(
    file: ?*fs.File,
    dst: ?[*]u8,
    cap: u32,
    out_read: ?*u32,
) Err {
    return fs.fw_fs_read(file, dst, cap, out_read);
}

export fn fw_fs_write(
    file: ?*fs.File,
    src: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) Err {
    return fs.fw_fs_write(file, src, len, out_written);
}

export fn fw_fs_seek(file: ?*fs.File, absolute_offset: u64) Err {
    return fs.fw_fs_seek(file, absolute_offset);
}

export fn fw_fs_tell(file: ?*fs.File, out_offset: ?*u64) Err {
    return fs.fw_fs_tell(file, out_offset);
}

export fn fw_fs_file_size(file: ?*fs.File, out_size: ?*u64) Err {
    return fs.fw_fs_file_size(file, out_size);
}

export fn fw_fs_sync(file: ?*fs.File) Err {
    return fs.fw_fs_sync(file);
}

export fn fw_fs_close(file: ?*fs.File) Err {
    return fs.fw_fs_close(file);
}

export fn fw_fs_transaction_begin(
    transactions: ?*const fs.TransactionPort,
    path: ?[*:0]const u8,
    policy: u8,
    transaction: ?*fs.Transaction,
    state: ?*anyopaque,
    state_bytes: u32,
) Err {
    return fs.fw_fs_transaction_begin(transactions, path, policy, transaction, state, state_bytes);
}

export fn fw_fs_transaction_write(
    transaction: ?*fs.Transaction,
    src: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) Err {
    return fs.fw_fs_transaction_write(transaction, src, len, out_written);
}

export fn fw_fs_transaction_seek(transaction: ?*fs.Transaction, absolute_offset: u64) Err {
    return fs.fw_fs_transaction_seek(transaction, absolute_offset);
}

export fn fw_fs_transaction_validate(
    transaction: ?*fs.Transaction,
    validator: fs.ValidateFn,
    validator_ctx: ?*anyopaque,
) Err {
    return fs.fw_fs_transaction_validate(transaction, validator, validator_ctx);
}

export fn fw_fs_transaction_commit(transaction: ?*fs.Transaction, out_published: ?*u8) Err {
    return fs.fw_fs_transaction_commit(transaction, out_published);
}

export fn fw_fs_transaction_abort(transaction: ?*fs.Transaction) Err {
    return fs.fw_fs_transaction_abort(transaction);
}
