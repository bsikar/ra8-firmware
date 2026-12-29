//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the backend-agnostic half of the display PAL:
//! `ra8_display_pal` (the dispatcher) and
//! `ra8_display_pal_policy` (the page-turn refresh cadence). The
//! decision logic lives in `internal/root.zig`; this file owns the exported
//! symbols, the module-static handle, the argument guards in their original
//! order and the `ra8_err` mapping.
//!
//! The panel is a caller-supplied seam: every operation dispatches through the
//! `display_backend_iface` rows a backend exported by address, so this
//! translation unit names no controller and links against no driver, exactly
//! as the C did. The GLCDC/LCD backend is Zig in the same archive and is
//! reached through `lcd_backend` below; the IT8951 e-ink backend is pure Zig on
//! this branch. Both bind here at run time through `Cfg.iface`.

const std = @import("std");
const builtin = @import("builtin");
const implementation = @import("internal/root.zig");

/// Half-open rectangle in framebuffer coordinates.
pub const Rect = implementation.Rect;
/// Backend capabilities.
pub const Caps = implementation.Caps;
/// Framebuffer descriptor.
pub const Fb = implementation.Fb;
/// Display refresh policy state.
pub const Policy = implementation.Policy;
/// Display refresh policy decision.
pub const Decision = implementation.Decision;

/// Log tag on the dispatcher's lines, matching the C's `s_tag`.
const tag = "ra8_display_pal";
/// Log tag on the policy's lines. It is deliberately a DIFFERENT tag from the
/// dispatcher's, exactly as the two C translation units had.
const tag_policy = "disp_policy";

const log = @import("fw_core").log;
const ra8_log_emit_error = log.emitError;
const ra8_log_emit_info = log.emitInfo;

/// Log a rejected pointer the way `RA8_CHECK_NULL_PTR` did, then answer
/// `null_ptr`.
fn nullPtr(which_tag: [:0]const u8, message: [:0]const u8) u16 {
    ra8_log_emit_error(which_tag.ptr, message.ptr);
    return implementation.err_null_ptr;
}

/// `struct display_backend_iface`, the vtable every backend fills in. Every
/// row is optional here because the C struct holds plain function pointers a
/// caller may leave null, and `display_init` rejects a missing `init`.
pub const BackendIface = extern struct {
    init: ?*const fn (cfg: ?*const Config, out_ctx: ?*?*anyopaque) u16 = null,
    get_caps: ?*const fn (ctx: ?*const anyopaque, out: ?*Caps) u16 = null,
    get_framebuffer: ?*const fn (ctx: ?*anyopaque, out: ?*Fb) u16 = null,
    flush: ?*const fn (ctx: ?*anyopaque, rect: Rect, hint: u8) u16 = null,
    clear: ?*const fn (ctx: ?*anyopaque, color: u32) u16 = null,
    deinit: ?*const fn (ctx: ?*anyopaque) u16 = null,
};

/// Descriptor a caller hands `display_init`.
pub const Config = extern struct {
    iface: ?*const BackendIface = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
    panel_timing: ?*const anyopaque = null,
};

/// `struct display_handle`, the concrete definition behind the opaque handle
/// applications see. One module-static instance, one display per board.
pub const Handle = extern struct {
    iface: ?*const BackendIface = null,
    ctx: ?*anyopaque = null,
};

comptime {
    // Keep every public value type tied directly to the C declarations at the
    // exported API, as well as the backend/config/handle structs below.
    std.debug.assert(@sizeOf(Rect) == 8);
    std.debug.assert(@offsetOf(Rect, "w") == 4);
    std.debug.assert(@sizeOf(Caps) == 20);
    std.debug.assert(@offsetOf(Caps, "stride_bytes") == 8);
    std.debug.assert(@offsetOf(Fb, "width_px") == @sizeOf(usize));
    std.debug.assert(@sizeOf(Policy) == 6);
    std.debug.assert(@offsetOf(Policy, "clean_every") == 2);
    std.debug.assert(@offsetOf(Decision, "full_update") == 1);
    std.debug.assert(@sizeOf(Handle) == @sizeOf(usize) * 2);
    std.debug.assert(@offsetOf(Handle, "ctx") == @sizeOf(usize));
    std.debug.assert(@offsetOf(Config, "framebuffer") == @sizeOf(usize));
    std.debug.assert(@offsetOf(Config, "framebuffer_bytes") == @sizeOf(usize) * 2);
    std.debug.assert(@sizeOf(BackendIface) == @sizeOf(usize) * 6);
}

