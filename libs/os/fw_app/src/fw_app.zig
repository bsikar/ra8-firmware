//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module API for `fw_app` (no C-ABI archive exports). The table arithmetic and
//! the back-stack rule live in `internal/root.zig`; this file owns the
//! caller-owned registry/nav structs, argument validation, status code
//! mapping, and diagnostic error logging.
//!
//! Guard order is part of the contract. `fw_app_register` reports a duplicate
//! id before a full registry, `fw_app_uninstall` refuses a core app before it
//! refuses the focused one, and `fw_app_nav_go_index` resolves the index
//! before it rejects a NULL slot, so the host suite can tell each rejection
//! apart by the code it gets back.

const std = @import("std");
const implementation = @import("internal/root.zig");
pub const appimg = @import("internal/appimg.zig");
pub const appimg_verify = @import("internal/appimg_verify.zig");
pub const package_v3 = @import("internal/package_v3.zig");

/// Authoritative `.fwapp` v3 wire contract constants & freestanding zero-heap API.
pub const magic: [4]u8 = appimg.Format.magic;
pub const header_size: usize = appimg.Format.header_bytes;
pub const abi_major: u16 = appimg.Format.abi_major;
pub const abi_minor: u16 = appimg.Format.abi_minor;
pub const format_version: u32 = appimg.Format.version;
pub const HeaderV3 = package_v3.HeaderV3;
pub const NormalizedManifest = package_v3.NormalizedManifest;
pub const PlatformLimits = package_v3.PlatformLimits;
pub const AdmissionPolicy = package_v3.AdmissionPolicy;
pub const PackSpec = package_v3.PackSpec;
pub const CapMask = package_v3.CapMask;
pub const Flags = package_v3.Flags;
pub const PackageError = package_v3.Error;
pub const parseHeaderWithLimits = package_v3.parseHeaderWithLimits;
pub const parseWithLimits = package_v3.parseWithLimits;
pub const verify = package_v3.verify;
pub const packInto = package_v3.packInto;
pub const packedSize = package_v3.packedSize;

/// Lifecycle state of one app (`fw_app_state_t`).
pub const AppState = implementation.AppState;
/// `k_ra8_app_none`.
pub const none_index = implementation.none_index;

/// Subset of `ra8_err_t` this library returns.
pub const AppError = enum(u16) {
    ok = 0,
    no_mem = 0x102,
    invalid_arg = 0x103,
    invalid_size = 0x105,
    not_found = 0x106,
    not_supported = 0x107,
    busy = 0x109,
    access_denied = 0x112,
    out_of_range = 0x208,
    crc_mismatch = 0x405,
    conflict = 0x408,
    validation_failed = 0x501,
    null_ptr = 0x504,
};

/// Component tag for diagnostic error logs.
const tag = "fw_app";

const fw_core = @import("fw_core");

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var error_log_hook: ?ErrorLogFn = null;

pub fn setErrorLogHook(hook: ?ErrorLogFn) void {
    error_log_hook = hook;
}

fn ra8_log_emit_error(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    fw_core.log.emitError(tag_str, message);
}

fn rejectNull(message: [:0]const u8) u16 {
    ra8_log_emit_error(tag, message.ptr);
    return @backingInt(AppError.null_ptr);
}

fn code(err: AppError) u16 {
    return @backingInt(err);
}

/// `fw_widget_event_t`, forwarded to the focused app untouched. The framework
/// never reads it, so it stays opaque here and `fw_widget` keeps owning the
/// layout.
pub const WidgetEvent = opaque {};

/// App lifecycle callbacks (`fw_app_vtable_t`).
pub const Vtable = extern struct {
    init: ?*const fn (app: *App) u16 = null,
    on_enter: ?*const fn (app: *App) void = null,
    tick: ?*const fn (app: *App) void = null,
    render: ?*const fn (app: *const App) void = null,
    on_input: ?*const fn (app: *App, event: *const WidgetEvent) bool = null,
    on_leave: ?*const fn (app: *App) void = null,
    deinit: ?*const fn (app: *App) void = null,
};

/// One app instance and its metadata (`fw_app_t`, caller-owned static).
pub const App = extern struct {
    vt: ?*const Vtable = null,
    ctx: ?*anyopaque = null,
    id: u16 = 0,
    name: ?[*:0]const u8 = null,
    removable: bool = false,
    initialized: bool = false,
};

/// Fixed table of registered apps plus the focused index (`fw_app_registry_t`).
pub const Registry = extern struct {
    apps: ?[*]?*App = null,
    cap: u16 = 0,
    count: u16 = 0,
    active: i16 = none_index,
};

/// Bounded back-stack of app ids over a registry (`fw_app_nav_t`).
pub const Nav = extern struct {
    reg: ?*Registry = null,
    stack: ?[*]u16 = null,
    cap: u16 = 0,
    depth: u16 = 0,
};

// Fixed struct layout invariants verified in
// pointer-width multiples so they hold on the 64-bit host and on 32-bit Arm.
comptime {
    const word = @sizeOf(usize);

    std.debug.assert(@sizeOf(Vtable) == 7 * word);
    std.debug.assert(@offsetOf(Vtable, "on_input") == 4 * word);
    std.debug.assert(@offsetOf(Vtable, "deinit") == 6 * word);

    std.debug.assert(@offsetOf(App, "ctx") == word);
    std.debug.assert(@offsetOf(App, "id") == 2 * word);
    std.debug.assert(@offsetOf(App, "name") == 3 * word);
    std.debug.assert(@offsetOf(App, "removable") == 4 * word);
    std.debug.assert(@offsetOf(App, "initialized") == 4 * word + 1);
    std.debug.assert(@sizeOf(App) == std.mem.alignForward(usize, 4 * word + 2, word));

    std.debug.assert(@offsetOf(Registry, "cap") == word);
    std.debug.assert(@offsetOf(Registry, "count") == word + 2);
    std.debug.assert(@offsetOf(Registry, "active") == word + 4);
    std.debug.assert(@sizeOf(Registry) == std.mem.alignForward(usize, word + 6, word));

    std.debug.assert(@offsetOf(Nav, "stack") == word);
    std.debug.assert(@offsetOf(Nav, "cap") == 2 * word);
    std.debug.assert(@offsetOf(Nav, "depth") == 2 * word + 2);
    std.debug.assert(@sizeOf(Nav) == std.mem.alignForward(usize, 2 * word + 4, word));

    std.debug.assert(@sizeOf(AppState) == 1);
}

pub const Table = implementation.Table(App);
pub const core = implementation;

const empty_slots: []?*App = &[_]?*App{};

/// The live slice of the registry table.
///
/// A registry whose `apps` is NULL holds nothing: `fw_app_registry_init`
/// rejects NULL storage, so this only shields a hand-built registry from the
/// dereference the implementation would have made.
fn liveSlots(reg: *const Registry) []?*App {
    const base = reg.apps orelse return empty_slots;
    return base[0..reg.count];
}

/// Slot at a registry index, or null when the index is out of the live range.
fn slotAt(reg: *const Registry, index: i16) ?*App {
    if (index < 0) return null;
    const position: u16 = @bitCast(index);
    const slots = liveSlots(reg);
    if (position >= slots.len) return null;
    return slots[position];
}

