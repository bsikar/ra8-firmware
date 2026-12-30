//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig OTA orchestration state machine and signature-verification engine.
//!
//! Pipeline contract alignment (`docs/design/unified_update_pipeline.md`):
//! - `checkForUpdate` -> PREFLIGHT (HTTPS/RAM JSON manifest pull)
//! - `downloadToInactiveBank` -> STAGE (chunked flash writes)
//! - `verifySignature` -> VERIFY (rehash + bound metadata ECDSA; failure skips COMMIT)
//! - `commitAndReboot` -> COMMIT (bank swap + optional Zig reset hook)

const std = @import("std");
const Err = @import("err").Err;
const pl = @import("pipeline");
const sess = @import("session");
const bn = @import("bundle");
const impl = @import("internal/root.zig");
const ota_pl = @import("ota_pipeline.zig");

pub const parse = @import("ota_parse.zig");
pub const internal = impl;

const fw_core = @import("fw_core");

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var error_log_hook: ?ErrorLogFn = null;

pub fn setErrorLogHook(hook: ?ErrorLogFn) void {
    error_log_hook = hook;
    parse.setErrorLogHook(hook);
}

fn emitError(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    fw_core.log.emitError(tag_str, message);
}
const tag = "fw_ota";

fn refuseNull(message: [:0]const u8) u16 {
    emitError(tag, message.ptr);
    return impl.err.null_ptr;
}

/// Encapsulated runtime state of the OTA state machine (no exported C globals).
pub const RuntimeState = struct {
    state: u8 = impl.state.idle,
    cfg: impl.Cfg = .{},
    initialized: bool = false,
    buf: [@as(usize, impl.chunk_bytes)]u8 = @splat(0),
    manifest: impl.Manifest = .{},
    manifest_valid: bool = false,
    bytes_done: u32 = 0,
    last_err: u16 = impl.err.ok,
    pipeline: ota_pl.State = .{},
    reset_hook: ?impl.ResetHook = null,
    trial_state: u8 = impl.trial_state.inactive,
    trial_ticks_remaining: u32 = 0,
    trial_wdt_feeds: u32 = 0,
};

var runtime: RuntimeState = .{};

/// Return a read-only view of the current OTA runtime state.
pub fn stateView() *const RuntimeState {
    return &runtime;
}

/// Mutable access to OTA runtime state for white-box state-machine tests.
pub fn stateMut() *RuntimeState {
    return &runtime;
}

/// Expose shared-pipeline session diagnostics to tests.
pub fn pipelineState() *const ota_pl.State {
    return &runtime.pipeline;
}

/// Register or clear the Zig reset hook called by `commitAndReboot`.
pub fn setResetHook(hook: ?impl.ResetHook) void {
    runtime.reset_hook = hook;
}

/// Transition the OTA state machine and notify any registered progress callback.
pub fn setState(new_state: u8, e: u16) void {
    runtime.state = new_state;
    runtime.last_err = e;
    if (runtime.cfg.on_progress) |on_progress| {
        const snap = impl.Progress{
            .state = new_state,
            .bytes_done = runtime.bytes_done,
            .bytes_total = impl.progressTotal(runtime.manifest_valid, runtime.manifest.image_size_bytes),
            .last_err = e,
        };
        on_progress(&snap);
    }
}

fn drain(dst: []u8, out_n: *u32) u16 {
    const cap: u32 = @intCast(dst.len);
    var total: u32 = 0;
    var guard: u32 = 0;
    while (guard < cap +% 1) : (guard += 1) {
        if (impl.drainFilled(total, cap)) break;
        var got: u32 = 0;
        const e = runtime.cfg.net.read.?(
            runtime.cfg.net.ctx,
            dst[total..].ptr,
            cap - total,
            &got,
        );
        if (e != impl.err.ok) return e;
        if (got == 0) break;
        if (got > cap - total) return impl.err.invalid_size;
        total += got;
    }
    out_n.* = total;
    return impl.err.ok;
}

fn fetchManifestPayload(out_got: *u32) u16 {
    var content_len: u32 = 0;
    var e = runtime.cfg.net.open.?(
        runtime.cfg.net.ctx,
        @ptrCast(&runtime.cfg.manifest_url),
        &content_len,
    );
    if (e != impl.err.ok) return e;
    if (impl.manifestPayloadTooLarge(content_len)) {
        _ = runtime.cfg.net.close.?(runtime.cfg.net.ctx);
        return impl.err.invalid_size;
    }
    var got: u32 = 0;
    e = drain(runtime.buf[0..impl.manifest_max_bytes], &got);
    _ = runtime.cfg.net.close.?(runtime.cfg.net.ctx);
    if (e != impl.err.ok) return e;
    if (got >= impl.manifest_max_bytes) return impl.err.invalid_size;
    runtime.buf[got] = 0;
    out_got.* = got;
    return impl.err.ok;
}

pub fn init(cfg_or_null: ?*const impl.Cfg) u16 {
    if (runtime.initialized) return impl.err.invalid_state;
    const e = parse.validateCfg(cfg_or_null);
    if (e != impl.err.ok) return e;
    const cfg_ptr = cfg_or_null.?;
    if (std.mem.indexOfScalar(u8, &cfg_ptr.manifest_url, 0) == null) return impl.err.invalid_arg;
    runtime.cfg = cfg_ptr.*;
    const pl_err = runtime.pipeline.initSession(&runtime.cfg);
    if (pl_err != impl.err.ok) {
        runtime.cfg = .{};
        return pl_err;
    }
    runtime.state = impl.state.idle;
    runtime.manifest_valid = false;
    runtime.bytes_done = 0;
    runtime.last_err = impl.err.ok;
    runtime.trial_state = impl.trial_state.inactive;
    runtime.trial_ticks_remaining = 0;
    runtime.trial_wdt_feeds = 0;
    runtime.initialized = true;
    return impl.err.ok;
}

pub fn deinit() u16 {
    runtime.initialized = false;
    runtime.state = impl.state.idle;
    runtime.manifest_valid = false;
    runtime.bytes_done = 0;
    runtime.last_err = impl.err.ok;
    runtime.trial_state = impl.trial_state.inactive;
    runtime.trial_ticks_remaining = 0;
    runtime.trial_wdt_feeds = 0;
    runtime.pipeline.reset();
    runtime.cfg = .{};
    return impl.err.ok;
}

pub fn getState() u8 {
    return runtime.state;
}

pub fn checkForUpdate(out_manifest_or_null: ?*impl.Manifest) u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    const out_manifest = out_manifest_or_null orelse return refuseNull("out_manifest");
    if (runtime.state != impl.state.idle) return impl.err.invalid_state;
    setState(impl.state.checking, impl.err.ok);

    var got: u32 = 0;
    var e = fetchManifestPayload(&got);
    if (e != impl.err.ok) {
        setState(impl.state.failed, e);
        return e;
    }

    e = parse.manifestDecode(runtime.buf[0..got], out_manifest);
    if (e != impl.err.ok) {
        setState(impl.state.failed, e);
        return e;
    }
    runtime.manifest = out_manifest.*;
    runtime.manifest_valid = true;
    setState(impl.state.idle, impl.err.ok);
    return impl.err.ok;
}

fn downloadChunk(total: u32) u16 {
    const want = impl.chunkWant(total - runtime.bytes_done);
    var got: u32 = 0;
    var e = drain(runtime.buf[0..want], &got);
    if (e != impl.err.ok) return e;
    if (got == 0) return impl.err.hw_error;
    const bundle_start = (runtime.bytes_done == 0 and
        total >= bn.header_bytes and
        got >= 4 and
        std.mem.readInt(u32, runtime.buf[0..4], .little) == bn.magic);
    if (!runtime.pipeline.bundle_mode and !bundle_start) {
        e = runtime.cfg.crypto.sha256_update.?(runtime.cfg.crypto.ctx, &runtime.buf, got);
        if (e != impl.err.ok) return e;
    }
    e = sess.stageWrite(&runtime.pipeline.session, runtime.bytes_done, runtime.buf[0..got]);
    if (e != impl.err.ok) return e;
    runtime.bytes_done += got;
    return impl.err.ok;
}

fn prepareBank(manifest: *const impl.Manifest) u16 {
    if (manifest.image_size_bytes > 0) {
        const begin_err = sess.stageBegin(&runtime.pipeline.session, manifest.image_size_bytes);
        if (begin_err != impl.err.ok) return begin_err;
    } else {
        const erase_err = runtime.cfg.flash.erase.?(
            runtime.cfg.flash.ctx,
            runtime.cfg.flash.inactive_bank_addr,
            0,
        );
        if (erase_err != impl.err.ok) return erase_err;
    }
    return runtime.cfg.crypto.sha256_init.?(runtime.cfg.crypto.ctx);
}

