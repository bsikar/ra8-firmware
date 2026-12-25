//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Command-surface parity checks between `build.zig` steps and `just/zig.just`
//! recipes and help entries.

const std = @import("std");

pub fn addSources(b: *std.Build, module: *std.Build.Module) void {
    module.addAnonymousImport("build_zig_source", .{ .root_source_file = b.path("build.zig") });
    module.addAnonymousImport("just_zig_source", .{ .root_source_file = b.path("just/zig.just") });
}

pub const Recipe = struct {
    name: []const u8,
    dispatch: ?[]const u8 = null,
    extra_args: bool = false,

    pub fn isPrivate(self: Recipe) bool {
        return self.name.len > 0 and self.name[0] == '_';
    }
};

pub fn declaredSteps(allocator: std.mem.Allocator, build_zig: []const u8) ![][]const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    errdefer names.deinit(allocator);
    const needle = "b.step(";
    var cursor: usize = 0;
    while (std.mem.indexOfPos(u8, build_zig, cursor, needle)) |hit| {
        var i = hit + needle.len;
        while (i < build_zig.len and std.ascii.isWhitespace(build_zig[i])) i += 1;
        if (i >= build_zig.len or build_zig[i] != '"') return error.UnparsableStepName;
        i += 1;
        const start = i;
        while (i < build_zig.len and build_zig[i] != '"') i += 1;
        if (i >= build_zig.len) return error.UnparsableStepName;
        try names.append(allocator, build_zig[start..i]);
        cursor = i + 1;
    }
    return names.toOwnedSlice(allocator);
}

pub fn parseRecipes(allocator: std.mem.Allocator, just_source: []const u8) ![]Recipe {
    var recipes: std.ArrayList(Recipe) = .empty;
    errdefer recipes.deinit(allocator);
    var lines = std.mem.splitScalar(u8, just_source, '\n');
    while (lines.next()) |line| {
        if (line.len == 0) continue;
        if (std.ascii.isWhitespace(line[0])) {
            if (recipes.items.len == 0 or std.mem.indexOf(u8, line, "${RA8_ZIG}") == null) continue;
            var tokens = std.mem.tokenizeAny(u8, line, " \t");
            _ = tokens.next() orelse continue;
            const verb = tokens.next() orelse continue;
            if (!std.mem.eql(u8, verb, "build")) continue;
            const r = &recipes.items[recipes.items.len - 1];
            r.dispatch = tokens.next() orelse "";
            r.extra_args = tokens.next() != null;
            continue;
        }
        if (line[0] == '#') continue;
        const name = leadingName(line);
        if (name.len == 0 or name.len + 1 > line.len or line[name.len] != ':') continue;
        if (name.len + 1 < line.len and line[name.len + 1] == '=') continue;
        try recipes.append(allocator, .{ .name = name });
    }
    return recipes.toOwnedSlice(allocator);
}

pub fn helpMenuEntries(allocator: std.mem.Allocator, just_source: []const u8) ![][]const u8 {
    var entries: std.ArrayList([]const u8) = .empty;
    errdefer entries.deinit(allocator);
    const needle = "just zig::";
    var cursor: usize = 0;
    while (std.mem.indexOfPos(u8, just_source, cursor, needle)) |hit| {
        var i = hit + needle.len;
        const start = i;
        while (i < just_source.len and isNameByte(just_source[i])) i += 1;
        if (i > start) try entries.append(allocator, just_source[start..i]);
        cursor = if (i > start) i else hit + needle.len;
    }
    return entries.toOwnedSlice(allocator);
}

fn containsStr(haystack: []const []const u8, needle: []const u8) bool {
    for (haystack) |item| if (std.mem.eql(u8, item, needle)) return true;
    return false;
}

pub fn stepsWithoutRecipe(allocator: std.mem.Allocator, steps: []const []const u8, recipes: []const Recipe) ![][]const u8 {
    var missing: std.ArrayList([]const u8) = .empty;
    errdefer missing.deinit(allocator);
    for (steps) |step| {
        var covered = false;
        for (recipes) |r| if (r.dispatch) |d| if (std.mem.eql(u8, d, step)) {
            covered = true;
        };
        if (!covered) try missing.append(allocator, step);
    }
    return missing.toOwnedSlice(allocator);
}

pub fn recipesWithUnknownStep(allocator: std.mem.Allocator, steps: []const []const u8, recipes: []const Recipe) ![][]const u8 {
    var unknown: std.ArrayList([]const u8) = .empty;
    errdefer unknown.deinit(allocator);
    for (recipes) |r| {
        const d = r.dispatch orelse continue;
        if (d.len == 0) continue;
        if (!containsStr(steps, d)) try unknown.append(allocator, r.name);
    }
    return unknown.toOwnedSlice(allocator);
}

pub fn recipesWithExtraArgs(allocator: std.mem.Allocator, recipes: []const Recipe) ![][]const u8 {
    var offenders: std.ArrayList([]const u8) = .empty;
    errdefer offenders.deinit(allocator);
    for (recipes) |r| if (r.extra_args) try offenders.append(allocator, r.name);
    return offenders.toOwnedSlice(allocator);
}

pub fn recipesMissingHelp(allocator: std.mem.Allocator, recipes: []const Recipe, entries: []const []const u8) ![][]const u8 {
    var missing: std.ArrayList([]const u8) = .empty;
    errdefer missing.deinit(allocator);
    for (recipes) |r| {
        if (r.isPrivate() or std.mem.eql(u8, r.name, "default")) continue;
        if (!containsStr(entries, r.name)) try missing.append(allocator, r.name);
    }
    return missing.toOwnedSlice(allocator);
}