/// Focused app, or null when nothing is focused.
fn activeSlot(reg: *const Registry) ?*App {
    if (reg.active == none_index) return null;
    return slotAt(reg, reg.active);
}

// Registry lifecycle

/// Bind a registry to caller-owned pointer storage (empty, no focus).
pub fn fw_app_registry_init(
    reg: ?*Registry,
    storage: ?[*]?*App,
    cap: u16,
) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const slots = storage orelse return rejectNull("storage must not be nullptr");
    if (cap == 0) return code(.invalid_arg);
    registry.apps = slots;
    registry.cap = cap;
    registry.count = 0;
    registry.active = none_index;
    return code(.ok);
}

/// Find a registered app's index by id.
pub fn fw_app_find(
    reg: ?*const Registry,
    id: u16,
    out_idx: ?*i16,
) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const out = out_idx orelse return rejectNull("out_idx must not be nullptr");
    out.* = Table.find(liveSlots(registry), id);
    return code(.ok);
}

/// Register an app (running its `init` once) and add it to the registry.
pub fn fw_app_register(reg: ?*Registry, app: ?*App) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const instance = app orelse return rejectNull("app must not be nullptr");
    const vtable = instance.vt orelse return rejectNull("app->vt must not be nullptr");

    // A duplicate id is a conflict regardless of capacity (checked first so a
    // full registry still reports the more precise error).
    if (Table.find(liveSlots(registry), instance.id) != none_index) return code(.conflict);
    if (registry.count >= registry.cap) return code(.no_mem);
    const base = registry.apps orelse return rejectNull("reg->apps must not be nullptr");

    if (vtable.init) |init_fn| {
        const init_err = init_fn(instance);
        if (init_err != code(.ok)) return init_err; // leave unregistered
    }
    instance.initialized = true;
    base[registry.count] = instance;
    registry.count +%= 1;
    return code(.ok);
}

// Focus and routing

/// Focus the app with `id`, running the focus lifecycle.
pub fn fw_app_launch(reg: ?*Registry, id: u16) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const target = Table.find(liveSlots(registry), id);
    if (target == none_index) return code(.not_found);
    if (target == registry.active) return code(.ok); // already focused: idempotent

    if (registry.active != none_index) {
        if (activeSlot(registry)) |current| {
            if (current.vt) |vtable| {
                if (vtable.on_leave) |leave_fn| leave_fn(current);
            }
        }
    }
    registry.active = target;
    if (slotAt(registry, target)) |next| {
        if (next.vt) |vtable| {
            if (vtable.on_enter) |enter_fn| enter_fn(next);
        }
    }
    return code(.ok);
}

/// Report the currently focused app (null when none).
pub fn fw_app_active(reg: ?*const Registry, out_app: ?*?*App) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const out = out_app orelse return rejectNull("out_app must not be nullptr");
    out.* = activeSlot(registry);
    return code(.ok);
}

/// Route an input event to the focused app.
pub fn fw_app_route_input(
    reg: ?*Registry,
    event: ?*const WidgetEvent,
    out_handled: ?*bool,
) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const input = event orelse return rejectNull("ev must not be nullptr");
    const handled = out_handled orelse return rejectNull("out_handled must not be nullptr");
    handled.* = false;
    if (registry.active == none_index) return code(.ok);
    if (activeSlot(registry)) |app| {
        if (app.vt) |vtable| {
            if (vtable.on_input) |input_fn| handled.* = input_fn(app, input);
        }
    }
    return code(.ok);
}

/// Run the focused app's per-frame `tick` (no-op when there is none).
pub fn fw_app_tick(reg: ?*Registry) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    if (registry.active == none_index) return code(.ok);
    if (activeSlot(registry)) |app| {
        if (app.vt) |vtable| {
            if (vtable.tick) |tick_fn| tick_fn(app);
        }
    }
    return code(.ok);
}

/// Run the focused app's `render` (on-target; no-op when there is none).
pub fn fw_app_render(reg: ?*Registry) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    if (registry.active == none_index) return code(.ok);
    if (activeSlot(registry)) |app| {
        if (app.vt) |vtable| {
            if (vtable.render) |render_fn| render_fn(app);
        }
    }
    return code(.ok);
}

/// Number of registered apps (for the launcher to list).
pub fn fw_app_count(reg: ?*const Registry, out_count: ?*u16) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const out = out_count orelse return rejectNull("out_count must not be nullptr");
    out.* = registry.count;
    return code(.ok);
}

/// App at registry index `idx` (launcher enumeration).
pub fn fw_app_at(
    reg: ?*const Registry,
    idx: u16,
    out_app: ?*?*App,
) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const out = out_app orelse return rejectNull("out_app must not be nullptr");
    if (!implementation.inRange(idx, registry.count)) return code(.out_of_range);
    out.* = liveSlots(registry)[idx];
    return code(.ok);
}

// Navigation back-stack

/// Bind a navigation back-stack to a registry and caller-owned storage.
pub fn fw_app_nav_init(
    nav: ?*Nav,
    reg: ?*Registry,
    storage: ?[*]u16,
    cap: u16,
) u16 {
    const navigation = nav orelse return rejectNull("nav must not be nullptr");
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const trail = storage orelse return rejectNull("storage must not be nullptr");
    if (cap == 0) return code(.invalid_arg);
    navigation.reg = registry;
    navigation.stack = trail;
    navigation.cap = cap;
    navigation.depth = 0;
    return code(.ok);
}

/// Focus app `id`, pushing the outgoing app onto the back-stack.
pub fn fw_app_nav_go(nav: ?*Nav, id: u16) u16 {
    const navigation = nav orelse return rejectNull("nav must not be nullptr");
    const registry = navigation.reg orelse return rejectNull("nav->reg must not be nullptr");

    const current = activeSlot(registry);
    const plan = implementation.pushPlan(if (current) |app| app.id else null, id);
    var push_stack: ?[*]u16 = null;
    if (plan.push) {
        push_stack = navigation.stack orelse return rejectNull("nav->stack must not be nullptr");
        if (implementation.stackFull(navigation.depth, navigation.cap)) return code(.no_mem);
    }

    const launch_err = fw_app_launch(registry, id);
    if (launch_err != code(.ok)) return launch_err;

    if (push_stack) |stack_ptr| {
        stack_ptr[navigation.depth] = plan.prev_id;
        navigation.depth +%= 1;
    }
    return code(.ok);
}

/// Focus the app at registry index `idx` (launcher select-by-position).
pub fn fw_app_nav_go_index(nav: ?*Nav, idx: u16) u16 {
    const navigation = nav orelse return rejectNull("nav must not be nullptr");
    const registry = navigation.reg orelse return rejectNull("nav->reg must not be nullptr");

    var app: ?*App = null;
    const at_err = fw_app_at(registry, idx, &app);
    if (at_err != code(.ok)) return at_err; // out_of_range for idx >= count
    const resolved = app orelse return rejectNull("registry slot at idx must not be nullptr");
    return fw_app_nav_go(navigation, resolved.id);
}