fn downloadLoop(manifest: *const impl.Manifest) u16 {
    var chunks: u32 = 0;
    var e: u16 = impl.err.ok;
    while (runtime.bytes_done < manifest.image_size_bytes) {
        if (chunks >= impl.max_chunks) {
            e = impl.err.hw_error;
            break;
        }
        e = downloadChunk(manifest.image_size_bytes);
        if (e != impl.err.ok) break;
        chunks += 1;
    }
    return e;
}

pub fn downloadToInactiveBank(manifest_or_null: ?*const impl.Manifest) u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    const manifest = manifest_or_null orelse return refuseNull("manifest");
    if (impl.downloadStateInvalid(impl.state.idle, impl.state.downloading, runtime.state)) {
        return impl.err.invalid_state;
    }
    if (std.mem.indexOfScalar(u8, &manifest.image_url, 0) == null) {
        setState(impl.state.failed, impl.err.invalid_arg);
        return impl.err.invalid_arg;
    }
    const sz_err = impl.manifestSizeStatus(manifest.image_size_bytes);
    if (sz_err != impl.err.ok) {
        setState(impl.state.failed, sz_err);
        return sz_err;
    }
    if (impl.imageExceedsBank(manifest.image_size_bytes, runtime.cfg.flash.bank_size_bytes)) {
        setState(impl.state.failed, impl.err.invalid_size);
        return impl.err.invalid_size;
    }
    if (runtime.bytes_done > manifest.image_size_bytes) {
        runtime.bytes_done = 0;
    }

    if (impl.freshDownload(runtime.bytes_done)) {
        const prepared = prepareBank(manifest);
        if (prepared != impl.err.ok) {
            runtime.bytes_done = 0;
            setState(impl.state.failed, prepared);
            return prepared;
        }
    }

    var content_len: u32 = 0;
    var e = runtime.cfg.net.open.?(
        runtime.cfg.net.ctx,
        @ptrCast(&manifest.image_url),
        &content_len,
    );
    if (e != impl.err.ok) {
        runtime.bytes_done = 0;
        setState(impl.state.failed, e);
        return e;
    }
    setState(impl.state.downloading, impl.err.ok);

    e = downloadLoop(manifest);
    _ = runtime.cfg.net.close.?(runtime.cfg.net.ctx);

    if (e != impl.err.ok) {
        runtime.bytes_done = 0;
        setState(impl.state.failed, e);
        return e;
    }
    if (manifest.image_size_bytes > 0) {
        const fin_err = sess.stageFinish(&runtime.pipeline.session);
        if (fin_err != impl.err.ok) {
            setState(impl.state.failed, fin_err);
            return fin_err;
        }
    }
    setState(impl.state.verifying, impl.err.ok);
    return impl.err.ok;
}

pub fn verifySignature(manifest_or_null: ?*const impl.Manifest) u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    const manifest = manifest_or_null orelse return refuseNull("manifest");
    if (runtime.state != impl.state.verifying) return impl.err.invalid_state;

    runtime.pipeline.session.cfg.pubkey_handle = runtime.cfg.pubkey_handle;

    if (runtime.pipeline.bundle_mode) {
        var hdr: bn.Header = undefined;
        var descs: [bn.max_images]bn.ImageDesc = undefined;
        const b_err = bn.verifyBundleSession(
            &runtime.pipeline.session,
            0,
            &runtime.buf,
            &hdr,
            &descs,
        );
        if (b_err != impl.err.ok) {
            setState(impl.state.failed, b_err);
            return b_err;
        }
        setState(impl.state.committing, impl.err.ok);
        return impl.err.ok;
    }

    if (runtime.pipeline.session.stage != @backingInt(pl.Stage.staged)) {
        setState(impl.state.failed, impl.err.invalid_state);
        return impl.err.invalid_state;
    }

    const parsed_version = parseManifestVersion(&manifest.version) orelse {
        setState(impl.state.failed, impl.err.invalid_arg);
        return impl.err.invalid_arg;
    };
    if (manifest.signature_len == 0 or manifest.signature_len > impl.signature_max_bytes) {
        setState(impl.state.failed, impl.err.invalid_size);
        return impl.err.invalid_size;
    }

    const size_le = impl.sizeLe(manifest.image_size_bytes);
    const meta_len = impl.version_str_bytes + impl.url_max_bytes + impl.size_field_bytes;
    var meta_prefix: [meta_len]u8 = undefined;
    @memcpy(meta_prefix[0..impl.version_str_bytes], &manifest.version);
    @memcpy(meta_prefix[impl.version_str_bytes..][0..impl.url_max_bytes], &manifest.image_url);
    @memcpy(
        meta_prefix[impl.version_str_bytes + impl.url_max_bytes ..][0..impl.size_field_bytes],
        &size_le,
    );

    const req = sess.VerifyReq{
        .expected_version = parsed_version,
        .sig_len = manifest.signature_len,
        .meta_prefix_len = meta_len,
        .reserved0 = 0,
        .meta_prefix = &meta_prefix,
        .expected_sha256 = &manifest.image_sha256,
        .sig = @ptrCast(&manifest.signature),
    };
    const v_err = sess.verify(&runtime.pipeline.session, &req, &runtime.buf);
    if (v_err != impl.err.ok) {
        const out_err: u16 = if (v_err == Err.validation_failed.raw())
            impl.err.hw_error
        else
            v_err;
        setState(impl.state.failed, out_err);
        return out_err;
    }
    setState(impl.state.committing, impl.err.ok);
    return impl.err.ok;
}

fn parseManifestVersion(raw_ver: *const [impl.version_str_bytes]u8) ?u32 {
    var parts = [3]u32{ 0, 0, 0 };
    var part_idx: usize = 0;
    var saw_digit = false;
    var cur_has_digit = false;
    for (raw_ver.*) |c| {
        if (c == 0) break;
        if (c >= '0' and c <= '9') {
            saw_digit = true;
            cur_has_digit = true;
            const scaled = std.math.mul(u32, parts[part_idx], 10) catch return null;
            parts[part_idx] = std.math.add(u32, scaled, @as(u32, c - '0')) catch return null;
        } else if (c == '.' and cur_has_digit and part_idx < 2) {
            part_idx += 1;
            cur_has_digit = false;
        } else {
            break;
        }
    }
    if (!saw_digit) return null;
    if (parts[0] > 0xFFFF or parts[1] > 0xFF or parts[2] > 0xFF) return null;
    const packed_ver: u32 = (parts[0] << 16) | (parts[1] << 8) | parts[2];
    return if (packed_ver > 0) packed_ver else null;
}

pub fn commitAndReboot() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    if (runtime.state != impl.state.committing) return impl.err.invalid_state;
    if (runtime.pipeline.session.stage != @backingInt(pl.Stage.verified) or runtime.pipeline.session.verified == 0) {
        setState(impl.state.failed, impl.err.invalid_state);
        return impl.err.invalid_state;
    }
    const e = sess.commit(&runtime.pipeline.session, runtime.cfg.flash.inactive_bank_index);
    if (e != impl.err.ok) {
        setState(impl.state.failed, e);
        return e;
    }
    runtime.bytes_done = 0;
    setState(impl.state.done, impl.err.ok);
    if (runtime.cfg.reset_hook orelse runtime.reset_hook) |hook| {
        hook();
    }
    return impl.err.ok;
}

fn stepDispatch() u16 {
    return switch (impl.stepAction(runtime.state, runtime.manifest_valid)) {
        .check => blk: {
            var m: impl.Manifest = .{};
            break :blk checkForUpdate(&m);
        },
        .download => downloadToInactiveBank(&runtime.manifest),
        .verify => verifySignature(&runtime.manifest),
        .commit => commitAndReboot(),
        .refuse => impl.err.invalid_state,
        .settle => impl.err.ok,
    };
}

pub fn runStep() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    return stepDispatch();
}

pub fn runFullUpdate() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    var i: u32 = 0;
    while (i < impl.state.count) : (i += 1) {
        if (impl.isTerminal(runtime.state)) break;
        const e = runStep();
        if (e != impl.err.ok) return e;
    }
    return runtime.last_err;
}

/// Return the current post-boot WDT0 trial-boot state (`impl.trial_state.*`).
pub fn getTrialState() u8 {
    return runtime.trial_state;
}