/// The single PAL handle, and the flag that says whether it is live.
var s_handle: Handle = .{};
var s_initialized: bool = false;

/// `internal_validate_handle`: NULL, then the init flag, then identity against
/// the one live handle. No log line on any arm, exactly as the C.
fn validateHandle(d: ?*const Handle) u16 {
    if (d == null) return implementation.err_null_ptr;
    if (!s_initialized) return implementation.err_invalid_arg;
    if (d != @as(?*const Handle, &s_handle)) return implementation.err_invalid_arg;
    return implementation.err_ok;
}

pub fn display_init(cfg: ?*const Config, out_handle: ?*?*Handle) u16 {
    const config = cfg orelse return nullPtr(tag, "cfg must not be nullptr");
    const out = out_handle orelse return nullPtr(tag, "out_handle must not be nullptr");
    const iface = config.iface orelse return nullPtr(tag, "cfg->iface must not be nullptr");
    const init_fn = iface.init orelse return nullPtr(tag, "iface->init must not be nullptr");
    if (iface.get_caps == null) return nullPtr(tag, "iface->get_caps must not be nullptr");
    if (iface.get_framebuffer == null) return nullPtr(tag, "iface->get_framebuffer must not be nullptr");
    if (iface.flush == null) return nullPtr(tag, "iface->flush must not be nullptr");
    if (iface.clear == null) return nullPtr(tag, "iface->clear must not be nullptr");
    if (iface.deinit == null) return nullPtr(tag, "iface->deinit must not be nullptr");

    if (s_initialized) {
        ra8_log_emit_error(tag, "display_init: PAL already initialised");
        return implementation.err_busy;
    }

    var backend_ctx: ?*anyopaque = null;
    const err = init_fn(config, &backend_ctx);
    if (err != implementation.err_ok) {
        return err;
    }

    s_handle.iface = iface;
    s_handle.ctx = backend_ctx;
    s_initialized = true;
    out.* = &s_handle;
    ra8_log_emit_info(tag, "display_init: backend bound");
    return implementation.err_ok;
}

pub fn display_get_caps(d: ?*const Handle, out: ?*Caps) u16 {
    const v = validateHandle(d);
    if (v != implementation.err_ok) return v;
    const destination = out orelse return nullPtr(tag, "out must not be nullptr");
    const iface = s_handle.iface orelse return implementation.err_null_ptr;
    const fn_ptr = iface.get_caps orelse return implementation.err_null_ptr;
    return fn_ptr(s_handle.ctx, destination);
}

pub fn display_get_framebuffer(d: ?*const Handle, out: ?*Fb) u16 {
    const v = validateHandle(d);
    if (v != implementation.err_ok) return v;
    const destination = out orelse return nullPtr(tag, "out must not be nullptr");
    const iface = s_handle.iface orelse return implementation.err_null_ptr;
    const fn_ptr = iface.get_framebuffer orelse return implementation.err_null_ptr;
    return fn_ptr(s_handle.ctx, destination);
}

pub fn display_flush(d: ?*const Handle, rect: Rect, hint: u8) u16 {
    const v = validateHandle(d);
    if (v != implementation.err_ok) return v;
    const iface = s_handle.iface orelse return implementation.err_null_ptr;
    const fn_ptr = iface.flush orelse return implementation.err_null_ptr;
    return fn_ptr(s_handle.ctx, rect, hint);
}

pub fn display_clear(d: ?*const Handle, color: u32) u16 {
    const v = validateHandle(d);
    if (v != implementation.err_ok) return v;
    const iface = s_handle.iface orelse return implementation.err_null_ptr;
    const fn_ptr = iface.clear orelse return implementation.err_null_ptr;
    return fn_ptr(s_handle.ctx, color);
}

pub fn display_deinit(d: ?*const Handle) u16 {
    const v = validateHandle(d);
    if (v != implementation.err_ok) return v;
    const err = if (s_handle.iface) |iface| if (iface.deinit) |fn_ptr| fn_ptr(s_handle.ctx) else implementation.err_null_ptr else implementation.err_null_ptr;
    // Always drop the handle on deinit so a follow-up init can run, even if
    // the backend reported a tear-down error. The deinit error is still
    // returned to the caller.
    s_handle.iface = null;
    s_handle.ctx = null;
    s_initialized = false;
    return err;
}

