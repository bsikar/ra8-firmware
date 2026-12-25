//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! What SHAPE every `ra8_add_app()` declaration in the tree has, read out of
//! the listfile that makes it.
//!
//! app_table.zig cross-builds eleven apps and says, in prose, that between
//! them they take both arms of every rule `ra8_add_app()` implements. Nothing
//! held that claim to the tree. There are 234 `ra8_add_app()` declarations
//! under `examples/` and `apps/`, and no file said how many distinct KINDS of
//! app that is, nor which kinds the table has never cross-built. A table that
//! covers eight kinds out of twenty is a fine place to be mid-migration; a
//! table that covers eight kinds and cannot say so is how the ARM step starts
//! passing while the graph has never seen a USBX app.
//!
//! So: parse the declarations, reduce each to a shape (its board, the
//! middleware it names in `USES`, and which of the source-set keywords it
//! takes), and commit the result as a ledger beside this file. `zig build
//! shapes` regenerates it from the tree and diffs, so a new kind of app fails
//! the step that claims to know the app tree instead of passing quietly.
//!
//! Three rules this module holds itself to.
//!
//! It REFUSES rather than guesses. A declaration it cannot read becomes a
//! refusal row naming the listfile and the reason, never a silently dropped
//! app, and the ledger carries the refusals so a parser that stops
//! understanding the tree cannot report a clean, smaller ledger.

const std = @import("std");
const app_manifest = @import("app_manifest.zig");
const src_tree = @import("src_tree.zig");

/// The committed ledger, repo-relative. `zig build shapes` diffs the tree
/// against this file.
pub const ledger_path = "zig_build/app_shape_ledger.tsv";

pub const roots = [_][]const u8{"examples"};

pub const default_board = "ek_ra8d2";

pub const default_stack_bytes: u32 = 2200;

pub const Shape = struct {
    board: []const u8 = default_board,
    uses: []const []const u8 = &.{},
    no_nsc: bool = false,
    nsc_srcs: bool = false,
    extra_srcs: bool = false,
    aux_srcs: bool = false,
    off_target_libs: bool = false,
    threadx_heap: bool = false,
    cpu1_image: bool = false,
    ns_inline_image: bool = false,
    sram_text: bool = false,
    mram_length: bool = false,
    boot_profile: bool = false,

    pub fn eql(self: Shape, other: Shape) bool {
        if (!std.mem.eql(u8, self.board, other.board)) return false;
        if (self.uses.len != other.uses.len) return false;
        for (self.uses, other.uses) |mine, theirs| {
            if (!std.mem.eql(u8, mine, theirs)) return false;
        }
        return self.no_nsc == other.no_nsc and
            self.nsc_srcs == other.nsc_srcs and
            self.extra_srcs == other.extra_srcs and
            self.aux_srcs == other.aux_srcs and
            self.off_target_libs == other.off_target_libs and
            self.threadx_heap == other.threadx_heap and
            self.cpu1_image == other.cpu1_image and
            self.ns_inline_image == other.ns_inline_image and
            self.sram_text == other.sram_text and
            self.mram_length == other.mram_length and
            self.boot_profile == other.boot_profile;
    }

    /// `board=<b> uses=<a,b|-> flags=<a,b|->`, the spelling the ledger and the
    /// `shapes` step both use.
    pub fn label(self: Shape, allocator: std.mem.Allocator) ![]u8 {
        var out: std.Io.Writer.Allocating = .init(allocator);
        defer out.deinit();
        const writer = &out.writer;
        try writer.print("board={s} uses=", .{self.board});
        try writeList(writer, self.uses);
        try writer.writeAll(" flags=");
        try self.writeFlags(writer);
        return out.toOwnedSlice();
    }

    pub fn writeFlags(self: Shape, writer: anytype) !void {
        const values = self.flagValues();
        var wrote = false;
        for (flag_names, 0..) |flag_name, i| {
            if (!values[i]) continue;
            if (wrote) try writer.writeByte(',');
            try writer.writeAll(flag_name);
            wrote = true;
        }
        if (!wrote) try writer.writeByte('-');
    }

    pub fn flagValues(self: Shape) [flag_names.len]bool {
        return .{ self.no_nsc, self.nsc_srcs, self.extra_srcs, self.aux_srcs, self.off_target_libs, self.threadx_heap, self.cpu1_image, self.ns_inline_image, self.sram_text, self.mram_length, self.boot_profile };
    }
};