/// Return to the most recently pushed app (pop the back-stack).
pub fn fw_app_nav_back(nav: ?*Nav, out_popped: ?*bool) u16 {
    const navigation = nav orelse return rejectNull("nav must not be nullptr");
    const registry = navigation.reg orelse return rejectNull("nav->reg must not be nullptr");
    const popped = out_popped orelse return rejectNull("out_popped must not be nullptr");
    popped.* = false;
    if (navigation.depth == 0) return code(.ok); // at the root: nothing to go back to

    const trail = navigation.stack orelse return rejectNull("nav->stack must not be nullptr");
    const prev_id = trail[navigation.depth - 1];
    const launch_err = fw_app_launch(registry, prev_id);
    if (launch_err != code(.ok)) return launch_err;

    navigation.depth -%= 1;
    popped.* = true;
    return code(.ok);
}

/// Current back-stack depth.
pub fn fw_app_nav_depth(nav: ?*const Nav, out_depth: ?*u16) u16 {
    const navigation = nav orelse return rejectNull("nav must not be nullptr");
    const out = out_depth orelse return rejectNull("out_depth must not be nullptr");
    out.* = navigation.depth;
    return code(.ok);
}

// Lifecycle state and uninstall

/// Report an app's lifecycle state, derived from the registry.
pub fn fw_app_state(
    reg: ?*const Registry,
    id: u16,
    out_state: ?*AppState,
) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const out = out_state orelse return rejectNull("out_state must not be nullptr");
    const index = Table.find(liveSlots(registry), id);
    out.* = implementation.stateFor(index, registry.active);
    return code(.ok);
}

/// Uninstall (unmount) a removable, non-focused app from the registry.
pub fn fw_app_uninstall(reg: ?*Registry, id: u16) u16 {
    const registry = reg orelse return rejectNull("reg must not be nullptr");
    const index = Table.find(liveSlots(registry), id);
    if (index == none_index) return code(.not_found);

    const app = slotAt(registry, index) orelse
        return rejectNull("registry slot must not be nullptr");
    if (!app.removable) return code(.not_supported); // core app: uninstall refused
    if (index == registry.active) return code(.busy); // the focused app cannot be unmounted

    if (app.vt) |vtable| {
        if (vtable.deinit) |deinit_fn| deinit_fn(app);
    }
    app.initialized = false;

    const position: u16 = @bitCast(index);
    Table.compactAt(liveSlots(registry), position);
    registry.count -%= 1;
    registry.active = implementation.adjustActive(registry.active, position);
    return code(.ok);
}

// `.fwapp` container format

/// The `.fwapp` file header, as laid out on disk (`ra8_appimg_header_t`).
pub const AppImgHeader = appimg.Header;

/// A byte range within the file image (`ra8_appimg_span_t`).
pub const AppImgSpan = extern struct {
    offset: u32 = 0,
    length: u32 = 0,
};

/// Signed material as two runs (`ra8_appimg_msg_t`).
///
/// Field order is the C's: the two pointers, then the two lengths.
pub const AppImgMsg = extern struct {
    head: ?[*]const u8 = null,
    tail: ?[*]const u8 = null,
    head_len: u32 = 0,
    tail_len: u32 = 0,
};

/// Ed25519 verify backend as the implementation declares it (`ra8_appimg_verify_fn`).
pub const AppImgVerifyFn = *const fn (
    ctx: ?*anyopaque,
    msg: *const AppImgMsg,
    signature: [*]const u8,
    public_key: [*]const u8,
) callconv(.c) u16;

/// Admission gate configuration (`ra8_appimg_verifier_t`).
pub const AppImgVerifier = extern struct {
    verify: ?AppImgVerifyFn = null,
    verify_ctx: ?*anyopaque = null,
    public_key: ?[*]const u8 = null,
    granted: u32 = 0,
};

// The on-disk header and the three caller-owned structs above are published C
// ABI. The header's layout is the file format itself, so it is asserted in
// absolute bytes; the rest in pointer-width multiples so they hold on the
// 64-bit host and on 32-bit Arm.
comptime {
    const word = @sizeOf(usize);

    std.debug.assert(@sizeOf(AppImgHeader) == header_size);
    std.debug.assert(@sizeOf(HeaderV3) == header_size);
    std.debug.assert(std.mem.eql(u8, &magic, "FWAP"));
    std.debug.assert(abi_major == package_v3.Format.abi_major_current);
    std.debug.assert(@offsetOf(AppImgHeader, "magic") == 0);
    std.debug.assert(@offsetOf(AppImgHeader, "capabilities") == 48);
    std.debug.assert(@offsetOf(AppImgHeader, "app_id") == 56);
    std.debug.assert(@offsetOf(AppImgHeader, "display_name") == 88);
    std.debug.assert(@offsetOf(AppImgHeader, "icon_offset") == 120);
    std.debug.assert(@offsetOf(AppImgHeader, "icon_length") == 124);
    std.debug.assert(@offsetOf(AppImgHeader, "payload_sha256") == 128);
    std.debug.assert(@offsetOf(AppImgHeader, "signature") == 160);

    std.debug.assert(@sizeOf(AppImgSpan) == 8);
    std.debug.assert(@offsetOf(AppImgSpan, "length") == 4);

    std.debug.assert(@offsetOf(AppImgMsg, "tail") == word);
    std.debug.assert(@offsetOf(AppImgMsg, "head_len") == 2 * word);
    std.debug.assert(@offsetOf(AppImgMsg, "tail_len") == 2 * word + 4);

    std.debug.assert(@offsetOf(AppImgVerifier, "verify_ctx") == word);
    std.debug.assert(@offsetOf(AppImgVerifier, "public_key") == 2 * word);
    std.debug.assert(@offsetOf(AppImgVerifier, "granted") == 3 * word);
}

/// The production Ed25519 verify backend (`ra8_appimg_ed25519_verify`), the
/// platform's supply of the verify seam `ra8_appimg_verify` consumes
/// (RA8FW-291). Re-exported so the implementation links it out of this archive.
pub const ed25519_backend = @import("internal/ed25519_backend.zig");

comptime {
    // Pull the isolated `.fwapp`/`.rmod` Ed25519 verify export into the archive.
    _ = ed25519_backend;
    _ = &ed25519_backend.ra8_appimg_ed25519_verify;
}

/// Map a format refusal onto the `ra8_err_t` the implementation returned for it.
fn imageCode(err: appimg.Error) u16 {
    return code(switch (err) {
        appimg.Error.Validation => .validation_failed,
        appimg.Error.Unsupported => .not_supported,
        appimg.Error.OutOfRange => .out_of_range,
        appimg.Error.ShortImage => .invalid_size,
    });
}

/// Map an admission refusal onto the `ra8_err_t` the implementation returned for it.
///
/// A failed signature reports `crc_mismatch`, as the implementation did: the gate tells a
/// caller the image did not authenticate without telling an attacker which of
/// the backend's refusals produced that.
fn admissionCode(err: appimg_verify.Error) u16 {
    return switch (err) {
        appimg_verify.Error.AccessDenied => code(.access_denied),
        appimg_verify.Error.BadSignature => code(.crc_mismatch),
        else => imageCode(@errorCast(err)),
    };
}

