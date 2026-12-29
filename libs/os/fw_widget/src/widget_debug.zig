//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Debug-only widget tree channel. Applications register stable names and
//! readable state strings against caller-owned widgets. A successful panel
//! compose publishes a bounded, flat snapshot that an emulator can read from
//! the exported `fw_widget_debug_tree` symbol.

/// Widget layout mirrored for this standalone channel module. The panel
/// membrane verifies its size and offsets against the library's shared type.
pub const SnapshotWidget = extern struct {
    vtable: ?*const anyopaque,
    context: ?*anyopaque,
    rect: Rect,
    fixed: i16,
    flex: u16,
    action_id: u16,
    refresh: u8,
    visible: bool,
    dirty: bool,
};

/// Geometry matching the published `fw_ui_rect` layout.
pub const Rect = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

/// Errors returned by this optional channel.
pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};

/// Fixed protocol dimensions. Names and state values are copied at registration
/// time so the emulator never follows a borrowed string pointer.
pub const limits = struct {
    /// Maximum number of registered widget identities.
    pub const registrations: usize = 64;
    /// Maximum records published in one screen, configured by the build.
    pub const records: usize = @import("build_options").widget_debug_record_cap;
    /// Bytes including the terminator in a widget name.
    pub const name_bytes: usize = 32;
    /// Bytes including the terminator in a widget kind.
    pub const kind_bytes: usize = 16;
    /// Bytes including the terminator in a widget state.
    pub const state_bytes: usize = 24;
    /// Maximum nested panel depth visited in one snapshot.
    pub const panel_depth: usize = 16;
};

/// Record encoding published to the emulator as one row in the current tree.
pub const Record = extern struct {
    name: [limits.name_bytes]u8,
    kind: [limits.kind_bytes]u8,
    state: [limits.state_bytes]u8,
    rect: Rect,
};

/// Exported channel header and the latest complete compose snapshot.
pub const Channel = extern struct {
    magic: u32,
    version: u16,
    count: u16,
    generation: u32,
    truncated: bool,
    reserved: [3]u8,
    records: [protocol.max_records]Record,
};

/// Magic identifying a valid widget-tree snapshot (`R8WT`).
pub const protocol = struct {
    pub const magic: u32 = 0x52385754;
    pub const version: u16 = 2;
    /// Maximum records reserved in the version 2 ABI payload.
    pub const max_records: usize = 256;
};

const Registration = struct {
    widget: *SnapshotWidget,
    name: [limits.name_bytes]u8,
    kind: [limits.kind_bytes]u8,
    state: [limits.state_bytes]u8,
};

var registered: [limits.registrations]Registration = undefined;
var registered_count: usize = 0;

/// Stable symbol for emulator memory inspection. Debug builds keep the
/// snapshot in zero-initialized SRAM so its generation starts deterministically.
pub export var fw_widget_debug_tree: Channel = .{
    .magic = 0,
    .version = 0,
    .count = 0,
    .generation = 0,
    .truncated = false,
    .reserved = @splat(0),
    .records = @splat(.{
        .name = @splat(0),
        .kind = @splat(0),
        .state = @splat(0),
        .rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    }),
};

/// Bounded child lookup supplied by the panel module, avoiding a dependency on
/// panel internals from this channel's protocol module.
pub const ChildrenFn = *const fn (*SnapshotWidget) ?[]SnapshotWidget;

/// Return a bounded slice up to the first NUL within `max_len` bytes, or `null`
/// if no terminator fits. Never reads past `max_len`.
fn boundedSpan(ptr: [*:0]const u8, max_len: usize) ?[]const u8 {
    for (0..max_len) |index| {
        if (ptr[index] == 0) return ptr[0..index];
    }
    return null;
}

/// Copy a bounded string slice into a NUL-terminated fixed buffer, rejecting
/// values without room for a terminator.
fn copyText(comptime size: usize, out: *[size]u8, text: []const u8) bool {
    out.* = @splat(0);
    if (text.len >= size) return false;
    @memcpy(out[0..text.len], text);
    return true;
}

fn find(widget: *SnapshotWidget) ?usize {
    for (registered[0..registered_count], 0..) |entry, index| {
        if (entry.widget == widget) return index;
    }
    return null;
}