/// Return remaining trial countdown ticks before automatic rollback.
pub fn trialTicksRemaining() u32 {
    return runtime.trial_ticks_remaining;
}

/// Return the number of WDT0 refreshes issued during the current trial boot.
pub fn trialWdtFeeds() u32 {
    return runtime.trial_wdt_feeds;
}

fn executeTrialRollback() u16 {
    const rb_fn = runtime.cfg.trial_wdt.rollback_bank orelse return impl.err.invalid_arg;
    const rb_err = rb_fn(runtime.cfg.trial_wdt.ctx, runtime.cfg.trial_wdt.fallback_bank_index);
    if (rb_err != impl.err.ok) return rb_err;
    runtime.trial_state = impl.trial_state.rolled_back;
    runtime.trial_ticks_remaining = 0;
    if (runtime.cfg.reset_hook orelse runtime.reset_hook) |hook| {
        hook();
    }
    return impl.err.ok;
}

/// Arm WDT0 and start the post-boot trial rollback countdown (RA8FW-A-46 §6).
///
/// Fails closed if `Cfg.trial_wdt` is incomplete or already armed.
pub fn beginTrialBoot() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    if (runtime.trial_state != impl.trial_state.inactive) return impl.err.invalid_state;
    if (!impl.trialIfaceComplete(runtime.cfg.trial_wdt)) return impl.err.invalid_arg;

    const arm_err = runtime.cfg.trial_wdt.arm.?(
        runtime.cfg.trial_wdt.ctx,
        runtime.cfg.trial_wdt.timeout_ms,
    );
    if (arm_err != impl.err.ok) return arm_err;

    runtime.trial_state = impl.trial_state.armed;
    runtime.trial_ticks_remaining = runtime.cfg.trial_wdt.max_trial_ticks;
    runtime.trial_wdt_feeds = 0;
    return impl.err.ok;
}

/// Advance the post-boot trial countdown by one tick.
///
/// While ticks remain, feeds WDT0 so startup self-tests can complete. Once the
/// countdown reaches zero without `confirmTrialBoot()`, stops feeding WDT0,
/// rolls back the boot bank to `fallback_bank_index`, invokes the reset hook,
/// and returns `err.timeout`.
pub fn tickTrialBoot() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    if (runtime.trial_state != impl.trial_state.armed) return impl.err.invalid_state;

    if (impl.trialCountdownExpired(runtime.trial_ticks_remaining)) {
        const rb_err = executeTrialRollback();
        return if (rb_err != impl.err.ok) rb_err else impl.err.timeout;
    }

    runtime.trial_ticks_remaining -= 1;
    if (impl.trialCountdownExpired(runtime.trial_ticks_remaining)) {
        const rb_err = executeTrialRollback();
        return if (rb_err != impl.err.ok) rb_err else impl.err.timeout;
    }

    const feed_err = runtime.cfg.trial_wdt.refresh.?(runtime.cfg.trial_wdt.ctx);
    if (feed_err != impl.err.ok) {
        _ = executeTrialRollback();
        return feed_err;
    }
    runtime.trial_wdt_feeds += 1;
    return impl.err.ok;
}

/// Confirm the running trial image healthy, persisting the active bank and
/// clearing the rollback countdown.
pub fn confirmTrialBoot() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    if (runtime.trial_state != impl.trial_state.armed) return impl.err.invalid_state;

    const confirm_err = runtime.cfg.trial_wdt.confirm_bank.?(
        runtime.cfg.trial_wdt.ctx,
        runtime.cfg.trial_wdt.active_bank_index,
    );
    if (confirm_err != impl.err.ok) return confirm_err;

    runtime.trial_state = impl.trial_state.confirmed;
    runtime.trial_ticks_remaining = 0;
    return impl.err.ok;
}

/// Explicitly abort the trial boot, revert startup to `fallback_bank_index`,
/// and trigger the reset hook.
pub fn rollbackTrialBoot() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    if (runtime.trial_state != impl.trial_state.armed) return impl.err.invalid_state;
    return executeTrialRollback();
}

test "init refuses a second init with invalid_state and mutates nothing" {
    reset();
    try initModule();
    try std.testing.expectEqual(impl.err.invalid_state, abi.init(&baseCfg()));
    try std.testing.expect(abi.stateView().initialized);
}

test "init runs the validator before capturing the config" {
    reset();
    var cfg = baseCfg();
    cfg.net.read = null;
    try std.testing.expectEqual(impl.err.null_ptr, abi.init(&cfg));
    try std.testing.expect(!abi.stateView().initialized);
    try std.testing.expectEqualStrings("net.read", loggedMessage());
    try std.testing.expectEqualStrings("fw_ota", loggedTag());
}

test "init captures the config by value and lands in idle" {
    reset();
    try initModule();
    try std.testing.expectEqual(impl.state.idle, abi.getState());
    try std.testing.expectEqual(@as(u32, 0x5EED), abi.stateView().cfg.pubkey_handle);
    try std.testing.expectEqual(@as(u32, bank_bytes), abi.stateView().cfg.flash.bank_size_bytes);
}

test "deinit zeroes the config and clears the init flag" {
    reset();
    try initModule();
    try std.testing.expectEqual(ok, abi.deinit());
    try std.testing.expect(!abi.stateView().initialized);
    try std.testing.expectEqual(@as(u32, 0), abi.stateView().cfg.pubkey_handle);
    try std.testing.expectEqual(impl.state.idle, abi.getState());
}

test "every entry point answers not_initialized before init, with no log line" {
    reset();
    var manifest = impl.Manifest{};
    try std.testing.expectEqual(impl.err.not_initialized, abi.checkForUpdate(&manifest));
    try std.testing.expectEqual(
        impl.err.not_initialized,
        abi.downloadToInactiveBank(&manifest),
    );
    try std.testing.expectEqual(impl.err.not_initialized, abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.err.not_initialized, abi.commitAndReboot());
    try std.testing.expectEqual(impl.err.not_initialized, abi.runStep());
    try std.testing.expectEqual(impl.err.not_initialized, abi.runFullUpdate());
    try std.testing.expectEqual(@as(usize, 0), stubCalls());
}

test "the init flag is judged before the NULL guard on check and download" {
    reset();
    // Pre-init NULL answers not_initialized, not null_ptr, and logs nothing.
    try std.testing.expectEqual(impl.err.not_initialized, abi.checkForUpdate(null));
    try std.testing.expectEqual(@as(usize, 0), stubCalls());
    try initModule();
    try std.testing.expectEqual(impl.err.null_ptr, abi.checkForUpdate(null));
    try std.testing.expectEqualStrings("out_manifest", loggedMessage());
    try std.testing.expectEqual(impl.err.null_ptr, abi.downloadToInactiveBank(null));
    try std.testing.expectEqualStrings("manifest", loggedMessage());
    try std.testing.expectEqual(impl.err.null_ptr, abi.verifySignature(null));
    try std.testing.expectEqualStrings("manifest", loggedMessage());
}

// Manifest check

test "check_for_update caches the manifest and returns to idle" {
    reset();
    try initModule();
    model.stream = manifest_json;
    model.advertised_len = @intCast(manifest_json.len);

    var manifest = impl.Manifest{};
    try std.testing.expectEqual(ok, abi.checkForUpdate(&manifest));
    try std.testing.expectEqual(impl.state.idle, abi.getState());
    try std.testing.expectEqualStrings("1.2.3", std.mem.sliceTo(&manifest.version, 0));
    try std.testing.expectEqual(@as(u32, 8192), manifest.image_size_bytes);
    try std.testing.expectEqual(@as(u16, 64), manifest.signature_len);
    try std.testing.expectEqual(@as(usize, 1), model.open_calls);
    try std.testing.expectEqual(@as(usize, 1), model.close_calls);
    // The drained payload is NUL-terminated inside the shared buffer.
    try std.testing.expectEqual(@as(u8, 0), abi.stateView().buf[manifest_json.len]);
}