/// Read and validate a `.fwapp` header from the head of a file image.
pub fn ra8_appimg_parse(
    bytes: ?[*]const u8,
    len: usize,
    out: ?*AppImgHeader,
) u16 {
    const base = bytes orelse return rejectNull("bytes must not be nullptr");
    const sink = out orelse return rejectNull("out must not be nullptr");

    const header = appimg.parse(base[0..len]) catch |err| return imageCode(err);
    sink.* = header;
    return code(.ok);
}

/// Report the byte range an `.fwapp` signature covers.
pub fn ra8_appimg_signed_span(
    header: ?*const AppImgHeader,
    len: usize,
    out: ?*AppImgSpan,
) u16 {
    if (out) |sink| sink.* = .{};
    const image = header orelse return rejectNull("header must not be nullptr");
    const sink = out orelse return rejectNull("out must not be nullptr");

    const span = appimg.signedSpan(image.*, len) catch |err| return imageCode(err);
    sink.* = .{ .offset = span.offset, .length = span.length };
    return code(.ok);
}

/// Report the byte range the module payload occupies.
pub fn ra8_appimg_payload_span(
    header: ?*const AppImgHeader,
    len: usize,
    out: ?*AppImgSpan,
) u16 {
    if (out) |sink| sink.* = .{};
    const image = header orelse return rejectNull("header must not be nullptr");
    const sink = out orelse return rejectNull("out must not be nullptr");

    const span = appimg.payloadSpan(image.*, len) catch |err| return imageCode(err);
    sink.* = .{ .offset = span.offset, .length = span.length };
    return code(.ok);
}

/// Report the byte range the app icon occupies within the `.fwapp` file.
pub fn ra8_appimg_icon_span(
    header: ?*const AppImgHeader,
    len: usize,
    out: ?*AppImgSpan,
) u16 {
    if (out) |sink| sink.* = .{};
    const image = header orelse return rejectNull("header must not be nullptr");
    const sink = out orelse return rejectNull("out must not be nullptr");

    const span = appimg.iconSpan(image.*, len) catch |err| return imageCode(err);
    sink.* = .{ .offset = span.offset, .length = span.length };
    return code(.ok);
}

/// Retrieve a pointer to the app icon data from an `.fwapp` image buffer.
pub fn ra8_appimg_get_icon(
    header: ?*const AppImgHeader,
    bytes: ?[*]const u8,
    len: usize,
    out_icon: ?*?[*]const u8,
    out_len: ?*usize,
) u16 {
    if (out_icon) |sink| sink.* = null;
    if (out_len) |sink| sink.* = 0;
    const image = header orelse return rejectNull("header must not be nullptr");
    const base = bytes orelse return rejectNull("bytes must not be nullptr");
    const icon_sink = out_icon orelse return rejectNull("out_icon must not be nullptr");
    const len_sink = out_len orelse return rejectNull("out_len must not be nullptr");

    if (image.icon_length == 0) {
        icon_sink.* = null;
        len_sink.* = 0;
        return code(.ok);
    }

    const span = appimg.iconSpan(image.*, len) catch |err| return imageCode(err);
    icon_sink.* = base + span.offset;
    len_sink.* = span.length;
    return code(.ok);
}

/// Decide whether a host grant satisfies an app's declared manifest.
pub fn ra8_appimg_capabilities_permitted(
    header: ?*const AppImgHeader,
    granted: u32,
) u16 {
    const image = header orelse return rejectNull("header must not be nullptr");

    const refusal = appimg.capabilitiesPermitted(image.*, granted) orelse return code(.ok);
    return switch (refusal) {
        .malformed_grant => code(.validation_failed),
        .withheld => code(.access_denied),
    };
}

// `.fwapp` admission gate

/// Describe the signed material of an already-parsed image.
pub fn ra8_appimg_signed_message(
    header: ?*const AppImgHeader,
    bytes: ?[*]const u8,
    len: usize,
    out: ?*AppImgMsg,
) u16 {
    if (out) |sink| sink.* = .{};
    const image = header orelse return rejectNull("header must not be nullptr");
    const base = bytes orelse return rejectNull("bytes must not be nullptr");
    const sink = out orelse return rejectNull("out must not be nullptr");

    const msg = appimg_verify.signedMessage(image.*, base[0..len]) catch |err|
        return imageCode(err);
    sink.* = .{
        .head = msg.head.ptr,
        .tail = msg.tail.ptr,
        .head_len = @intCast(msg.head.len),
        .tail_len = @intCast(msg.tail.len),
    };
    return code(.ok);
}

/// Bridge from the Zig `Backend` seam to the NSC/verification callback.
///
/// The verification callback returns a `u16` status code, and only success is an
/// admission: every other code, recognised or not, is a refusal. Exactly one
/// of them is distinguished, `not_supported`, because a platform with no
/// Ed25519 at all is a different fact from an image that failed to verify.
const CBackend = struct {
    call: AppImgVerifyFn,
    ctx: ?*anyopaque,

    fn verify(
        ctx: ?*anyopaque,
        msg: appimg_verify.Message,
        signature: *const [appimg.Width.signature]u8,
        public_key: *const [appimg_verify.pubkey_bytes]u8,
    ) appimg_verify.Verdict {
        const raw = ctx orelse return .bad;
        const self: *const CBackend = @ptrCast(@alignCast(raw));
        const wire = AppImgMsg{
            .head = msg.head.ptr,
            .tail = msg.tail.ptr,
            .head_len = @intCast(msg.head.len),
            .tail_len = @intCast(msg.tail.len),
        };
        const verdict = self.call(self.ctx, &wire, signature, public_key);
        if (verdict == code(.ok)) return .good;
        if (verdict == code(.not_supported)) return .unsupported;
        return .bad;
    }
};

/// Parse, check the grant, then verify the signature, in that order.
pub fn ra8_appimg_verify(
    verifier: ?*const AppImgVerifier,
    bytes: ?[*]const u8,
    len: usize,
    out_header: ?*AppImgHeader,
) u16 {
    if (out_header) |sink| @memset(std.mem.asBytes(sink), 0);
    const gate = verifier orelse return rejectNull("verifier must not be nullptr");
    const base = bytes orelse return rejectNull("bytes must not be nullptr");
    const sink = out_header orelse return rejectNull("out_header must not be nullptr");

    const call = gate.verify orelse return rejectNull("verifier->verify must not be nullptr");
    const key = gate.public_key orelse
        return rejectNull("verifier->public_key must not be nullptr");

    var bridge = CBackend{ .call = call, .ctx = gate.verify_ctx };
    const backend = appimg_verify.Backend{
        .verify = CBackend.verify,
        .ctx = &bridge,
        .public_key = key[0..appimg_verify.pubkey_bytes],
        .granted = gate.granted,
    };

    const header = appimg_verify.verify(backend, base[0..len]) catch |err|
        return admissionCode(err);
    sink.* = header;
    return code(.ok);
}

test "registry_init: binds storage, empties the table and clears the focus" {
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    try std.testing.expectEqual(ok, abi.fw_app_registry_init(&reg, &slots, 2));
    try std.testing.expectEqual(@as(u16, 0), reg.count);
    try std.testing.expectEqual(@as(u16, 2), reg.cap);
    try std.testing.expectEqual(abi.none_index, reg.active);
}