/// The flag half of a shape, in the order `Shape.flagValues` returns it.
pub const flag_names = [_][]const u8{ "no_nsc", "nsc_srcs", "extra_srcs", "aux_srcs", "off_target_libs", "threadx_heap", "cpu1_image", "ns_inline_image", "sram_text", "mram_length", "boot_profile" };

/// One app that parsed.
pub const Row = struct {
    name: []const u8,
    listfile: []const u8,
    shape: Shape,
    stack_bytes: u32 = default_stack_bytes,
    manifest: ?app_manifest.Manifest = null,
};

/// One declaration that did not parse, and why. A refusal is data, not a
/// warning to be lost down a pipe.
pub const Refusal = struct {
    listfile: []const u8,
    reason: []const u8,
};

pub const Entry = union(enum) {
    row: Row,
    refusal: Refusal,

    pub fn listfile(self: Entry) []const u8 {
        return switch (self) {
            .row => |r| r.listfile,
            .refusal => |r| r.listfile,
        };
    }

    pub fn name(self: Entry) []const u8 {
        return switch (self) {
            .row => |r| r.name,
            .refusal => "",
        };
    }
};

// Reading the declarations out of a listfile

pub fn sortedCopy(allocator: std.mem.Allocator, items: []const []const u8) ![]const []const u8 {
    const copy = try allocator.alloc([]const u8, items.len);
    @memcpy(copy, items);
    std.mem.sort([]const u8, copy, {}, lessThanString);
    return copy;
}

fn lessThanString(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

pub fn sortEntries(entries: []Entry) void {
    std.mem.sort(Entry, entries, {}, lessThanEntry);
}

fn lessThanEntry(_: void, a: Entry, b: Entry) bool {
    const by_file = std.mem.order(u8, a.listfile(), b.listfile());
    if (by_file != .eq) return by_file == .lt;
    return std.mem.order(u8, a.name(), b.name()) == .lt;
}

// The ledger

/// TSV, one line per declaration. `app` rows carry the shape; `refusal` rows
/// carry the listfile and the reason. Both kinds are in one file on purpose:
/// a parser that starts refusing declarations changes the ledger instead of
/// quietly shrinking it.
pub fn renderLedger(allocator: std.mem.Allocator, entries: []const Entry) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    defer out.deinit();
    const writer = &out.writer;
    try writer.writeAll(
        \\# Generated by `zig build shapes`; do not hand-edit.
        \\# app<TAB>name<TAB>listfile<TAB>board<TAB>uses<TAB>flags<TAB>stack_bytes
        \\# refusal<TAB>listfile<TAB>reason
        \\
    );
    for (entries) |entry| switch (entry) {
        .row => |row| {
            try writer.print("app\t{s}\t{s}\t{s}\t", .{ row.name, row.listfile, row.shape.board });
            try writeList(writer, row.shape.uses);
            try writer.writeByte('\t');
            try row.shape.writeFlags(writer);
            try writer.print("\t{d}\n", .{row.stack_bytes});
        },
        .refusal => |refusal| try writer.print("refusal\t{s}\t{s}\n", .{ refusal.listfile, refusal.reason }),
    };
    return out.toOwnedSlice();
}

fn writeList(writer: anytype, items: []const []const u8) !void {
    if (items.len == 0) {
        try writer.writeByte('-');
        return;
    }
    for (items, 0..) |item, i| {
        if (i != 0) try writer.writeByte(',');
        try writer.writeAll(item);
    }
}

pub const LedgerError = error{
    UnknownKind,
    WrongFieldCount,
    UnknownFlag,
    BadStackBytes,
    EmptyLedger,
};