pub fn display_full_rect(d: ?*const Handle) Rect {
    if (validateHandle(d) != implementation.err_ok) return Rect.empty;
    var caps: Caps = .{};
    const iface = s_handle.iface orelse return Rect.empty;
    const fn_ptr = iface.get_caps orelse return Rect.empty;
    if (fn_ptr(s_handle.ctx, &caps) != implementation.err_ok) return Rect.empty;
    return implementation.rectFromCaps(caps);
}

pub fn display_policy_init(p: ?*Policy, kind: u8, clean_every: u16) u16 {
    const policy = p orelse return nullPtr(tag_policy, "init: null policy");
    if (!implementation.policyKindInRange(kind)) {
        ra8_log_emit_error(tag_policy, "init: kind out of range");
        return implementation.err_invalid_arg;
    }
    policy.kind = kind;
    policy.clean_every = implementation.clampCleanEvery(clean_every);
    policy.turns_since_clean = 0;
    return implementation.err_ok;
}

pub fn display_policy_decide(p: ?*Policy, event: u8, out: ?*Decision) u16 {
    const policy = p orelse return nullPtr(tag_policy, "decide: null policy");
    const destination = out orelse return nullPtr(tag_policy, "decide: null out");
    if (!implementation.turnEventInRange(event)) {
        ra8_log_emit_error(tag_policy, "decide: event out of range");
        return implementation.err_invalid_arg;
    }
    destination.* = implementation.decide(policy, event);
    return implementation.err_ok;
}

pub fn display_policy_full_rect(w: u16, h: u16, out: ?*Rect) u16 {
    const destination = out orelse return nullPtr(tag_policy, "full_rect: null out");
    if (!implementation.fullRectDimensionsValid(w, h)) {
        ra8_log_emit_error(tag_policy, "full_rect: zero dimension");
        return implementation.err_invalid_arg;
    }
    destination.* = .{ .x = 0, .y = 0, .w = w, .h = h };
    return implementation.err_ok;
}

/// The GLCDC/LCD backend, imported so its vtable and typed bind land in the
/// same archive as the dispatcher. Nothing here calls into it: a caller still
/// binds it by address through `Cfg.iface`.
pub const lcd_backend = @import("ra8_display_pal_lcd.zig");
pub const eink_backend = @import("ra8_display_pal_eink.zig");

comptime {
    // The two declarations above are not enough on their own. Zig analyses
    // lazily, and nothing in this file or in any caller references either
    // namespace by name, so neither file was ever analysed and neither
    // backend vtable was emitted into the archive. The C side only ever takes
    // the vtable's ADDRESS through `Cfg.iface`, which is a link-time
    // reference to a symbol that was never produced rather than anything the
    // Zig compiler can see. Referencing both namespaces here is what forces
    // the analysis, and with it the exports.
    //
    // Not in a test binary. Both backends declare the board-level `extern fn`s
    // they drive (`ra8_glcdc_*`, `ra8_epaper_*`), which the firmware resolves
    // when the app links against the board library. A host test binary links
    // no board layer, so forcing the analysis there would only produce
    // undefined symbols for hardware the test never calls.
    if (!builtin.is_test) {
        _ = lcd_backend;
        _ = eink_backend;
    }
}

/// Test-only reset of the module-static state, so the ABI suite can drive the
/// init/deinit lifecycle more than once in one process. Not exported.
pub fn testResetState() void {
    s_handle = .{};
    s_initialized = false;
}

/// Test-only read of the live handle address.
pub fn testLiveHandle() *Handle {
    return &s_handle;
}

/// Test-only read of the init flag.
pub fn testInitialized() bool {
    return s_initialized;
}

test {
    _ = abi_tests;
}