const abi = @This();

var log_calls: u32 = 0;
var last_message: [*:0]const u8 = "";

fn recordLog(log_tag: [*:0]const u8, message: [*:0]const u8) void {
    _ = log_tag;
    log_calls += 1;
    last_message = message;
}

fn resetLog() void {
    abi.setErrorLogHook(&recordLog);
    log_calls = 0;
    last_message = "";
}

fn lastMessage() []const u8 {
    return std.mem.span(last_message);
}

const ok = @backingInt(abi.AppError.ok);
const null_ptr = @backingInt(abi.AppError.null_ptr);
const invalid_arg = @backingInt(abi.AppError.invalid_arg);
const not_found = @backingInt(abi.AppError.not_found);
const not_supported = @backingInt(abi.AppError.not_supported);
const busy = @backingInt(abi.AppError.busy);
const no_mem = @backingInt(abi.AppError.no_mem);
const conflict = @backingInt(abi.AppError.conflict);
const out_of_range = @backingInt(abi.AppError.out_of_range);

/// `k_ra8_err_hw_init_failed`, the code the C fixture's failing init returns.
const hw_init_failed: u16 = 0x201;

/// Recording context behind each fixture app, mirroring the C's `app_ctx_t`.
const Recorder = struct {
    init_calls: u32 = 0,
    enter_calls: u32 = 0,
    leave_calls: u32 = 0,
    input_calls: u32 = 0,
    tick_calls: u32 = 0,
    render_calls: u32 = 0,
    deinit_calls: u32 = 0,
    init_fail: bool = false,
    consume: bool = false,
};

fn recorderOf(app: *abi.App) *Recorder {
    return @ptrCast(@alignCast(app.ctx.?));
}

fn recorderOfConst(app: *const abi.App) *Recorder {
    return @ptrCast(@alignCast(app.ctx.?));
}

fn appInit(app: *abi.App) u16 {
    const rec = recorderOf(app);
    rec.init_calls += 1;
    return if (rec.init_fail) hw_init_failed else ok;
}

fn appEnter(app: *abi.App) void {
    recorderOf(app).enter_calls += 1;
}

fn appLeave(app: *abi.App) void {
    recorderOf(app).leave_calls += 1;
}

fn appTick(app: *abi.App) void {
    recorderOf(app).tick_calls += 1;
}

fn appRender(app: *const abi.App) void {
    recorderOfConst(app).render_calls += 1;
}

fn appInput(app: *abi.App, event: *const abi.WidgetEvent) bool {
    _ = event;
    const rec = recorderOf(app);
    rec.input_calls += 1;
    return rec.consume;
}

fn appDeinit(app: *abi.App) void {
    recorderOf(app).deinit_calls += 1;
}

const full_vtable = abi.Vtable{
    .init = appInit,
    .on_enter = appEnter,
    .tick = appTick,
    .render = appRender,
    .on_input = appInput,
    .on_leave = appLeave,
    .deinit = appDeinit,
};

/// A vtable whose optional callbacks are all NULL (only `init` set).
const bare_vtable = abi.Vtable{ .init = appInit };

fn makeApp(rec: *Recorder, id: u16, vtable: *const abi.Vtable) abi.App {
    return .{ .vt = vtable, .ctx = rec, .id = id, .name = "app" };
}

var event_storage: u32 = 0;

fn anyEvent() *const abi.WidgetEvent {
    return @ptrCast(&event_storage);
}

test "registry_init: guard order is reg, then storage, then a zero capacity" {
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    resetLog();
    try std.testing.expectEqual(null_ptr, abi.fw_app_registry_init(null, &slots, 1));
    try std.testing.expectEqualStrings("reg must not be nullptr", lastMessage());
    try std.testing.expectEqual(null_ptr, abi.fw_app_registry_init(&reg, null, 1));
    try std.testing.expectEqualStrings("storage must not be nullptr", lastMessage());
    try std.testing.expectEqual(@as(u32, 2), log_calls);
    try std.testing.expectEqual(invalid_arg, abi.fw_app_registry_init(&reg, &slots, 0));
    try std.testing.expectEqual(@as(u32, 2), log_calls); // a zero cap logs nothing
}

test "register: init fires once per app and marks it initialised" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var a1 = makeApp(&r1, 2, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);

    try std.testing.expectEqual(ok, abi.fw_app_register(&reg, &a0));
    try std.testing.expectEqual(ok, abi.fw_app_register(&reg, &a1));
    try std.testing.expectEqual(@as(u32, 1), r0.init_calls);
    try std.testing.expectEqual(@as(u32, 1), r1.init_calls);
    try std.testing.expect(a0.initialized);
    try std.testing.expectEqual(@as(u16, 2), reg.count);
}

test "register: a duplicate id is a conflict even when the registry is full" {
    var r0 = Recorder{};
    var rdup = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var adup = makeApp(&rdup, 1, &full_vtable);
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &a0);

    try std.testing.expectEqual(conflict, abi.fw_app_register(&reg, &adup));
    try std.testing.expectEqual(@as(u32, 0), rdup.init_calls);
    try std.testing.expectEqual(@as(u16, 1), reg.count);
}

test "register: a full registry reports no_mem and never runs init" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var a1 = makeApp(&r1, 2, &full_vtable);
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &a0);

    try std.testing.expectEqual(no_mem, abi.fw_app_register(&reg, &a1));
    try std.testing.expectEqual(@as(u32, 0), r1.init_calls);
}

test "register: a failing init is forwarded and leaves the app unregistered" {
    var rfail = Recorder{ .init_fail = true };
    var afail = makeApp(&rfail, 9, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);

    try std.testing.expectEqual(hw_init_failed, abi.fw_app_register(&reg, &afail));
    var count: u16 = 99;
    try std.testing.expectEqual(ok, abi.fw_app_count(&reg, &count));
    try std.testing.expectEqual(@as(u16, 0), count);
    try std.testing.expect(!afail.initialized);
}

test "register: guard order is reg, then app, then the vtable" {
    var rec = Recorder{};
    var no_vt = abi.App{ .ctx = &rec, .id = 3 };
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);

    resetLog();
    try std.testing.expectEqual(null_ptr, abi.fw_app_register(null, null));
    try std.testing.expectEqualStrings("reg must not be nullptr", lastMessage());
    try std.testing.expectEqual(null_ptr, abi.fw_app_register(&reg, null));
    try std.testing.expectEqualStrings("app must not be nullptr", lastMessage());
    try std.testing.expectEqual(null_ptr, abi.fw_app_register(&reg, &no_vt));
    try std.testing.expectEqualStrings("app->vt must not be nullptr", lastMessage());
}

test "find: reports the index, none for an absent id, and guards its arguments" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 10, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);

    var index: i16 = 5;
    try std.testing.expectEqual(ok, abi.fw_app_find(&reg, 10, &index));
    try std.testing.expectEqual(@as(i16, 0), index);
    try std.testing.expectEqual(ok, abi.fw_app_find(&reg, 11, &index));
    try std.testing.expectEqual(abi.none_index, index);
    try std.testing.expectEqual(null_ptr, abi.fw_app_find(null, 1, &index));
    try std.testing.expectEqual(null_ptr, abi.fw_app_find(&reg, 1, null));
}