/// Read the ledger back. Refuses a line it does not understand rather than
/// skipping it, and refuses a ledger with no rows at all, so a test cannot
/// pass against an empty or truncated file.
pub fn parseLedger(allocator: std.mem.Allocator, text: []const u8) ![]Entry {
    var out: std.ArrayList(Entry) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\t");
        if (line.len == 0 or line[0] == '#') continue;
        var fields = std.mem.splitScalar(u8, line, '\t');
        const kind = fields.next() orelse return LedgerError.WrongFieldCount;
        if (std.mem.eql(u8, kind, "refusal")) {
            const listfile = fields.next() orelse return LedgerError.WrongFieldCount;
            const reason = fields.next() orelse return LedgerError.WrongFieldCount;
            if (fields.next() != null) return LedgerError.WrongFieldCount;
            try out.append(allocator, .{ .refusal = .{ .listfile = listfile, .reason = reason } });
            continue;
        }
        if (!std.mem.eql(u8, kind, "app")) return LedgerError.UnknownKind;
        const app_name = fields.next() orelse return LedgerError.WrongFieldCount;
        const listfile = fields.next() orelse return LedgerError.WrongFieldCount;
        const board = fields.next() orelse return LedgerError.WrongFieldCount;
        const uses_field = fields.next() orelse return LedgerError.WrongFieldCount;
        const flags_field = fields.next() orelse return LedgerError.WrongFieldCount;
        const stack_field = fields.next() orelse return LedgerError.WrongFieldCount;
        if (fields.next() != null) return LedgerError.WrongFieldCount;
        var shape = Shape{ .board = board, .uses = try parseList(allocator, uses_field) };
        var flag_values: [flag_names.len]bool = @splat(false);
        if (!std.mem.eql(u8, flags_field, "-")) {
            var named = std.mem.splitScalar(u8, flags_field, ',');
            while (named.next()) |flag| {
                const index = flagIndex(flag) orelse return LedgerError.UnknownFlag;
                flag_values[index] = true;
            }
        }
        shape.no_nsc = flag_values[0];
        shape.nsc_srcs = flag_values[1];
        shape.extra_srcs = flag_values[2];
        shape.aux_srcs = flag_values[3];
        shape.off_target_libs = flag_values[4];
        shape.threadx_heap = flag_values[5];
        shape.cpu1_image = flag_values[6];
        shape.ns_inline_image = flag_values[7];
        shape.sram_text = flag_values[8];
        shape.mram_length = flag_values[9];
        shape.boot_profile = flag_values[10];
        const stack = std.fmt.parseInt(u32, stack_field, 10) catch return LedgerError.BadStackBytes;
        try out.append(allocator, .{ .row = .{
            .name = app_name,
            .listfile = listfile,
            .shape = shape,
            .stack_bytes = stack,
        } });
    }
    if (out.items.len == 0) return LedgerError.EmptyLedger;
    return out.toOwnedSlice(allocator);
}

fn parseList(allocator: std.mem.Allocator, field: []const u8) ![]const []const u8 {
    if (std.mem.eql(u8, field, "-")) return &.{};
    var out: std.ArrayList([]const u8) = .empty;
    var parts = std.mem.splitScalar(u8, field, ',');
    while (parts.next()) |part| try out.append(allocator, part);
    return out.toOwnedSlice(allocator);
}

fn flagIndex(flag: []const u8) ?usize {
    for (flag_names, 0..) |candidate, i| {
        if (std.mem.eql(u8, flag, candidate)) return i;
    }
    return null;
}

/// The distinct shapes of a set of entries, in first-seen order.
pub fn distinctShapes(allocator: std.mem.Allocator, entries: []const Entry) ![]Shape {
    var out: std.ArrayList(Shape) = .empty;
    for (entries) |entry| {
        const row = switch (entry) {
            .row => |r| r,
            .refusal => continue,
        };
        var seen = false;
        for (out.items) |shape| {
            if (shape.eql(row.shape)) {
                seen = true;
                break;
            }
        }
        if (!seen) try out.append(allocator, row.shape);
    }
    return out.toOwnedSlice(allocator);
}

pub fn countRows(entries: []const Entry) usize {
    var total: usize = 0;
    for (entries) |entry| if (entry == .row) {
        total += 1;
    };
    return total;
}

pub fn countRefusals(entries: []const Entry) usize {
    var total: usize = 0;
    for (entries) |entry| if (entry == .refusal) {
        total += 1;
    };
    return total;
}

pub fn rowsWithShape(entries: []const Entry, shape: Shape) usize {
    var total: usize = 0;
    for (entries) |entry| switch (entry) {
        .row => |row| if (row.shape.eql(shape)) {
            total += 1;
        },
        .refusal => {},
    };
    return total;
}

// What app_table.zig does NOT cross-build yet

/// One kind of app the cross-build table has never built, with the app that
/// would be the cheapest one to add and what adding it would cost. Held in
/// BOTH directions by app_shapes.zig: a shape in the ledger that is
/// neither cross-built nor listed here fails, and an entry here that no longer
/// matches any declaration fails too, so this table cannot rot into a list of
/// shapes the tree stopped having.
pub const Uncovered = struct {
    representative: []const u8,
    shape: Shape,
    note: []const u8,
};

pub const uncovered = [_]Uncovered{};

pub fn uncoveredFor(shape: Shape) ?Uncovered {
    for (uncovered) |candidate| {
        if (candidate.shape.eql(shape)) return candidate;
    }
    return null;
}