const abi_tests = struct {
    const abi = @import("ra8_display_pal.zig");
    const test_fw_core = @import("fw_core");

    var log_calls: usize = 0;
    var last_tag: [64]u8 = undefined;
    var last_tag_len: usize = 0;
    var last_message: [96]u8 = undefined;
    var last_message_len: usize = 0;

    fn capture(destination: []u8, length: *usize, text: [*:0]const u8) void {
        const slice = std.mem.span(text);
        const take = @min(slice.len, destination.len);
        @memcpy(destination[0..take], slice[0..take]);
        length.* = take;
    }

    fn mockLogEmitError(log_tag: [*:0]const u8, message: [*:0]const u8) void {
        log_calls += 1;
        capture(&last_tag, &last_tag_len, log_tag);
        capture(&last_message, &last_message_len, message);
    }

    fn mockLogEmitInfo(log_tag: [*:0]const u8, message: [*:0]const u8) void {
        log_calls += 1;
        capture(&last_tag, &last_tag_len, log_tag);
        capture(&last_message, &last_message_len, message);
    }

    fn resetLog() void {
        test_fw_core.log.on_error = mockLogEmitError;
        test_fw_core.log.on_info = mockLogEmitInfo;
        log_calls = 0;
        last_tag_len = 0;
        last_message_len = 0;
    }

    fn taggedLast() []const u8 {
        return last_tag[0..last_tag_len];
    }

    fn messagedLast() []const u8 {
        return last_message[0..last_message_len];
    }

    /// A backend whose every row is scripted, so the suite can drive the
    /// dispatcher without a panel.
    const Fake = struct {
        var init_result: u16 = 0;
        var caps_result: u16 = 0;
        var deinit_result: u16 = 0;
        var flush_calls: usize = 0;
        var clear_calls: usize = 0;
        var last_hint: u8 = 0xFF;
        var last_color: u32 = 0;
        var context_marker: u32 = 0xA5A5A5A5;

        fn reset() void {
            init_result = 0;
            caps_result = 0;
            deinit_result = 0;
            flush_calls = 0;
            clear_calls = 0;
            last_hint = 0xFF;
            last_color = 0;
        }

        fn init(cfg: ?*const abi.Config, out_ctx: ?*?*anyopaque) u16 {
            _ = cfg;
            if (init_result != 0) return init_result;
            out_ctx.?.* = @ptrCast(&context_marker);
            return 0;
        }

        fn getCaps(ctx: ?*const anyopaque, out: ?*abi.Caps) u16 {
            _ = ctx;
            if (caps_result != 0) return caps_result;
            out.?.* = .{ .width_px = 1024, .height_px = 600, .stride_bytes = 2048 };
            return 0;
        }

        fn getFramebuffer(ctx: ?*anyopaque, out: ?*abi.Fb) u16 {
            _ = ctx;
            out.?.* = .{ .width_px = 1024, .height_px = 600, .stride_bytes = 2048 };
            return 0;
        }

        fn flush(ctx: ?*anyopaque, rect: abi.Rect, hint: u8) u16 {
            _ = ctx;
            _ = rect;
            flush_calls += 1;
            last_hint = hint;
            return 0;
        }

        fn clear(ctx: ?*anyopaque, color: u32) u16 {
            _ = ctx;
            clear_calls += 1;
            last_color = color;
            return 0;
        }

        fn deinitFn(ctx: ?*anyopaque) u16 {
            _ = ctx;
            return deinit_result;
        }

        const iface: abi.BackendIface = .{
            .init = init,
            .get_caps = getCaps,
            .get_framebuffer = getFramebuffer,
            .flush = flush,
            .clear = clear,
            .deinit = deinitFn,
        };
    };

    var framebuffer: [16]u8 = undefined;

    fn goodConfig() abi.Config {
        return .{
            .iface = &Fake.iface,
            .framebuffer = @ptrCast(&framebuffer),
            .framebuffer_bytes = framebuffer.len,
            .width_px = 1024,
            .height_px = 600,
            .pixfmt = 0,
        };
    }

    fn freshStart() void {
        abi.testResetState();
        Fake.reset();
        resetLog();
    }

    test "init rejects its arguments in the C's order, each with its own message" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();

        try std.testing.expectEqual(@as(u16, 0x504), abi.display_init(null, &handle));
        try std.testing.expectEqualStrings("cfg must not be nullptr", messagedLast());
        try std.testing.expectEqualStrings("ra8_display_pal", taggedLast());

        try std.testing.expectEqual(@as(u16, 0x504), abi.display_init(&cfg, null));
        try std.testing.expectEqualStrings("out_handle must not be nullptr", messagedLast());

        var no_iface = cfg;
        no_iface.iface = null;
        try std.testing.expectEqual(@as(u16, 0x504), abi.display_init(&no_iface, &handle));
        try std.testing.expectEqualStrings("cfg->iface must not be nullptr", messagedLast());

        var empty_iface: abi.BackendIface = .{};
        var no_init = cfg;
        no_init.iface = &empty_iface;
        try std.testing.expectEqual(@as(u16, 0x504), abi.display_init(&no_init, &handle));
        try std.testing.expectEqualStrings("iface->init must not be nullptr", messagedLast());

        try std.testing.expect(!abi.testInitialized());
    }

    test "a successful init binds the handle and logs the bind" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &handle));
        try std.testing.expect(handle == abi.testLiveHandle());
        try std.testing.expect(abi.testInitialized());
        try std.testing.expectEqualStrings("display_init: backend bound", messagedLast());
    }

    test "a backend that refuses init leaves the PAL closed and the out parameter untouched" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        Fake.init_result = 0x201;
        try std.testing.expectEqual(@as(u16, 0x201), abi.display_init(&cfg, &handle));
        try std.testing.expect(handle == null);
        try std.testing.expect(!abi.testInitialized());
    }

    test "a second init while a handle is live answers busy" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &handle));
        var second: ?*abi.Handle = null;
        try std.testing.expectEqual(@as(u16, 0x109), abi.display_init(&cfg, &second));
        try std.testing.expectEqualStrings("display_init: PAL already initialised", messagedLast());
        try std.testing.expect(second == null);
    }

    test "handle judgement runs before the out-parameter check and emits no log line" {
        freshStart();
        var caps: abi.Caps = .{};
        resetLog();
        try std.testing.expectEqual(@as(u16, 0x504), abi.display_get_caps(null, &caps));
        try std.testing.expectEqual(@as(usize, 0), log_calls);

        // Uninitialised PAL with a non-null handle: invalid_arg, still silent.
        var stray: abi.Handle = .{};
        try std.testing.expectEqual(@as(u16, 0x103), abi.display_get_caps(&stray, &caps));
        try std.testing.expectEqual(@as(usize, 0), log_calls);
    }

    test "a foreign handle is refused once the PAL is live" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &handle));
        var stray: abi.Handle = .{};
        var caps: abi.Caps = .{};
        resetLog();
        try std.testing.expectEqual(@as(u16, 0x103), abi.display_get_caps(&stray, &caps));
        try std.testing.expectEqual(@as(usize, 0), log_calls);
    }

    test "a live handle with a null out parameter answers null_ptr and logs it" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &handle));

        resetLog();
        try std.testing.expectEqual(@as(u16, 0x504), abi.display_get_caps(handle, null));
        try std.testing.expectEqualStrings("out must not be nullptr", messagedLast());

        resetLog();
        try std.testing.expectEqual(@as(u16, 0x504), abi.display_get_framebuffer(handle, null));
        try std.testing.expectEqualStrings("out must not be nullptr", messagedLast());
    }

    test "flush and clear forward their arguments to the bound backend" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &handle));

        const rect: abi.Rect = .{ .x = 0, .y = 0, .w = 32, .h = 16 };
        try std.testing.expectEqual(@as(u16, 0), abi.display_flush(handle, rect, 1));
        try std.testing.expectEqual(@as(usize, 1), Fake.flush_calls);
        try std.testing.expectEqual(@as(u8, 1), Fake.last_hint);

        try std.testing.expectEqual(@as(u16, 0), abi.display_clear(handle, 0xDEADBEEF));
        try std.testing.expectEqual(@as(usize, 1), Fake.clear_calls);
        try std.testing.expectEqual(@as(u32, 0xDEADBEEF), Fake.last_color);
    }

    test "deinit drops the handle even when the backend reports a tear-down error" {
        freshStart();
        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &handle));
        Fake.deinit_result = 0x204;
        try std.testing.expectEqual(@as(u16, 0x204), abi.display_deinit(handle));
        try std.testing.expect(!abi.testInitialized());

        // Every later call is refused, and a fresh init is allowed again.
        var caps: abi.Caps = .{};
        try std.testing.expectEqual(@as(u16, 0x103), abi.display_get_caps(handle, &caps));
        Fake.deinit_result = 0;
        var again: ?*abi.Handle = null;
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &again));
    }

    test "full_rect answers the empty rectangle on both failure paths" {
        freshStart();
        try std.testing.expectEqual(@as(u16, 0), abi.display_full_rect(null).w);

        var handle: ?*abi.Handle = null;
        const cfg = goodConfig();
        try std.testing.expectEqual(@as(u16, 0), abi.display_init(&cfg, &handle));

        const full = abi.display_full_rect(handle);
        try std.testing.expectEqual(@as(u16, 1024), full.w);
        try std.testing.expectEqual(@as(u16, 600), full.h);

        Fake.caps_result = 0x107;
        const refused = abi.display_full_rect(handle);
        try std.testing.expectEqual(@as(u16, 0), refused.w);
        try std.testing.expectEqual(@as(u16, 0), refused.h);
    }

    test "policy guards log under their own tag" {
        freshStart();
        var policy: abi.Policy = .{};
        var decision: abi.Decision = .{};

        try std.testing.expectEqual(@as(u16, 0x504), abi.display_policy_init(null, 2, 8));
        try std.testing.expectEqualStrings("disp_policy", taggedLast());
        try std.testing.expectEqualStrings("init: null policy", messagedLast());

        try std.testing.expectEqual(@as(u16, 0x103), abi.display_policy_init(&policy, 99, 8));
        try std.testing.expectEqualStrings("init: kind out of range", messagedLast());

        try std.testing.expectEqual(@as(u16, 0), abi.display_policy_init(&policy, 2, 0));
        try std.testing.expectEqual(@as(u16, 1), policy.clean_every);
        try std.testing.expectEqual(@as(u16, 0), policy.turns_since_clean);
        try std.testing.expectEqual(@as(u16, 0), abi.display_policy_init(&policy, 2, 9999));
        try std.testing.expectEqual(@as(u16, 256), policy.clean_every);

        try std.testing.expectEqual(@as(u16, 0x504), abi.display_policy_decide(null, 1, &decision));
        try std.testing.expectEqualStrings("decide: null policy", messagedLast());
        try std.testing.expectEqual(@as(u16, 0x504), abi.display_policy_decide(&policy, 1, null));
        try std.testing.expectEqualStrings("decide: null out", messagedLast());
        try std.testing.expectEqual(@as(u16, 0x103), abi.display_policy_decide(&policy, 9, &decision));
        try std.testing.expectEqualStrings("decide: event out of range", messagedLast());
    }

    test "policy full_rect fills the rectangle or refuses a zero dimension" {
        freshStart();
        var rect: abi.Rect = .{};
        try std.testing.expectEqual(@as(u16, 0x504), abi.display_policy_full_rect(4, 4, null));
        try std.testing.expectEqualStrings("full_rect: null out", messagedLast());
        try std.testing.expectEqual(@as(u16, 0x103), abi.display_policy_full_rect(0, 4, &rect));
        try std.testing.expectEqualStrings("full_rect: zero dimension", messagedLast());
        try std.testing.expectEqual(@as(u16, 0x103), abi.display_policy_full_rect(4, 0, &rect));
        try std.testing.expectEqual(@as(u16, 0), abi.display_policy_full_rect(800, 480, &rect));
        try std.testing.expectEqual(@as(u16, 0), rect.x);
        try std.testing.expectEqual(@as(u16, 800), rect.w);
        try std.testing.expectEqual(@as(u16, 480), rect.h);
    }

    test "the cadence drives a whole page-turn sequence through the membrane" {
        freshStart();
        var policy: abi.Policy = .{};
        var decision: abi.Decision = .{};
        try std.testing.expectEqual(@as(u16, 0), abi.display_policy_init(&policy, 2, 3));

        try std.testing.expectEqual(@as(u16, 0), abi.display_policy_decide(&policy, 0, &decision));
        try std.testing.expectEqual(@as(u8, 2), decision.hint);
        try std.testing.expect(decision.full_update);

        var index: usize = 0;
        while (index < 2) : (index += 1) {
            try std.testing.expectEqual(@as(u16, 0), abi.display_policy_decide(&policy, 1, &decision));
            try std.testing.expectEqual(@as(u8, 0), decision.hint);
            try std.testing.expect(!decision.full_update);
        }
        try std.testing.expectEqual(@as(u16, 0), abi.display_policy_decide(&policy, 1, &decision));
        try std.testing.expectEqual(@as(u8, 1), decision.hint);
        try std.testing.expect(decision.full_update);
        try std.testing.expectEqual(@as(u16, 0), policy.turns_since_clean);
    }
};