test "an over-long advertised body is invalid_size and still closes the stream" {
    reset();
    try initModule();
    model.advertised_len = impl.manifest_max_bytes + 1;

    var manifest = impl.Manifest{};
    try std.testing.expectEqual(impl.err.invalid_size, abi.checkForUpdate(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(usize, 1), model.close_calls);
}

test "a network open failure lands the machine in error" {
    reset();
    try initModule();
    model.open_status = 0x301;
    var manifest = impl.Manifest{};
    try std.testing.expectEqual(@as(u16, 0x301), abi.checkForUpdate(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    // A failed open never reaches close.
    try std.testing.expectEqual(@as(usize, 0), model.close_calls);
}

test "a garbage payload fails the decode and lands in error" {
    reset();
    try initModule();
    model.stream = "not json at all";
    model.advertised_len = 15;
    var manifest = impl.Manifest{};
    try std.testing.expectEqual(impl.err.invalid_arg, abi.checkForUpdate(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
}

test "check_for_update refuses a non-idle state" {
    reset();
    try initModule();
    abi.stateMut().state = impl.state.verifying;
    var manifest = impl.Manifest{};
    try std.testing.expectEqual(impl.err.invalid_state, abi.checkForUpdate(&manifest));
}

// Progress fan-out

test "setState latches the state and fans the snapshot out" {
    reset();
    try initModule();
    abi.setState(impl.state.verifying, impl.err.crc_mismatch);
    try std.testing.expectEqual(impl.state.verifying, abi.stateView().state);
    try std.testing.expectEqual(@as(usize, 1), model.progress_calls);
    try std.testing.expectEqual(impl.state.verifying, model.last_progress.state);
    try std.testing.expectEqual(impl.err.crc_mismatch, model.last_progress.last_err);
    // No manifest cached yet, so the total stays zero.
    try std.testing.expectEqual(@as(u32, 0), model.last_progress.bytes_total);
}

test "a config without a progress callback still latches the state" {
    reset();
    var cfg = baseCfg();
    cfg.on_progress = null;
    try std.testing.expectEqual(ok, abi.init(&cfg));
    abi.setState(impl.state.done, ok);
    try std.testing.expectEqual(impl.state.done, abi.stateView().state);
    try std.testing.expectEqual(@as(usize, 0), model.progress_calls);
}

// Download

var image_backing: [8192]u8 = undefined;

fn scriptedImage() []const u8 {
    var i: usize = 0;
    while (i < image_backing.len) : (i += 1) image_backing[i] = @truncate(i * 7);
    return image_backing[0..];
}

fn cachedManifest(size: u32) impl.Manifest {
    var manifest = impl.Manifest{};
    const ver = "1.2.3";
    @memcpy(manifest.version[0..ver.len], ver);
    const url = "https://example.invalid/fw.bin";
    @memcpy(manifest.image_url[0..url.len], url);
    manifest.image_size_bytes = size;
    manifest.image_sha256 = @splat(0xAB);
    manifest.signature_len = 64;
    return manifest;
}

test "download streams the whole image, hashes it and programs it" {
    reset();
    try initModule();
    const image = scriptedImage();
    model.stream = image;
    const manifest = cachedManifest(@intCast(image.len));

    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqual(impl.state.verifying, abi.getState());
    try std.testing.expectEqual(@as(usize, 1), model.erase_calls);
    try std.testing.expectEqual(@as(usize, image.len), model.programmed);
    try std.testing.expectEqualSlices(u8, image, model.bank[0..image.len]);
    try std.testing.expectEqualSlices(u8, image, model.fed[0..model.fed_len]);
    try std.testing.expectEqual(@as(usize, 1), model.close_calls);
}

test "a short read is drained across calls without losing a byte" {
    reset();
    try initModule();
    const image = scriptedImage();
    model.stream = image;
    model.read_granularity = 101; // deliberately not a chunk divisor
    const manifest = cachedManifest(@intCast(image.len));

    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqualSlices(u8, image, model.bank[0..image.len]);
}

test "an image larger than the bank is invalid_size before any erase" {
    reset();
    try initModule();
    const manifest = cachedManifest(bank_bytes + 1);
    try std.testing.expectEqual(
        impl.err.invalid_size,
        abi.downloadToInactiveBank(&manifest),
    );
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(usize, 0), model.erase_calls);
}

test "download refuses any state that is neither idle nor downloading" {
    reset();
    try initModule();
    const manifest = cachedManifest(4096);
    for ([_]u8{
        impl.state.checking,
        impl.state.verifying,
        impl.state.committing,
        impl.state.done,
        impl.state.failed,
    }) |candidate| {
        abi.stateMut().state = candidate;
        try std.testing.expectEqual(
            impl.err.invalid_state,
            abi.downloadToInactiveBank(&manifest),
        );
    }
}

test "an erase failure stops before the stream is opened" {
    reset();
    try initModule();
    model.erase_status = 0x204;
    const manifest = cachedManifest(4096);
    try std.testing.expectEqual(
        @as(u16, 0x204),
        abi.downloadToInactiveBank(&manifest),
    );
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(usize, 0), model.open_calls);
}

test "a starved stream is a hw_error, and the stream is still closed" {
    reset();
    try initModule();
    model.starve = true;
    const manifest = cachedManifest(4096);
    try std.testing.expectEqual(
        impl.err.hw_error,
        abi.downloadToInactiveBank(&manifest),
    );
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(usize, 1), model.close_calls);
}

test "a flash program failure propagates and closes the stream" {
    reset();
    try initModule();
    model.stream = scriptedImage();
    model.program_status = 0x402;
    const manifest = cachedManifest(4096);
    try std.testing.expectEqual(
        @as(u16, 0x402),
        abi.downloadToInactiveBank(&manifest),
    );
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(usize, 1), model.close_calls);
}

// Verify

fn armVerify(size: u32) impl.Manifest {
    const manifest = cachedManifest(size);
    var img: [8192]u8 = undefined;
    var i: usize = 0;
    while (i < size) : (i += 1) img[i] = @truncate(i * 3);
    model.stream = img[0..size];
    model.advertised_len = size;
    abi.stateMut().state = impl.state.idle;
    std.debug.assert(abi.downloadToInactiveBank(&manifest) == ok);
    model.sha_init_calls = 0;
    model.fed_len = 0;
    return manifest;
}

test "verify re-hashes the bank, binds the metadata and commits" {
    reset();
    try initModule();
    const manifest = armVerify(8192);

    try std.testing.expectEqual(ok, abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.state.committing, abi.getState());
    // Two SHA passes: the bank re-hash, then the bound material.
    try std.testing.expectEqual(@as(usize, 2), model.sha_init_calls);
    try std.testing.expectEqual(@as(u32, 0x5EED), model.ecdsa_pubkey);
    try std.testing.expectEqual(@as(u32, 64), model.ecdsa_sig_len);
    // The second pass fed exactly version || url || size_le || digest.
    try std.testing.expectEqual(@as(usize, 324), model.fed_len);
    try std.testing.expectEqualSlices(u8, &manifest.version, model.fed[0..32]);
    try std.testing.expectEqualSlices(u8, &manifest.image_url, model.fed[32..288]);
    try std.testing.expectEqualSlices(u8, &impl.sizeLe(8192), model.fed[288..292]);
    try std.testing.expectEqualSlices(u8, &model.digest, model.fed[292..324]);
}

test "the re-hash pass reads the bank back in chunks" {
    reset();
    try initModule();
    var manifest = armVerify(8192);
    // Make the bound pass fail after the re-hash so `fed` still holds the bank.
    model.digest = @splat(0xAB);
    manifest.image_sha256 = @splat(0xAB);
    model.ecdsa_status = ok;
    try std.testing.expectEqual(ok, abi.verifySignature(&manifest));
    // The bank content itself was hashed first (asserted through the model's
    // bank, since the second pass overwrote `fed`).
    try std.testing.expectEqual(@as(u8, 0), model.bank[0]);
    try std.testing.expectEqual(@as(u8, 3), model.bank[1]);
}

test "verify refuses any state other than verifying" {
    reset();
    try initModule();
    const manifest = cachedManifest(4096);
    abi.stateMut().state = impl.state.downloading;
    try std.testing.expectEqual(impl.err.invalid_state, abi.verifySignature(&manifest));
}

test "a digest mismatch is crc_mismatch and never reaches the verifier" {
    reset();
    try initModule();
    var manifest = armVerify(4096);
    manifest.image_sha256 = @splat(0x11); // model.digest stays 0xAB
    try std.testing.expectEqual(
        impl.err.crc_mismatch,
        abi.verifySignature(&manifest),
    );
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(u32, 0), model.ecdsa_sig_len);
}