/// Register or replace the stable name, kind, and initial state for a widget.
pub fn fw_widget_debug_register(
    widget: ?*SnapshotWidget,
    name: ?[*:0]const u8,
    kind: ?[*:0]const u8,
    state: ?[*:0]const u8,
) u16 {
    const instance = widget orelse return err.null_ptr;
    const widget_name = name orelse return err.null_ptr;
    const widget_kind = kind orelse return err.null_ptr;
    const widget_state = state orelse return err.null_ptr;

    var entry = Registration{
        .widget = instance,
        .name = undefined,
        .kind = undefined,
        .state = undefined,
    };
    const name_slice = boundedSpan(widget_name, limits.name_bytes) orelse return err.invalid_arg;
    const kind_slice = boundedSpan(widget_kind, limits.kind_bytes) orelse return err.invalid_arg;
    const state_slice = boundedSpan(widget_state, limits.state_bytes) orelse return err.invalid_arg;
    if (!copyText(limits.name_bytes, &entry.name, name_slice)) return err.invalid_arg;
    if (!copyText(limits.kind_bytes, &entry.kind, kind_slice)) return err.invalid_arg;
    if (!copyText(limits.state_bytes, &entry.state, state_slice)) return err.invalid_arg;

    if (find(instance)) |index| {
        registered[index] = entry;
        return err.ok;
    }
    if (registered_count == limits.registrations) return err.invalid_arg;
    registered[registered_count] = entry;
    registered_count += 1;
    return err.ok;
}

/// Replace a registered widget's current readable state (for example,
/// `pressed` or `checked`) before its next compose snapshot.
pub fn fw_widget_debug_set_state(
    widget: ?*SnapshotWidget,
    state: ?[*:0]const u8,
) u16 {
    const instance = widget orelse return err.null_ptr;
    const value = state orelse return err.null_ptr;
    const index = find(instance) orelse return err.invalid_arg;
    var next_state: [limits.state_bytes]u8 = @splat(0);
    const state_slice = boundedSpan(value, limits.state_bytes) orelse return err.invalid_arg;
    if (!copyText(limits.state_bytes, &next_state, state_slice)) return err.invalid_arg;
    registered[index].state = next_state;
    return err.ok;
}

/// Forget one widget identity, preserving registration order for the rest.
pub fn fw_widget_debug_unregister(widget: ?*SnapshotWidget) u16 {
    const instance = widget orelse return err.null_ptr;
    const index = find(instance) orelse return err.invalid_arg;
    for (index..registered_count - 1) |move| {
        registered[move] = registered[move + 1];
    }
    registered_count -= 1;
    return err.ok;
}

const Frame = struct {
    widgets: []SnapshotWidget,
    index: usize,
};

fn append(widget: *SnapshotWidget, count: *usize, truncated: *bool) void {
    if (count.* == limits.records) {
        truncated.* = true;
        return;
    }

    const default: [limits.name_bytes]u8 = @splat(0);
    var record: Record = .{
        .name = default,
        .kind = @splat(0),
        .state = @splat(0),
        .rect = widget.rect,
    };
    if (find(widget)) |index| {
        const entry = &registered[index];
        record.name = entry.name;
        record.kind = entry.kind;
        record.state = entry.state;
    }
    fw_widget_debug_tree.records[count.*] = record;
    count.* += 1;
}

/// Publish the visible tree after a compose. Child frames and the output are
/// fixed-capacity; overflow sets `truncated` instead of allocating or walking
/// beyond a known bound.
pub fn publish(root: *SnapshotWidget, child_fn: ChildrenFn) void {
    var count: usize = 0;
    var truncated = false;
    var frames: [limits.panel_depth]Frame = undefined;

    fw_widget_debug_tree.magic = 0;
    fw_widget_debug_tree.version = protocol.version;
    fw_widget_debug_tree.count = 0;
    fw_widget_debug_tree.generation +%= 1;
    fw_widget_debug_tree.truncated = false;
    fw_widget_debug_tree.reserved = @splat(0);

    if (root.visible) {
        append(root, &count, &truncated);
        if (child_fn(root)) |kids| {
            if (kids.len > 0) {
                frames[0] = .{ .widgets = kids, .index = 0 };
                var depth: usize = 1;
                while (depth > 0) {
                    if (count == limits.records) {
                        truncated = true;
                        break;
                    }
                    const frame = &frames[depth - 1];
                    if (frame.index == frame.widgets.len) {
                        depth -= 1;
                        continue;
                    }
                    const child = &frame.widgets[frame.index];
                    frame.index += 1;
                    if (!child.visible) continue;

                    append(child, &count, &truncated);
                    if (child_fn(child)) |grandchildren| {
                        if (grandchildren.len == 0) continue;
                        if (depth == limits.panel_depth) {
                            truncated = true;
                            continue;
                        }
                        frames[depth] = .{ .widgets = grandchildren, .index = 0 };
                        depth += 1;
                    }
                }
            }
        }
    }

    fw_widget_debug_tree.count = @intCast(count);
    fw_widget_debug_tree.truncated = truncated;
    fw_widget_debug_tree.magic = protocol.magic;
}

comptime {
    if (@sizeOf(Record) != limits.name_bytes + limits.kind_bytes + limits.state_bytes + @sizeOf(Rect)) {
        @compileError("Record layout");
    }
    if (@offsetOf(Channel, "records") != 16) @compileError("Channel records offset");
}