test "launch: first focus enters, a re-tap is idempotent, a switch leaves then enters" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var a1 = makeApp(&r1, 2, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &a1);

    try std.testing.expectEqual(ok, abi.fw_app_launch(&reg, 1));
    try std.testing.expectEqual(@as(u32, 1), r0.enter_calls);
    try std.testing.expectEqual(@as(u32, 0), r0.leave_calls);

    try std.testing.expectEqual(ok, abi.fw_app_launch(&reg, 1));
    try std.testing.expectEqual(@as(u32, 1), r0.enter_calls);
    try std.testing.expectEqual(@as(u32, 0), r0.leave_calls);

    try std.testing.expectEqual(ok, abi.fw_app_launch(&reg, 2));
    try std.testing.expectEqual(@as(u32, 1), r0.leave_calls);
    try std.testing.expectEqual(@as(u32, 1), r1.enter_calls);

    var active: ?*abi.App = null;
    try std.testing.expectEqual(ok, abi.fw_app_active(&reg, &active));
    try std.testing.expectEqual(@as(u16, 2), active.?.id);
}

test "launch: an unknown id is not_found and leaves the focus alone" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_launch(&reg, 1);

    try std.testing.expectEqual(not_found, abi.fw_app_launch(&reg, 99));
    var active: ?*abi.App = null;
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 1), active.?.id);
    try std.testing.expectEqual(null_ptr, abi.fw_app_launch(null, 1));
}

test "launch: NULL lifecycle callbacks are skipped" {
    var r0 = Recorder{};
    var rbare = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var abare = makeApp(&rbare, 2, &bare_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &abare);

    try std.testing.expectEqual(ok, abi.fw_app_launch(&reg, 2));
    try std.testing.expectEqual(@as(u32, 0), rbare.enter_calls);
    try std.testing.expectEqual(ok, abi.fw_app_launch(&reg, 1));
    try std.testing.expectEqual(@as(u32, 0), rbare.leave_calls);
    try std.testing.expectEqual(@as(u32, 1), r0.enter_calls);
}

test "active: reports null when nothing is focused and guards its arguments" {
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    var active: ?*abi.App = undefined;
    try std.testing.expectEqual(ok, abi.fw_app_active(&reg, &active));
    try std.testing.expect(active == null);
    try std.testing.expectEqual(null_ptr, abi.fw_app_active(null, &active));
    try std.testing.expectEqual(null_ptr, abi.fw_app_active(&reg, null));
}

test "route_input: nothing focused routes nothing, the focused app decides handled" {
    var r0 = Recorder{ .consume = true };
    var a0 = makeApp(&r0, 1, &full_vtable);
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &a0);

    var handled = true;
    try std.testing.expectEqual(ok, abi.fw_app_route_input(&reg, anyEvent(), &handled));
    try std.testing.expect(!handled);
    try std.testing.expectEqual(@as(u32, 0), r0.input_calls);

    _ = abi.fw_app_launch(&reg, 1);
    try std.testing.expectEqual(ok, abi.fw_app_route_input(&reg, anyEvent(), &handled));
    try std.testing.expect(handled);
    try std.testing.expectEqual(@as(u32, 1), r0.input_calls);
}

test "route_input: a NULL on_input leaves the event unhandled" {
    var rbare = Recorder{};
    var abare = makeApp(&rbare, 2, &bare_vtable);
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &abare);
    _ = abi.fw_app_launch(&reg, 2);

    var handled = true;
    try std.testing.expectEqual(ok, abi.fw_app_route_input(&reg, anyEvent(), &handled));
    try std.testing.expect(!handled);
}

test "route_input: guard order is reg, then the event, then out_handled" {
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    var handled = false;
    resetLog();
    try std.testing.expectEqual(null_ptr, abi.fw_app_route_input(null, anyEvent(), &handled));
    try std.testing.expectEqualStrings("reg must not be nullptr", lastMessage());
    try std.testing.expectEqual(null_ptr, abi.fw_app_route_input(&reg, null, &handled));
    try std.testing.expectEqualStrings("ev must not be nullptr", lastMessage());
    try std.testing.expectEqual(null_ptr, abi.fw_app_route_input(&reg, anyEvent(), null));
    try std.testing.expectEqualStrings("out_handled must not be nullptr", lastMessage());
}

test "tick and render: no focus is a no-op, the focused app fires, a NULL hook is skipped" {
    var r0 = Recorder{};
    var rbare = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var abare = makeApp(&rbare, 2, &bare_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &abare);

    try std.testing.expectEqual(ok, abi.fw_app_tick(&reg));
    try std.testing.expectEqual(ok, abi.fw_app_render(&reg));
    try std.testing.expectEqual(@as(u32, 0), r0.tick_calls);

    _ = abi.fw_app_launch(&reg, 1);
    try std.testing.expectEqual(ok, abi.fw_app_tick(&reg));
    try std.testing.expectEqual(ok, abi.fw_app_render(&reg));
    try std.testing.expectEqual(@as(u32, 1), r0.tick_calls);
    try std.testing.expectEqual(@as(u32, 1), r0.render_calls);

    _ = abi.fw_app_launch(&reg, 2);
    try std.testing.expectEqual(ok, abi.fw_app_tick(&reg));
    try std.testing.expectEqual(ok, abi.fw_app_render(&reg));
    try std.testing.expectEqual(@as(u32, 0), rbare.tick_calls);
    try std.testing.expectEqual(@as(u32, 0), rbare.render_calls);

    try std.testing.expectEqual(null_ptr, abi.fw_app_tick(null));
    try std.testing.expectEqual(null_ptr, abi.fw_app_render(null));
}

test "count and at: enumeration, the range guard and the argument guards" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var a0 = makeApp(&r0, 10, &full_vtable);
    var a1 = makeApp(&r1, 20, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &a1);

    var count: u16 = 99;
    try std.testing.expectEqual(ok, abi.fw_app_count(&reg, &count));
    try std.testing.expectEqual(@as(u16, 2), count);

    var app: ?*abi.App = null;
    try std.testing.expectEqual(ok, abi.fw_app_at(&reg, 1, &app));
    try std.testing.expectEqual(@as(u16, 20), app.?.id);
    try std.testing.expectEqual(out_of_range, abi.fw_app_at(&reg, 2, &app));
    try std.testing.expectEqual(null_ptr, abi.fw_app_count(&reg, null));
    try std.testing.expectEqual(null_ptr, abi.fw_app_at(&reg, 0, null));
    try std.testing.expectEqual(null_ptr, abi.fw_app_at(null, 0, &app));
}

test "find: a NULL registry slot is skipped rather than dereferenced" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var slots: [2]?*abi.App = .{ null, &a0 };
    var reg = abi.Registry{ .apps = &slots, .cap = 2, .count = 2, .active = abi.none_index };

    var index: i16 = 0;
    try std.testing.expectEqual(ok, abi.fw_app_find(&reg, 1, &index));
    try std.testing.expectEqual(@as(i16, 1), index);
    try std.testing.expectEqual(ok, abi.fw_app_find(&reg, 7, &index));
    try std.testing.expectEqual(abi.none_index, index);
}