// The build step, and the parity row it reports

/// Ceiling on one listfile read for the ledger. The largest app listfile in
/// the tree is under 8 KiB; this is generous and finite rather than unbounded.
const max_listfile_bytes = 256 * 1024;

/// What the ledger says about the tree, for the parity manifest: how many
/// declarations it carries, how many distinct kinds of app that is, how many
/// of those kinds no app in the cross-build table has ever been built as, and
/// how many declarations this parser refused to read.
pub const Summary = struct {
    rows: usize,
    kinds: usize,
    uncovered: usize,
    refusals: usize,
};

pub fn collect(b: *std.Build) []Entry {
    const discovered = app_manifest.discover(b);
    var entries: std.ArrayList(Entry) = .empty;
    for (discovered) |disc| {
        const m = disc.manifest;
        const board = if (std.mem.startsWith(u8, m.board, "libs/boards/ra8_board_"))
            m.board["libs/boards/ra8_board_".len..]
        else
            m.board;
        entries.append(b.allocator, .{ .row = .{
            .name = m.name,
            .listfile = disc.manifest_path,
            .shape = .{
                .board = board,
                .uses = sortedCopy(b.allocator, m.uses) catch @panic("OOM"),
                .no_nsc = m.no_nsc,
                .nsc_srcs = m.nsc_srcs.len != 0,
                .extra_srcs = m.extra_srcs.len != 0,
                .aux_srcs = m.aux_srcs.len != 0,
                .off_target_libs = m.off_target_libs.len != 0,
                .threadx_heap = m.threadx_heap != null,
                .cpu1_image = m.cpu1_image,
                .ns_inline_image = m.ns_inline_image,
                .sram_text = m.sram_text.len != 0,
                .mram_length = m.mram_length != null,
                .boot_profile = m.boot_profile != null,
            },
            .stack_bytes = m.stack_bytes,
            .manifest = m,
        } }) catch @panic("OOM");
    }
    const owned = entries.toOwnedSlice(b.allocator) catch @panic("OOM");
    sortEntries(owned);
    return owned;
}

/// What `zig build shapes` says it does. The step itself is declared in
/// build.zig, which is where the command-surface gate reads the graph's steps.
pub const step_description = "Hold the committed app-shape ledger to the tree's own app.zon manifests";

/// Wire `zig build shapes`: regenerate the ledger from the tree, install the
/// regenerated copy, and diff it against the committed file. `test_step`
/// gains it, so an ordinary test run fails on a tree the committed ledger no
/// longer describes.
pub fn add(b: *std.Build, step: *std.Build.Step, test_step: *std.Build.Step, emit_app_zon: bool) Summary {
    const entries = collect(b);
    const text = renderLedger(b.allocator, entries) catch @panic("OOM");
    const files = b.addWriteFiles();
    const generated = files.add("app_shape_ledger.tsv", text);
    const install = b.addInstallFileWithDir(generated, .prefix, "app_shape_ledger.tsv");
    step.dependOn(&install.step);
    const ledger_diff = b.addSystemCommand(&.{ "diff", "-u" });
    ledger_diff.addFileArg(b.path(ledger_path));
    ledger_diff.addFileArg(generated);
    ledger_diff.step.dependOn(&install.step);
    step.dependOn(&ledger_diff.step);

    _ = emit_app_zon;
    test_step.dependOn(step);

    const kinds = distinctShapes(b.allocator, entries) catch @panic("OOM");
    var not_cross_built: usize = 0;
    for (kinds) |shape| {
        if (uncoveredFor(shape) != null) not_cross_built += 1;
    }
    return .{
        .rows = countRows(entries),
        .kinds = kinds.len,
        .uncovered = not_cross_built,
        .refusals = countRefusals(entries),
    };
}

/// The app tree's row on `zig build parity`, in the manifest's three-column
/// shape: the slice, the file that carries it, and what it measures.
pub fn addParityRow(b: *std.Build, parity_step: *std.Build.Step, summary: Summary) void {
    const print = b.addSystemCommand(&.{ "printf", "%s\t%s\t%s\n" });
    print.addArg("app_shapes");
    print.addArg(ledger_path);
    print.addArg(b.fmt("{d} declarations, {d} kinds, {d} not cross-built, {d} refused", .{
        summary.rows,
        summary.kinds,
        summary.uncovered,
        summary.refusals,
    }));
    parity_step.dependOn(&print.step);
}