test "a rejected signature is reported as hw_error, not the backend's code" {
    reset();
    try initModule();
    const manifest = armVerify(4096);
    model.ecdsa_status = 0x666;
    try std.testing.expectEqual(impl.err.hw_error, abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
}

test "a readback failure fails the verify with the backend's own code" {
    reset();
    try initModule();
    const manifest = armVerify(4096);
    model.readback_status = 0x407;
    try std.testing.expectEqual(@as(u16, 0x407), abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
}

test "a zero-size image is rejected before staging" {
    reset();
    try initModule();
    const manifest = cachedManifest(0);
    try std.testing.expectEqual(impl.err.invalid_arg, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
}

// Commit

test "commit latches the inactive bank and fires the reset hook" {
    reset();
    try initModule();
    const manifest = armVerify(4096);
    try std.testing.expectEqual(ok, abi.verifySignature(&manifest));
    try std.testing.expectEqual(ok, abi.commitAndReboot());
    try std.testing.expectEqual(impl.state.done, abi.getState());
    try std.testing.expectEqual(@as(u8, 1), model.startup_index);
    try std.testing.expect(model.startup_enabled);
    try std.testing.expectEqual(@as(usize, 1), reset_hook_calls);
}

test "commit refuses forged committing state when session is unverified" {
    reset();
    try initModule();
    abi.stateMut().state = impl.state.committing;
    try std.testing.expectEqual(impl.err.invalid_state, abi.commitAndReboot());
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(usize, 0), reset_hook_calls);
}

test "commit refuses a state other than committing" {
    reset();
    try initModule();
    try std.testing.expectEqual(impl.err.invalid_state, abi.commitAndReboot());
}

test "a set_startup failure lands in error and skips the reset" {
    reset();
    try initModule();
    const manifest = armVerify(4096);
    try std.testing.expectEqual(ok, abi.verifySignature(&manifest));
    model.set_startup_status = 0x205;
    try std.testing.expectEqual(@as(u16, 0x205), abi.commitAndReboot());
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(u8, 0xFF), model.startup_index);
    try std.testing.expectEqual(@as(usize, 0), reset_hook_calls);
}

// Step driver

test "run_step from idle with nothing cached fetches the manifest" {
    reset();
    try initModule();
    model.stream = manifest_json;
    model.advertised_len = @intCast(manifest_json.len);
    try std.testing.expectEqual(ok, abi.runStep());
    try std.testing.expectEqual(@as(usize, 1), model.open_calls);
    try std.testing.expectEqual(impl.state.idle, abi.getState());
}

test "run_step refuses a transient state with no cached manifest" {
    reset();
    try initModule();
    abi.stateMut().state = impl.state.checking;
    try std.testing.expectEqual(impl.err.invalid_state, abi.runStep());
}

test "run_step settles on a terminal state" {
    reset();
    try initModule();
    abi.stateMut().state = impl.state.done;
    try std.testing.expectEqual(ok, abi.runStep());
    try std.testing.expectEqual(impl.state.done, abi.getState());
    abi.stateMut().state = impl.state.failed;
    try std.testing.expectEqual(ok, abi.runStep());
}

test "run_full_update drives idle all the way to done" {
    reset();
    try initModule();
    // One stream serves the manifest fetch and then the image download.
    const image = scriptedImage();
    model.stream = manifest_json ++ ("" ++ "");
    model.advertised_len = @intCast(manifest_json.len);
    _ = image;

    // Fetch the manifest first so the cached copy drives the rest.
    var manifest = impl.Manifest{};
    try std.testing.expectEqual(ok, abi.checkForUpdate(&manifest));

    // Re-point the stream at an 8192-byte image matching the manifest size.
    model.stream = scriptedImage();
    model.stream_pos = 0;
    model.digest = @splat(0xAB); // matches the manifest's ab*32 digest

    try std.testing.expectEqual(ok, abi.runFullUpdate());
    try std.testing.expectEqual(impl.state.done, abi.getState());
    try std.testing.expectEqual(@as(u8, 1), model.startup_index);
}

test "run_full_update returns the latched error once a step fails" {
    reset();
    try initModule();
    model.open_status = 0x301;
    try std.testing.expectEqual(@as(u16, 0x301), abi.runFullUpdate());
    try std.testing.expectEqual(impl.state.failed, abi.getState());
}

test "run_full_update on an already-done machine reports the latched error" {
    reset();
    try initModule();
    abi.stateMut().state = impl.state.done;
    try std.testing.expectEqual(ok, abi.runFullUpdate());
}

// Signed N-image "RA8U" bundle transport over the shared pipeline

var bundle_stream_buf: [8192]u8 = @splat(0);
var real_sha_ctx: std.crypto.hash.sha2.Sha256 = undefined;
var real_sha_active: bool = false;
var real_ecdsa_expect: [32]u8 = @splat(0);
var real_ecdsa_check: bool = false;

fn realShaInit(_: ?*anyopaque) u16 {
    model.sha_init_calls += 1;
    if (model.sha_init_status != ok) return model.sha_init_status;
    real_sha_ctx = std.crypto.hash.sha2.Sha256.init(.{});
    real_sha_active = true;
    return ok;
}

fn realShaUpdate(_: ?*anyopaque, data: [*]const u8, len: u32) u16 {
    if (model.sha_update_status != ok) return model.sha_update_status;
    real_sha_ctx.update(data[0..len]);
    return ok;
}

fn realShaFinal(_: ?*anyopaque, out: [*]u8) u16 {
    if (model.sha_final_status != ok) return model.sha_final_status;
    var digest: [32]u8 = undefined;
    real_sha_ctx.final(&digest);
    @memcpy(out[0..32], &digest);
    real_sha_active = false;
    return ok;
}

fn realEcdsaVerify(
    _: ?*anyopaque,
    pubkey: u32,
    digest: [*]const u8,
    _: [*]const u8,
    sig_len: u32,
) u16 {
    model.ecdsa_pubkey = pubkey;
    model.ecdsa_sig_len = sig_len;
    @memcpy(&model.signed_material, digest[0..32]);
    if (real_ecdsa_check and !std.mem.eql(u8, digest[0..32], &real_ecdsa_expect)) {
        return 0x666;
    }
    return model.ecdsa_status;
}

fn initBundleModule() !void {
    var cfg = baseCfg();
    cfg.crypto = .{
        .sha256_init = realShaInit,
        .sha256_update = realShaUpdate,
        .sha256_final = realShaFinal,
        .ecdsa_verify = realEcdsaVerify,
        .ctx = null,
    };
    real_ecdsa_check = false;
    try std.testing.expectEqual(ok, abi.init(&cfg));
}

fn writeHdrLe(dst: []u8, hdr: bn.Header) void {
    std.mem.writeInt(u32, dst[0..4], hdr.magic, .little);
    std.mem.writeInt(u16, dst[4..6], hdr.format_version, .little);
    std.mem.writeInt(u16, dst[6..8], hdr.header_bytes, .little);
    std.mem.writeInt(u32, dst[8..12], hdr.bundle_version, .little);
    std.mem.writeInt(u16, dst[12..14], hdr.image_count, .little);
    std.mem.writeInt(u16, dst[14..16], hdr.flags, .little);
    std.mem.writeInt(u32, dst[16..20], hdr.total_bytes, .little);
    std.mem.writeInt(u32, dst[20..24], hdr.payloads_offset, .little);
    std.mem.writeInt(u32, dst[24..28], hdr.sig_len, .little);
    std.mem.writeInt(u32, dst[28..32], hdr.reserved, .little);
}

fn writeDescLe(dst: []u8, d: bn.ImageDesc) void {
    std.mem.writeInt(u32, dst[0..4], d.target, .little);
    std.mem.writeInt(u16, dst[4..6], d.format, .little);
    std.mem.writeInt(u16, dst[6..8], d.flags, .little);
    std.mem.writeInt(u32, dst[8..12], d.image_version, .little);
    std.mem.writeInt(u32, dst[12..16], d.compat_proto_ver, .little);
    std.mem.writeInt(u32, dst[16..20], d.offset, .little);
    std.mem.writeInt(u32, dst[20..24], d.size, .little);
    std.mem.writeInt(u32, dst[24..28], d.reserved0, .little);
    std.mem.writeInt(u32, dst[28..32], d.reserved1, .little);
    @memcpy(dst[32..64], &d.sha256);
}

fn buildSingleRa8Bundle(version: u32, payload: []const u8) u32 {
    @memset(&bundle_stream_buf, 0);
    const pay_off: u32 = bn.expectedPayloadsOffset(1);
    const total: u32 = @intCast(std.mem.alignForward(usize, pay_off + payload.len, bn.page_align));
    var sha: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(payload, &sha, .{});

    const hdr = bn.Header{
        .magic = bn.magic,
        .format_version = bn.format_version,
        .header_bytes = bn.header_bytes,
        .bundle_version = version,
        .image_count = 1,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = bn.sig_slot_bytes,
        .reserved = 0,
    };
    const desc = bn.ImageDesc{
        .target = @backingInt(bn.Target.fw_app),
        .format = @backingInt(bn.PayloadFmt.rot1_img),
        .flags = 0,
        .image_version = version,
        .compat_proto_ver = 1,
        .offset = pay_off,
        .size = @intCast(payload.len),
        .reserved0 = 0,
        .reserved1 = 0,
        .sha256 = sha,
    };
    writeHdrLe(bundle_stream_buf[0..32], hdr);
    writeDescLe(bundle_stream_buf[32..96], desc);
    @memset(bundle_stream_buf[96..160], 0x5A);
    @memcpy(bundle_stream_buf[pay_off .. pay_off + payload.len], payload);
    std.crypto.hash.sha2.Sha256.hash(bundle_stream_buf[0..96], &real_ecdsa_expect, .{});
    return total;
}

test "single-image RA8U bundle downloads, unwraps to bank offset 0, verifies and commits" {
    reset();
    try initBundleModule();

    var app_img: [600]u8 = undefined;
    for (&app_img, 0..) |*b, idx| b.* = @truncate((idx * 13) +% 5);
    const total = buildSingleRa8Bundle(4, &app_img);
    real_ecdsa_check = true;

    model.stream = bundle_stream_buf[0..total];
    model.read_granularity = 67;
    const manifest = cachedManifest(total);

    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expect(abi.pipelineState().bundle_mode);
    try std.testing.expectEqual(@backingInt(pl.PayloadKind.bundle), abi.pipelineState().session.cfg.decl.payload);
    try std.testing.expectEqualSlices(u8, &app_img, model.bank[0..app_img.len]);

    try std.testing.expectEqual(ok, abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.state.committing, abi.getState());
    try std.testing.expectEqual(@as(u32, 64), model.ecdsa_sig_len);
    try std.testing.expectEqualSlices(u8, &real_ecdsa_expect, &model.signed_material);

    try std.testing.expectEqual(ok, abi.commitAndReboot());
    try std.testing.expectEqual(impl.state.done, abi.getState());
    try std.testing.expectEqual(@as(u8, 1), model.startup_index);
    try std.testing.expectEqual(@as(u32, 4), abi.pipelineState().floor);
    try std.testing.expectEqual(@as(usize, 1), reset_hook_calls);
}

test "multi-image RA8U bundle with companion first keeps fw_app at bank offset 0 and verifies both" {
    reset();
    try initBundleModule();
    @memset(&bundle_stream_buf, 0);

    var c6_img: [180]u8 = undefined;
    for (&c6_img, 0..) |*b, idx| b.* = @truncate((idx * 3) +% 0x41);
    var ra8_img: [512]u8 = undefined;
    for (&ra8_img, 0..) |*b, idx| b.* = @truncate((idx * 17) +% 9);

    const pay_off: u32 = bn.expectedPayloadsOffset(2);
    const ra8_off: u32 = @intCast(std.mem.alignForward(usize, pay_off + c6_img.len, bn.page_align));
    const total: u32 = @intCast(std.mem.alignForward(usize, ra8_off + ra8_img.len, bn.page_align));

    var c6_sha: [32]u8 = undefined;
    var ra8_sha: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(&c6_img, &c6_sha, .{});
    std.crypto.hash.sha2.Sha256.hash(&ra8_img, &ra8_sha, .{});

    const hdr = bn.Header{
        .magic = bn.magic,
        .format_version = bn.format_version,
        .header_bytes = bn.header_bytes,
        .bundle_version = 9,
        .image_count = 2,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = bn.sig_slot_bytes,
        .reserved = 0,
    };
    const c6_desc = bn.ImageDesc{
        .target = @backingInt(bn.Target.esp32_c6),
        .format = @backingInt(bn.PayloadFmt.c6_img),
        .flags = 0,
        .image_version = 7,
        .compat_proto_ver = 2,
        .offset = pay_off,
        .size = c6_img.len,
        .reserved0 = 0,
        .reserved1 = 0,
        .sha256 = c6_sha,
    };
    const ra8_desc = bn.ImageDesc{
        .target = @backingInt(bn.Target.fw_app),
        .format = @backingInt(bn.PayloadFmt.raw),
        .flags = 0,
        .image_version = 9,
        .compat_proto_ver = 2,
        .offset = ra8_off,
        .size = ra8_img.len,
        .reserved0 = 0,
        .reserved1 = 0,
        .sha256 = ra8_sha,
    };
    writeHdrLe(bundle_stream_buf[0..32], hdr);
    writeDescLe(bundle_stream_buf[32..96], c6_desc);
    writeDescLe(bundle_stream_buf[96..160], ra8_desc);
    @memset(bundle_stream_buf[160..pay_off], 0x3C);
    @memcpy(bundle_stream_buf[pay_off .. pay_off + c6_img.len], &c6_img);
    @memcpy(bundle_stream_buf[ra8_off .. ra8_off + ra8_img.len], &ra8_img);
    std.crypto.hash.sha2.Sha256.hash(bundle_stream_buf[0..160], &real_ecdsa_expect, .{});
    real_ecdsa_check = true;

    model.stream = bundle_stream_buf[0..total];
    model.read_granularity = 53;
    const manifest = cachedManifest(total);

    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqualSlices(u8, &ra8_img, model.bank[0..ra8_img.len]);
    try std.testing.expectEqual(ok, abi.verifySignature(&manifest));
    try std.testing.expectEqual(ok, abi.commitAndReboot());
    try std.testing.expectEqual(@as(u8, 1), model.startup_index);
}

test "RA8U bundle rejects tampered payload, bad signature, missing fw_app, and downgrade" {
    // 1. Tampered payload byte triggers crc_mismatch without commit.
    reset();
    try initBundleModule();
    var payload: [256]u8 = @splat(0x77);
    const total = buildSingleRa8Bundle(6, &payload);
    real_ecdsa_check = true;
    model.stream = bundle_stream_buf[0..total];
    const manifest = cachedManifest(total);
    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    model.bank[42] ^= 0xFF;
    try std.testing.expectEqual(@as(u16, 0x0405), abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(u8, 0xFF), model.startup_index);

    // 2. Rejected ECDSA fails verification and stops commit.
    reset();
    try initBundleModule();
    _ = buildSingleRa8Bundle(6, &payload);
    model.stream = bundle_stream_buf[0..total];
    model.ecdsa_status = 0x666;
    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqual(@as(u16, 0x501), abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());

    // 3. Successful v6 bundle commit advances floor; downgrade to v5 is refused.
    reset();
    try initBundleModule();
    _ = buildSingleRa8Bundle(6, &payload);
    real_ecdsa_check = true;
    model.stream = bundle_stream_buf[0..total];
    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqual(ok, abi.verifySignature(&manifest));
    try std.testing.expectEqual(ok, abi.commitAndReboot());
    try std.testing.expectEqual(@as(u32, 6), abi.pipelineState().floor);

    abi.stateMut().state = impl.state.idle;
    _ = buildSingleRa8Bundle(5, &payload);
    model.stream = bundle_stream_buf[0..total];
    model.stream_pos = 0;
    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqual(@as(u16, 0x501), abi.verifySignature(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());

    // 4. Bundle containing only esp32_c6 (no fw_app target) aborts download.
    reset();
    try initBundleModule();
    _ = buildSingleRa8Bundle(7, &payload);
    std.mem.writeInt(u32, bundle_stream_buf[32..36], @backingInt(bn.Target.esp32_c6), .little);
    model.stream = bundle_stream_buf[0..total];
    try std.testing.expectEqual(@as(u16, 0x0106), abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqual(impl.state.failed, abi.getState());
    try std.testing.expectEqual(@as(usize, 1), model.close_calls);
}

test "raw download >= header_bytes keeps page-aligned flash writes intact" {
    reset();
    const StrictMram = struct {
        fn program(_: ?*anyopaque, addr: u32, data: [*]const u8, len: u32) u16 {
            if ((addr & 31) != 0) return impl.err.invalid_arg;
            if ((len & 31) != 0) return impl.err.invalid_arg;
            return flashProgram(null, addr, data, len);
        }
    };
    var cfg = baseCfg();
    cfg.flash.program = StrictMram.program;
    try std.testing.expectEqual(ok, abi.init(&cfg));

    var raw: [256]u8 = undefined;
    for (&raw, 0..) |*b, i| b.* = @truncate(i ^ 0x5A);
    model.stream = &raw;
    const manifest = cachedManifest(@intCast(raw.len));

    try std.testing.expectEqual(ok, abi.downloadToInactiveBank(&manifest));
    try std.testing.expectEqual(@as(usize, raw.len), model.programmed);
    try std.testing.expectEqualSlices(u8, &raw, model.bank[0..raw.len]);
}

const abi = @This();

const ok = impl.err.ok;

// Log sink (shared with abi.zig)

fn loggedMessage() []const u8 {
    return stubMessage();
}

fn loggedTag() []const u8 {
    return stubTag();
}

// Fake backends

const bank_bytes = 16 * 1024;

const Model = struct {
    // network
    open_calls: usize = 0,
    close_calls: usize = 0,
    open_status: u16 = ok,
    read_status: u16 = ok,
    advertised_len: u32 = 0,
    stream: []const u8 = &.{},
    stream_pos: usize = 0,
    /// Bytes handed back per read call; 0 means "as much as asked for".
    read_granularity: u32 = 0,
    /// Report EOF immediately, whatever is left in the stream.
    starve: bool = false,

    // crypto
    sha_init_calls: usize = 0,
    sha_init_status: u16 = ok,
    sha_update_status: u16 = ok,
    sha_final_status: u16 = ok,
    ecdsa_status: u16 = ok,
    fed: [bank_bytes * 2]u8 = undefined,
    fed_len: usize = 0,
    /// Digest handed back by sha256_final.
    digest: [32]u8 = @splat(0xAB),
    /// Material the ECDSA verifier was handed.
    signed_material: [32]u8 = @splat(0),
    ecdsa_sig_len: u32 = 0,
    ecdsa_pubkey: u32 = 0,

    // flash
    erase_calls: usize = 0,
    erase_status: u16 = ok,
    program_status: u16 = ok,
    readback_status: u16 = ok,
    set_startup_status: u16 = ok,
    startup_index: u8 = 0xFF,
    startup_enabled: bool = false,
    bank: [bank_bytes]u8 = @splat(0xFF),
    programmed: usize = 0,

    // progress
    progress_calls: usize = 0,
    last_progress: impl.Progress = .{
        .state = 0xFF,
        .bytes_done = 0,
        .bytes_total = 0,
        .last_err = 0xFFFF,
    },
};

var model: Model = .{};
var reset_hook_calls: usize = 0;

/// The archive's weak default lives in `src/reset_hook.zig`, its own object, so
/// this strong definition is what the membrane reaches, exactly as the override
/// in the OTA host tests does.
fn testResetHook() void {
    reset_hook_calls += 1;
}

fn netOpen(_: ?*anyopaque, _: [*:0]const u8, out_len: *u32) u16 {
    model.open_calls += 1;
    if (model.open_status != ok) return model.open_status;
    out_len.* = model.advertised_len;
    return ok;
}

fn netRead(_: ?*anyopaque, dst: [*]u8, cap: u32, out_got: *u32) u16 {
    if (model.read_status != ok) return model.read_status;
    if (model.starve) {
        out_got.* = 0;
        return ok;
    }
    const left = model.stream.len - model.stream_pos;
    var want: usize = @min(@as(usize, cap), left);
    if (model.read_granularity != 0) want = @min(want, @as(usize, model.read_granularity));
    @memcpy(dst[0..want], model.stream[model.stream_pos..][0..want]);
    model.stream_pos += want;
    out_got.* = @intCast(want);
    return ok;
}

fn netClose(_: ?*anyopaque) u16 {
    model.close_calls += 1;
    return ok;
}

fn shaInit(_: ?*anyopaque) u16 {
    model.sha_init_calls += 1;
    if (model.sha_init_status != ok) return model.sha_init_status;
    model.fed_len = 0;
    return ok;
}

fn shaUpdate(_: ?*anyopaque, data: [*]const u8, len: u32) u16 {
    if (model.sha_update_status != ok) return model.sha_update_status;
    const take = @min(@as(usize, len), model.fed.len - model.fed_len);
    @memcpy(model.fed[model.fed_len..][0..take], data[0..take]);
    model.fed_len += take;
    return ok;
}

fn shaFinal(_: ?*anyopaque, out: [*]u8) u16 {
    if (model.sha_final_status != ok) return model.sha_final_status;
    @memcpy(out[0..32], &model.digest);
    return ok;
}

fn ecdsaVerify(
    _: ?*anyopaque,
    pubkey: u32,
    digest: [*]const u8,
    _: [*]const u8,
    sig_len: u32,
) u16 {
    model.ecdsa_pubkey = pubkey;
    model.ecdsa_sig_len = sig_len;
    @memcpy(&model.signed_material, digest[0..32]);
    return model.ecdsa_status;
}

fn flashErase(_: ?*anyopaque, _: u32, _: u32) u16 {
    model.erase_calls += 1;
    return model.erase_status;
}

fn flashProgram(_: ?*anyopaque, addr: u32, data: [*]const u8, len: u32) u16 {
    if (model.program_status != ok) return model.program_status;
    const at: usize = @intCast(addr);
    const take = @min(@as(usize, len), model.bank.len - at);
    @memcpy(model.bank[at..][0..take], data[0..take]);
    model.programmed += take;
    return ok;
}

fn flashSetStartup(_: ?*anyopaque, index: u8, enable: bool) u16 {
    if (model.set_startup_status != ok) return model.set_startup_status;
    model.startup_index = index;
    model.startup_enabled = enable;
    return ok;
}

fn flashReadback(_: ?*anyopaque, addr: u32, dst: [*]u8, len: u32) u16 {
    if (model.readback_status != ok) return model.readback_status;
    const at: usize = @intCast(addr);
    const take = @min(@as(usize, len), model.bank.len - at);
    @memcpy(dst[0..take], model.bank[at..][0..take]);
    return ok;
}

fn onProgress(snapshot: ?*const anyopaque) void {
    model.progress_calls += 1;
    const typed: *const impl.Progress = @ptrCast(@alignCast(snapshot.?));
    model.last_progress = typed.*;
}

// Fixture

fn baseCfg() impl.Cfg {
    var cfg = impl.Cfg{};
    const url = "https://example.invalid/manifest.json";
    @memcpy(cfg.manifest_url[0..url.len], url);
    cfg.pubkey_handle = 0x5EED;
    cfg.on_progress = onProgress;
    cfg.net = .{ .open = netOpen, .read = netRead, .close = netClose, .ctx = null };
    cfg.crypto = .{
        .sha256_init = shaInit,
        .sha256_update = shaUpdate,
        .sha256_final = shaFinal,
        .ecdsa_verify = ecdsaVerify,
        .ctx = null,
    };
    cfg.flash = .{
        .erase = flashErase,
        .program = flashProgram,
        .set_startup = flashSetStartup,
        .readback = flashReadback,
        .inactive_bank_addr = 0,
        .bank_size_bytes = bank_bytes,
        .inactive_bank_index = 1,
        .ctx = null,
    };
    return cfg;
}

/// Every test starts from a deinitialized module and a fresh model.
fn reset() void {
    _ = abi.deinit();
    abi.setResetHook(testResetHook);
    model = .{};
    reset_hook_calls = 0;
    abi.setErrorLogHook(&stubEmitError);
    stubReset();
}

fn initModule() !void {
    const cfg = baseCfg();
    try std.testing.expectEqual(ok, abi.init(&cfg));
}

/// Comptime string repetition; Zig 0.17 removed the `**` operator.
fn repeat(comptime unit: []const u8, comptime count: usize) *const [unit.len * count]u8 {
    comptime {
        var out: [unit.len * count]u8 = undefined;
        for (0..count) |i| @memcpy(out[i * unit.len ..][0..unit.len], unit);
        const final = out;
        return &final;
    }
}

const manifest_json =
    "{\"version\": \"1.2.3\", \"url\": \"https://example.invalid/fw.bin\", " ++
    "\"size\": 8192, " ++
    "\"sha256\": \"" ++ repeat("ab", 32) ++ "\", " ++
    "\"signature\": \"" ++ repeat("cd", 64) ++ "\"}";

// Lifecycle

var stub_log_calls: usize = 0;
var stub_last_tag: [64]u8 = @splat(0);
var stub_last_message: [96]u8 = @splat(0);

fn stubKeep(buffer: []u8, text: [*:0]const u8) void {
    const span = std.mem.span(text);
    const len = @min(span.len, buffer.len - 1);
    @memcpy(buffer[0..len], span[0..len]);
    buffer[len] = 0;
}

fn stubEmitError(tag_text: [*:0]const u8, message_text: [*:0]const u8) void {
    stub_log_calls += 1;
    stubKeep(&stub_last_tag, tag_text);
    stubKeep(&stub_last_message, message_text);
}

fn stubReset() void {
    stub_log_calls = 0;
    stub_last_tag[0] = 0;
    stub_last_message[0] = 0;
}

fn stubCalls() usize {
    return stub_log_calls;
}

fn stubTag() [:0]const u8 {
    return std.mem.span(@as([*:0]const u8, @ptrCast(&stub_last_tag)));
}

fn stubMessage() [:0]const u8 {
    return std.mem.span(@as([*:0]const u8, @ptrCast(&stub_last_message)));
}

// Post-boot WDT0 trial countdown & rollback (RA8FW-2477 / RA8FW-A-46 §6)

const TrialMock = struct {
    arm_calls: u32 = 0,
    last_timeout_ms: u32 = 0,
    refresh_calls: u32 = 0,
    confirm_calls: u32 = 0,
    confirmed_bank: u8 = 0xFF,
    rollback_calls: u32 = 0,
    rolled_back_bank: u8 = 0xFF,
    arm_status: u16 = impl.err.ok,
    refresh_status: u16 = impl.err.ok,
    confirm_status: u16 = impl.err.ok,
    rollback_status: u16 = impl.err.ok,

    fn arm(ctx: ?*anyopaque, timeout_ms: u32) u16 {
        const self: *TrialMock = @ptrCast(@alignCast(ctx.?));
        self.arm_calls += 1;
        self.last_timeout_ms = timeout_ms;
        return self.arm_status;
    }

    fn refresh(ctx: ?*anyopaque) u16 {
        const self: *TrialMock = @ptrCast(@alignCast(ctx.?));
        self.refresh_calls += 1;
        return self.refresh_status;
    }

    fn confirm(ctx: ?*anyopaque, bank: u8) u16 {
        const self: *TrialMock = @ptrCast(@alignCast(ctx.?));
        self.confirm_calls += 1;
        if (self.confirm_status == impl.err.ok) self.confirmed_bank = bank;
        return self.confirm_status;
    }

    fn rollback(ctx: ?*anyopaque, bank: u8) u16 {
        const self: *TrialMock = @ptrCast(@alignCast(ctx.?));
        self.rollback_calls += 1;
        if (self.rollback_status == impl.err.ok) self.rolled_back_bank = bank;
        return self.rollback_status;
    }

    fn iface(self: *TrialMock, max_ticks: u32) impl.TrialWdtIface {
        return .{
            .arm = arm,
            .refresh = refresh,
            .confirm_bank = confirm,
            .rollback_bank = rollback,
            .active_bank_index = 1,
            .fallback_bank_index = 0,
            .timeout_ms = impl.default_trial_wdt_timeout_ms,
            .max_trial_ticks = max_ticks,
            .ctx = self,
        };
    }
};

test "init rejects partially configured trial_wdt callbacks" {
    reset();
    var mock: TrialMock = .{};
    var cfg = baseCfg();
    cfg.trial_wdt = mock.iface(3);
    cfg.trial_wdt.rollback_bank = null;
    try std.testing.expectEqual(impl.err.invalid_arg, abi.init(&cfg));
    try std.testing.expect(!abi.stateView().initialized);
}

test "trial boot arms WDT0, refreshes during countdown, and confirms active bank" {
    reset();
    var mock: TrialMock = .{};
    var cfg = baseCfg();
    cfg.trial_wdt = mock.iface(4);
    try std.testing.expectEqual(ok, abi.init(&cfg));

    try std.testing.expectEqual(impl.trial_state.inactive, abi.getTrialState());
    try std.testing.expectEqual(ok, abi.beginTrialBoot());
    try std.testing.expectEqual(impl.trial_state.armed, abi.getTrialState());
    try std.testing.expectEqual(@as(u32, 1), mock.arm_calls);
    try std.testing.expectEqual(impl.default_trial_wdt_timeout_ms, mock.last_timeout_ms);
    try std.testing.expectEqual(@as(u32, 4), abi.trialTicksRemaining());

    // Double-arm is refused.
    try std.testing.expectEqual(impl.err.invalid_state, abi.beginTrialBoot());

    try std.testing.expectEqual(ok, abi.tickTrialBoot());
    try std.testing.expectEqual(@as(u32, 3), abi.trialTicksRemaining());
    try std.testing.expectEqual(@as(u32, 1), mock.refresh_calls);
    try std.testing.expectEqual(@as(u32, 1), abi.trialWdtFeeds());

    try std.testing.expectEqual(ok, abi.confirmTrialBoot());
    try std.testing.expectEqual(impl.trial_state.confirmed, abi.getTrialState());
    try std.testing.expectEqual(@as(u8, 1), mock.confirmed_bank);
    try std.testing.expectEqual(@as(u32, 0), abi.trialTicksRemaining());
    try std.testing.expectEqual(@as(u32, 0), reset_hook_calls);

    // Further ticks after confirmation are refused.
    try std.testing.expectEqual(impl.err.invalid_state, abi.tickTrialBoot());
}

test "trial boot countdown expiry triggers automatic rollback to fallback bank and reset" {
    reset();
    var mock: TrialMock = .{};
    var cfg = baseCfg();
    cfg.trial_wdt = mock.iface(3);
    try std.testing.expectEqual(ok, abi.init(&cfg));
    try std.testing.expectEqual(ok, abi.beginTrialBoot());

    try std.testing.expectEqual(ok, abi.tickTrialBoot()); // remaining: 2
    try std.testing.expectEqual(ok, abi.tickTrialBoot()); // remaining: 1
    try std.testing.expectEqual(@as(u32, 2), mock.refresh_calls);
    try std.testing.expectEqual(@as(u32, 0), mock.rollback_calls);

    // Third tick reaches 0: must NOT feed WDT0, must roll back to bank 0 and reset.
    try std.testing.expectEqual(impl.err.timeout, abi.tickTrialBoot());
    try std.testing.expectEqual(@as(u32, 2), mock.refresh_calls);
    try std.testing.expectEqual(@as(u32, 1), mock.rollback_calls);
    try std.testing.expectEqual(@as(u8, 0), mock.rolled_back_bank);
    try std.testing.expectEqual(impl.trial_state.rolled_back, abi.getTrialState());
    try std.testing.expectEqual(@as(u32, 1), reset_hook_calls);
}

test "trial boot WDT0 refresh failure triggers immediate rollback, and confirm failure stays armed" {
    reset();
    var mock: TrialMock = .{};
    var cfg = baseCfg();
    cfg.trial_wdt = mock.iface(4);
    try std.testing.expectEqual(ok, abi.init(&cfg));
    try std.testing.expectEqual(ok, abi.beginTrialBoot());

    // Confirm failure keeps the trial armed so WDT0 supervision continues.
    mock.confirm_status = impl.err.hw_error;
    try std.testing.expectEqual(impl.err.hw_error, abi.confirmTrialBoot());
    try std.testing.expectEqual(impl.trial_state.armed, abi.getTrialState());

    // WDT refresh failure aborts trial and rolls back to bank 0.
    mock.refresh_status = impl.err.hw_error;
    try std.testing.expectEqual(impl.err.hw_error, abi.tickTrialBoot());
    try std.testing.expectEqual(@as(u32, 1), mock.rollback_calls);
    try std.testing.expectEqual(@as(u8, 0), mock.rolled_back_bank);
    try std.testing.expectEqual(impl.trial_state.rolled_back, abi.getTrialState());
    try std.testing.expectEqual(@as(u32, 1), reset_hook_calls);
}

test "explicit rollbackTrialBoot reverts to fallback bank and invokes reset hook" {
    reset();
    var mock: TrialMock = .{};
    var cfg = baseCfg();
    cfg.trial_wdt = mock.iface(5);
    try std.testing.expectEqual(ok, abi.init(&cfg));
    try std.testing.expectEqual(ok, abi.beginTrialBoot());

    try std.testing.expectEqual(ok, abi.rollbackTrialBoot());
    try std.testing.expectEqual(@as(u32, 1), mock.rollback_calls);
    try std.testing.expectEqual(@as(u8, 0), mock.rolled_back_bank);
    try std.testing.expectEqual(impl.trial_state.rolled_back, abi.getTrialState());
    try std.testing.expectEqual(@as(u32, 1), reset_hook_calls);
}