pub fn helpEntriesWithoutRecipe(allocator: std.mem.Allocator, recipes: []const Recipe, entries: []const []const u8) ![][]const u8 {
    var stale: std.ArrayList([]const u8) = .empty;
    errdefer stale.deinit(allocator);
    for (entries) |entry| {
        var exists = false;
        for (recipes) |r| if (std.mem.eql(u8, r.name, entry)) {
            exists = true;
        };
        if (!exists) try stale.append(allocator, entry);
    }
    return stale.toOwnedSlice(allocator);
}

fn leadingName(line: []const u8) []const u8 {
    var i: usize = 0;
    while (i < line.len and isNameByte(line[i])) i += 1;
    return line[0..i];
}

fn isNameByte(byte: u8) bool {
    return std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '-';
}

const fixture_just =
    \\set working-directory := ".."
    \\export RA8_ZIG := env('RA8_ZIG', 'zig')
    \\default:
    \\    @echo "  just zig::build             Build the archives"
    \\    @echo "  just zig::test              Run every suite"
    \\    @echo "  just zig::clean             Remove the outputs"
    \\_zig:
    \\    #!/usr/bin/env bash
    \\    command -v "${RA8_ZIG}"
    \\build: _zig
    \\    "${RA8_ZIG}" build
    \\test: _zig
    \\    "${RA8_ZIG}" build test
    \\clean:
    \\    rm -rf zig-out .zig-cache
    \\
;

test "recipe parser reads dispatch, privacy and assignments apart" {
    const a = std.testing.allocator;
    const recipes = try parseRecipes(a, fixture_just);
    defer a.free(recipes);
    try std.testing.expectEqual(@as(usize, 5), recipes.len);
    try std.testing.expectEqual(@as(?[]const u8, null), recipes[0].dispatch);
    try std.testing.expect(recipes[1].isPrivate());
    try std.testing.expectEqual(@as(?[]const u8, null), recipes[1].dispatch);
    try std.testing.expectEqualStrings("", recipes[2].dispatch.?);
    try std.testing.expectEqualStrings("test", recipes[3].dispatch.?);
    try std.testing.expectEqual(@as(?[]const u8, null), recipes[4].dispatch);
    for (recipes) |r| try std.testing.expect(!r.extra_args);
}

test "step parser reads b.step declarations" {
    const a = std.testing.allocator;
    const source =
        \\    const test_step = b.step("test", "Run it");
        \\    const arm_step = b.step("arm", b.fmt("Cross-build {d} apps", .{n}));
        \\    const codecs_step = b.step(
        \\        "test-codecs",
        \\        "Run pure-Zig codec suites",
        \\    );
    ;
    const steps = try declaredSteps(a, source);
    defer a.free(steps);
    try std.testing.expectEqual(@as(usize, 3), steps.len);
    try std.testing.expectEqualStrings("test", steps[0]);
    try std.testing.expectEqualStrings("arm", steps[1]);
    try std.testing.expectEqualStrings("test-codecs", steps[2]);
}

test "steps and recipes drift detection works in both directions" {
    const a = std.testing.allocator;
    const recipes = try parseRecipes(a, fixture_just);
    defer a.free(recipes);

    const missing = try stepsWithoutRecipe(a, &.{ "test", "analysis" }, recipes);
    defer a.free(missing);
    try std.testing.expectEqual(@as(usize, 1), missing.len);
    try std.testing.expectEqualStrings("analysis", missing[0]);

    const unknown = try recipesWithUnknownStep(a, &.{"test-all"}, recipes);
    defer a.free(unknown);
    try std.testing.expectEqual(@as(usize, 1), unknown.len);
    try std.testing.expectEqualStrings("test", unknown[0]);

    const clean = try recipesWithUnknownStep(a, &.{"test"}, recipes);
    defer a.free(clean);
    try std.testing.expectEqual(@as(usize, 0), clean.len);
}

test "help menu parity works in both directions" {
    const a = std.testing.allocator;
    const recipes = try parseRecipes(a, fixture_just);
    defer a.free(recipes);
    const entries = try helpMenuEntries(a, fixture_just);
    defer a.free(entries);

    try std.testing.expectEqual(@as(usize, 3), entries.len);
    const listed = try recipesMissingHelp(a, recipes, entries);
    defer a.free(listed);
    try std.testing.expectEqual(@as(usize, 0), listed.len);
    const stale = try helpEntriesWithoutRecipe(a, recipes, entries);
    defer a.free(stale);
    try std.testing.expectEqual(@as(usize, 0), stale.len);

    const undoc = try recipesMissingHelp(a, recipes, &.{});
    defer a.free(undoc);
    try std.testing.expectEqual(@as(usize, 3), undoc.len);

    const extra = try helpEntriesWithoutRecipe(a, recipes, &.{"analysis"});
    defer a.free(extra);
    try std.testing.expectEqual(@as(usize, 1), extra.len);
    try std.testing.expectEqualStrings("analysis", extra[0]);
}

test "recipe with extra zig build args is flagged" {
    const a = std.testing.allocator;
    const recipes = try parseRecipes(a, "arm: _zig\n    \"${RA8_ZIG}\" build arm -Doptimize=ReleaseSmall\n");
    defer a.free(recipes);
    try std.testing.expectEqualStrings("arm", recipes[0].dispatch.?);
    const offenders = try recipesWithExtraArgs(a, recipes);
    defer a.free(offenders);
    try std.testing.expectEqual(@as(usize, 1), offenders.len);
}