test "launch: a NULL outgoing slot skips on_leave and still enters the target" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var slots: [2]?*abi.App = .{ null, &a0 };
    var reg = abi.Registry{ .apps = &slots, .cap = 2, .count = 2, .active = 0 };

    try std.testing.expectEqual(ok, abi.fw_app_launch(&reg, 1));
    try std.testing.expectEqual(@as(i16, 1), reg.active);
    try std.testing.expectEqual(@as(u32, 1), r0.enter_calls);
}

test "route, tick and render: a NULL focused slot does nothing" {
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{ .apps = &slots, .cap = 1, .count = 1, .active = 0 };

    var handled = true;
    try std.testing.expectEqual(ok, abi.fw_app_route_input(&reg, anyEvent(), &handled));
    try std.testing.expect(!handled);
    try std.testing.expectEqual(ok, abi.fw_app_tick(&reg));
    try std.testing.expectEqual(ok, abi.fw_app_render(&reg));
}

test "nav_init: binds the trail and rejects a zero capacity" {
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    var trail: [2]u16 = .{ 0, 0 };
    var nav = abi.Nav{};

    try std.testing.expectEqual(ok, abi.fw_app_nav_init(&nav, &reg, &trail, 2));
    try std.testing.expectEqual(@as(u16, 0), nav.depth);
    try std.testing.expectEqual(@as(u16, 2), nav.cap);
    try std.testing.expectEqual(invalid_arg, abi.fw_app_nav_init(&nav, &reg, &trail, 0));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_init(null, &reg, &trail, 1));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_init(&nav, null, &trail, 1));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_init(&nav, &reg, null, 1));
}

test "nav: first go pushes nothing, a switch pushes, back pops, a re-tap pushes nothing" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var r2 = Recorder{};
    var a0 = makeApp(&r0, 10, &full_vtable);
    var a1 = makeApp(&r1, 20, &full_vtable);
    var a2 = makeApp(&r2, 30, &full_vtable);
    var slots: [3]?*abi.App = .{ null, null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 3);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &a1);
    _ = abi.fw_app_register(&reg, &a2);
    var trail: [4]u16 = .{ 0, 0, 0, 0 };
    var nav = abi.Nav{};
    _ = abi.fw_app_nav_init(&nav, &reg, &trail, 4);

    var depth: u16 = 99;
    var active: ?*abi.App = null;
    try std.testing.expectEqual(ok, abi.fw_app_nav_go_index(&nav, 0));
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 10), active.?.id);
    _ = abi.fw_app_nav_depth(&nav, &depth);
    try std.testing.expectEqual(@as(u16, 0), depth);

    try std.testing.expectEqual(ok, abi.fw_app_nav_go_index(&nav, 1));
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 20), active.?.id);
    _ = abi.fw_app_nav_depth(&nav, &depth);
    try std.testing.expectEqual(@as(u16, 1), depth);
    try std.testing.expectEqual(@as(u32, 1), r0.leave_calls);
    try std.testing.expectEqual(@as(u32, 1), r1.enter_calls);

    var popped = false;
    try std.testing.expectEqual(ok, abi.fw_app_nav_back(&nav, &popped));
    try std.testing.expect(popped);
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 10), active.?.id);
    _ = abi.fw_app_nav_depth(&nav, &depth);
    try std.testing.expectEqual(@as(u16, 0), depth);
    try std.testing.expectEqual(@as(u32, 2), r0.enter_calls);

    try std.testing.expectEqual(ok, abi.fw_app_nav_go_index(&nav, 0));
    _ = abi.fw_app_nav_depth(&nav, &depth);
    try std.testing.expectEqual(@as(u16, 0), depth);
    try std.testing.expectEqual(@as(u32, 2), r0.enter_calls);

    popped = true;
    try std.testing.expectEqual(ok, abi.fw_app_nav_back(&nav, &popped));
    try std.testing.expect(!popped);

    try std.testing.expectEqual(out_of_range, abi.fw_app_nav_go_index(&nav, 9));
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 10), active.?.id);
}

test "nav_go_index: a valid index whose slot is NULL is rejected" {
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{ .apps = &slots, .cap = 1, .count = 1, .active = abi.none_index };
    var trail: [1]u16 = .{0};
    var nav = abi.Nav{};
    _ = abi.fw_app_nav_init(&nav, &reg, &trail, 1);

    resetLog();
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_go_index(&nav, 0));
    try std.testing.expectEqualStrings("registry slot at idx must not be nullptr", lastMessage());
}

test "nav_go: a full trail refuses the switch and leaves the focus unchanged" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var a0 = makeApp(&r0, 100, &full_vtable);
    var a1 = makeApp(&r1, 200, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &a1);
    var trail: [1]u16 = .{0};
    var nav = abi.Nav{};
    _ = abi.fw_app_nav_init(&nav, &reg, &trail, 1);

    try std.testing.expectEqual(ok, abi.fw_app_nav_go_index(&nav, 0));
    try std.testing.expectEqual(ok, abi.fw_app_nav_go_index(&nav, 1));
    try std.testing.expectEqual(no_mem, abi.fw_app_nav_go_index(&nav, 0));
    var active: ?*abi.App = null;
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 200), active.?.id);
}

test "nav: every entry rejects a NULL nav and a NULL registry" {
    var bad = abi.Nav{ .reg = null };
    var popped = false;
    var depth: u16 = 0;
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_go_index(null, 0));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_go_index(&bad, 0));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_go(null, 0));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_go(&bad, 0));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_back(null, &popped));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_back(&bad, &popped));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_depth(null, &depth));
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_depth(&bad, null));
}

test "nav_go: a failing launch is forwarded and pushes nothing" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    var trail: [2]u16 = .{ 0, 0 };
    var nav = abi.Nav{};
    _ = abi.fw_app_nav_init(&nav, &reg, &trail, 2);

    try std.testing.expectEqual(not_found, abi.fw_app_nav_go(&nav, 99));
    var depth: u16 = 99;
    _ = abi.fw_app_nav_depth(&nav, &depth);
    try std.testing.expectEqual(@as(u16, 0), depth);
    var active: ?*abi.App = &a0;
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expect(active == null);
}

test "nav_back: a trail entry that no longer resolves forwards not_found intact" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);

    var trail: [1]u16 = .{77}; // never registered
    var nav = abi.Nav{ .reg = &reg, .stack = &trail, .cap = 1, .depth = 1 };
    var popped = true;
    try std.testing.expectEqual(not_found, abi.fw_app_nav_back(&nav, &popped));
    try std.testing.expect(!popped);
    try std.testing.expectEqual(@as(u16, 1), nav.depth);
}

test "nav_back: out_popped is guarded before the depth is read" {
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    var trail: [1]u16 = .{0};
    var nav = abi.Nav{};
    _ = abi.fw_app_nav_init(&nav, &reg, &trail, 1);
    resetLog();
    try std.testing.expectEqual(null_ptr, abi.fw_app_nav_back(&nav, null));
    try std.testing.expectEqualStrings("out_popped must not be nullptr", lastMessage());
}

test "state: unmounted, background and foreground are derived from the registry" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var a1 = makeApp(&r1, 2, &full_vtable);
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &a1);

    var state: abi.AppState = .foreground;
    try std.testing.expectEqual(ok, abi.fw_app_state(&reg, 99, &state));
    try std.testing.expectEqual(abi.AppState.unmounted, state);
    try std.testing.expectEqual(ok, abi.fw_app_state(&reg, 1, &state));
    try std.testing.expectEqual(abi.AppState.background, state);

    _ = abi.fw_app_launch(&reg, 1);
    try std.testing.expectEqual(ok, abi.fw_app_state(&reg, 1, &state));
    try std.testing.expectEqual(abi.AppState.foreground, state);
    try std.testing.expectEqual(ok, abi.fw_app_state(&reg, 2, &state));
    try std.testing.expectEqual(abi.AppState.background, state);

    _ = abi.fw_app_launch(&reg, 2);
    try std.testing.expectEqual(ok, abi.fw_app_state(&reg, 2, &state));
    try std.testing.expectEqual(abi.AppState.foreground, state);
    try std.testing.expectEqual(ok, abi.fw_app_state(&reg, 1, &state));
    try std.testing.expectEqual(abi.AppState.background, state);

    try std.testing.expectEqual(null_ptr, abi.fw_app_state(null, 1, &state));
    try std.testing.expectEqual(null_ptr, abi.fw_app_state(&reg, 1, null));
}

test "uninstall: an unknown id is not_found and a core app is refused" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable); // core: removable stays false
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);

    try std.testing.expectEqual(not_found, abi.fw_app_uninstall(&reg, 99));
    try std.testing.expectEqual(not_supported, abi.fw_app_uninstall(&reg, 1));
    try std.testing.expectEqual(@as(u32, 0), r0.deinit_calls);
    try std.testing.expectEqual(@as(u16, 1), reg.count);
    try std.testing.expectEqual(null_ptr, abi.fw_app_uninstall(null, 1));
}

test "uninstall: the focused app is busy until the chrome navigates away" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 2, &full_vtable);
    a0.removable = true;
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_launch(&reg, 2);

    try std.testing.expectEqual(busy, abi.fw_app_uninstall(&reg, 2));
    try std.testing.expectEqual(@as(u32, 0), r0.deinit_calls);
    try std.testing.expectEqual(@as(u16, 1), reg.count);
}

test "uninstall: a removable app before the focus compacts and fixes the focus up" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var r2 = Recorder{};
    var r3 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable); // core
    var a1 = makeApp(&r1, 2, &full_vtable);
    var a2 = makeApp(&r2, 3, &full_vtable);
    var a3 = makeApp(&r3, 4, &full_vtable);
    a1.removable = true;
    a2.removable = true;
    a3.removable = true;
    var slots: [4]?*abi.App = .{ null, null, null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 4);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &a1);
    _ = abi.fw_app_register(&reg, &a2);
    _ = abi.fw_app_register(&reg, &a3);

    _ = abi.fw_app_launch(&reg, 4); // active = index 3
    try std.testing.expectEqual(ok, abi.fw_app_uninstall(&reg, 2));
    try std.testing.expectEqual(@as(u32, 1), r1.deinit_calls);
    try std.testing.expect(!a1.initialized);
    try std.testing.expectEqual(@as(u16, 3), reg.count);

    var state: abi.AppState = .foreground;
    _ = abi.fw_app_state(&reg, 2, &state);
    try std.testing.expectEqual(abi.AppState.unmounted, state);
    var active: ?*abi.App = null;
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 4), active.?.id);
    _ = abi.fw_app_state(&reg, 4, &state);
    try std.testing.expectEqual(abi.AppState.foreground, state);
}

test "uninstall: removing the tail leaves an earlier focus untouched" {
    var r0 = Recorder{};
    var r1 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    var a1 = makeApp(&r1, 2, &full_vtable);
    a1.removable = true;
    var slots: [2]?*abi.App = .{ null, null };
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 2);
    _ = abi.fw_app_register(&reg, &a0);
    _ = abi.fw_app_register(&reg, &a1);
    _ = abi.fw_app_launch(&reg, 1); // active = index 0

    try std.testing.expectEqual(ok, abi.fw_app_uninstall(&reg, 2));
    try std.testing.expectEqual(@as(u16, 1), reg.count);
    var active: ?*abi.App = null;
    _ = abi.fw_app_active(&reg, &active);
    try std.testing.expectEqual(@as(u16, 1), active.?.id);
}

test "uninstall: a removable app with no deinit unmounts cleanly" {
    var rbare = Recorder{};
    var abare = makeApp(&rbare, 5, &bare_vtable);
    abare.removable = true;
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &abare);

    try std.testing.expectEqual(ok, abi.fw_app_uninstall(&reg, 5));
    try std.testing.expectEqual(@as(u32, 0), rbare.deinit_calls);
    try std.testing.expectEqual(@as(u16, 0), reg.count);
}

test "uninstall: with no focus at all the active index stays none" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 7, &full_vtable);
    a0.removable = true;
    var slots: [1]?*abi.App = .{null};
    var reg = abi.Registry{};
    _ = abi.fw_app_registry_init(&reg, &slots, 1);
    _ = abi.fw_app_register(&reg, &a0);

    try std.testing.expectEqual(ok, abi.fw_app_uninstall(&reg, 7));
    try std.testing.expectEqual(@as(u16, 0), reg.count);
    try std.testing.expectEqual(abi.none_index, reg.active);
}

test "uninstall: a NULL registry slot is reported rather than dereferenced" {
    var r0 = Recorder{};
    var a0 = makeApp(&r0, 1, &full_vtable);
    a0.removable = true;
    var slots: [2]?*abi.App = .{ &a0, null };
    var reg = abi.Registry{ .apps = &slots, .cap = 2, .count = 2, .active = abi.none_index };

    // The live app still uninstalls; the NULL neighbour is simply never matched.
    try std.testing.expectEqual(ok, abi.fw_app_uninstall(&reg, 1));
    try std.testing.expectEqual(@as(u16, 1), reg.count);
    try std.testing.expectEqual(not_found, abi.fw_app_uninstall(&reg, 1));
}

test "ABI layouts match the published C structs" {
    const word = @sizeOf(usize);
    try std.testing.expectEqual(7 * word, @sizeOf(abi.Vtable));
    try std.testing.expectEqual(2 * word, @offsetOf(abi.App, "id"));
    try std.testing.expectEqual(word + 4, @offsetOf(abi.Registry, "active"));
    try std.testing.expectEqual(2 * word + 2, @offsetOf(abi.Nav, "depth"));
    try std.testing.expectEqual(@as(u16, 0x504), @backingInt(abi.AppError.null_ptr));
    try std.testing.expectEqual(@as(u16, 0x408), @backingInt(abi.AppError.conflict));
    try std.testing.expectEqual(@as(u16, 0x109), @backingInt(abi.AppError.busy));
    try std.testing.expectEqual(@as(i16, -1), abi.none_index);
}
