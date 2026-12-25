//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Product matrix and pin-list table shape for RA8D2 and RA8P1 (`RA8FW-1579`).
//! Port of `scripts/gen/pinout_model.py`.

const std = @import("std");

pub const dash = "\u{2014}";
pub const out_dir_rel = "docs/pinouts";

pub const Package = struct {
    code: []const u8,
    balls: u16,
    renesas: []const u8,
    jeita: []const u8,
    body: []const u8,
    sip: bool,
};

pub const packages = [_]Package{
    .{ .code = "AB", .balls = 224, .renesas = "PLBG0224JA-A", .jeita = "P-LFBGA224-11x11-0.65", .body = "11 mm x 11 mm, 0.65 mm pitch", .sip = false },
    .{ .code = "AC", .balls = 289, .renesas = "PLBG0289JA-A", .jeita = "P-LFBGA289-12x12-0.65", .body = "12 mm x 12 mm, 0.65 mm pitch", .sip = false },
    .{ .code = "AJ", .balls = 303, .renesas = "PLBG0303GA-A", .jeita = "P-LFBGA303-15x15-0.80", .body = "15 mm x 15 mm, 0.80 mm pitch", .sip = true },
};

pub fn getPackage(code: []const u8) ?Package {
    for (packages) |p| {
        if (std.mem.eql(u8, p.code, code)) return p;
    }
    return null;
}

pub const Group = struct {
    name: []const u8,
    slug: []const u8,
    pdf_rel: []const u8,
    doc_id: []const u8,
    std_table: []const u8,
    sip_table: []const u8,
    tagline: []const u8,
};

pub const groups = [2]Group{
    .{
        .name = "RA8D2",
        .slug = "ra8d2",
        .pdf_rel = "docs/reference/ra8d2-datasheet.pdf",
        .doc_id = "R01DS0493EJ",
        .std_table = "1.16",
        .sip_table = "1.17",
        .tagline = "Arm Cortex-M85 @ 1 GHz (+ Cortex-M33 @ 250 MHz on dual-core feature sets), graphics and Ethernet MCU",
    },
    .{
        .name = "RA8P1",
        .slug = "ra8p1",
        .pdf_rel = "docs/reference/ra8p1-datasheet.pdf",
        .doc_id = "R01DS0439EJ",
        .std_table = "1.17",
        .sip_table = "1.18",
        .tagline = "RA8D2 plus an Arm Ethos-U55 NPU; pin-compatible with the RA8D2 in every package",
    },
};

pub const Field = enum(usize) {
    power = 0,
    port = 1,
    exbus = 2,
    irq = 3,
    comms = 4,
    timer = 5,
    analog = 6,
    video = 7,

    pub fn name(self: Field) []const u8 {
        return switch (self) {
            .power => "power",
            .port => "port",
            .exbus => "exbus",
            .irq => "irq",
            .comms => "comms",
            .timer => "timer",
            .analog => "analog",
            .video => "video",
        };
    }

    pub fn heading(self: Field) []const u8 {
        return switch (self) {
            .port => "I/O port",
            .power => "Power, system, clock, debug, CAC",
            .exbus => "External bus / SDRAM",
            .irq => "External interrupt",
            .comms => "SCI/IIC/I3C/SPI/CANFD/USBFS/USBHS/OSPI/SSIE/SDHI/MMC/ESWM(GMII,RGMII,MII,RMII)/PDMIF",
            .timer => "GPT/AGT/ULPT/RTC",
            .analog => "ADC16H/DAC12/ACMPHS",
            .video => "MIPI/GLCDC/CEU",
        };
    }
};

pub const column_order = [8]Field{ .port, .power, .exbus, .irq, .comms, .timer, .analog, .video };

pub const Variant = struct {
    package: [2]u8,
    mipi: bool,

    pub fn pkgStr(self: *const Variant) []const u8 {
        return &self.package;
    }

    pub fn eql(self: Variant, other: Variant) bool {
        return std.mem.eql(u8, &self.package, &other.package) and self.mipi == other.mipi;
    }

    pub fn keyIdx(self: Variant) usize {
        if (std.mem.eql(u8, &self.package, "AC")) return if (self.mipi) 0 else 1;
        if (std.mem.eql(u8, &self.package, "AB")) return if (self.mipi) 2 else 3;
        return if (self.mipi) 4 else 5;
    }
};

pub const standard_cols = [4]Variant{
    .{ .package = "AC".*, .mipi = true },
    .{ .package = "AC".*, .mipi = false },
    .{ .package = "AB".*, .mipi = true },
    .{ .package = "AB".*, .mipi = false },
};

pub const sip_cols = [2]Variant{
    .{ .package = "AJ".*, .mipi = true },
    .{ .package = "AJ".*, .mipi = false },
};

pub const TableKind = enum { standard, sip };

pub fn expectedIoPorts(v: Variant) usize {
    return switch (v.keyIdx()) {
        0 => 199, // AC mipi=true
        1 => 208, // AC mipi=false
        2 => 142, // AB mipi=true
        3 => 149, // AB mipi=false
        4 => 186, // AJ mipi=true
        5 => 195, // AJ mipi=false
        else => 0,
    };
}

pub const FigureVariant = struct {
    label: []const u8,
    variant: Variant,
};

pub const figure_variants = [6]FigureVariant{
    .{ .label = "BGA 289-pin", .variant = .{ .package = "AC".*, .mipi = true } },
    .{ .label = "without_MIPI_BGA 289-pin", .variant = .{ .package = "AC".*, .mipi = false } },
    .{ .label = "BGA 224-pin", .variant = .{ .package = "AB".*, .mipi = true } },
    .{ .label = "without_MIPI_BGA 224-pin", .variant = .{ .package = "AB".*, .mipi = false } },
    .{ .label = "BGA 303-pin", .variant = .{ .package = "AJ".*, .mipi = true } },
    .{ .label = "without_MIPI_BGA 303-pin", .variant = .{ .package = "AJ".*, .mipi = false } },
};

pub const Part = struct {
    number: []const u8,
    group: []const u8,
    feature: u8,
    mram: u8,
    temp: u8,
    quality: u8,
    package: [2]u8,

    pub fn cores(self: Part) []const u8 {
        return switch (self.feature) {
            'A', 'B' => "single",
            'J', 'K' => "dual",
            else => "unknown",
        };
    }

    pub fn mipi(self: Part) bool {
        return self.feature == 'B' or self.feature == 'K';
    }

    pub fn sram(self: Part) []const u8 {
        return if (std.mem.eql(u8, self.cores(), "dual")) "1664 KB" else "1792 KB";
    }
};

pub fn mramLabel(c: u8) []const u8 {
    return switch (c) {
        'D' => "512 KB MRAM",
        'F' => "1 MB MRAM",
        'R' => "5 MB (1 MB MRAM + 4 MB flash)",
        'S' => "9 MB (1 MB MRAM + 8 MB flash)",
        else => "unknown",
    };
}

pub fn tempLabel(c: u8) []const u8 {
    return switch (c) {
        'L' => "0 to 95 C",
        'D' => "-40 to 105 C",
        else => "unknown",
    };
}

pub fn decodePart(number: []const u8) !Part {
    // R7(?P<mem>[KJ])A8(?P<grp>D2|P1)(?P<feat>[ABJK])(?P<mram>[DFRS])(?P<temp>[LD])(?P<qual>[CS])(?P<pkg>A[BCJ])
    if (number.len != 13) return error.ParseError;
    if (!std.mem.startsWith(u8, number, "R7")) return error.ParseError;
    const mem = number[2];
    if (mem != 'K' and mem != 'J') return error.ParseError;
    if (!std.mem.eql(u8, number[3..5], "A8")) return error.ParseError;
    const grp = number[5..7];
    const group_name: []const u8 = if (std.mem.eql(u8, grp, "D2"))
        "RA8D2"
    else if (std.mem.eql(u8, grp, "P1"))
        "RA8P1"
    else
        return error.ParseError;
    const feat = number[7];
    if (feat != 'A' and feat != 'B' and feat != 'J' and feat != 'K') return error.ParseError;
    const mram = number[8];
    if (mram != 'D' and mram != 'F' and mram != 'R' and mram != 'S') return error.ParseError;
    const temp = number[9];
    if (temp != 'L' and temp != 'D') return error.ParseError;
    const qual = number[10];
    if (qual != 'C' and qual != 'S') return error.ParseError;
    const pkg_code = number[11..13];
    const pkg = getPackage(pkg_code) orelse return error.ParseError;
    if ((mem == 'J') != pkg.sip or (qual == 'S') != pkg.sip) return error.ParseError;

    return .{
        .number = number,
        .group = group_name,
        .feature = feat,
        .mram = mram,
        .temp = temp,
        .quality = qual,
        .package = pkg_code[0..2].*,
    };
}

pub fn variantSlug(alloc: std.mem.Allocator, pkg_code: []const u8, mipi: bool) ![]u8 {
    const pkg = getPackage(pkg_code) orelse return error.ParseError;
    const kind = if (mipi) "mipi" else "nomipi";
    const tail = if (pkg.sip) "_sip" else "";
    return std.fmt.allocPrint(alloc, "bga{d}{s}_{s}", .{ pkg.balls, tail, kind });
}

pub fn splitBall(ball: []const u8) ?struct { row: []const u8, num: u16 } {
    if (ball.len < 2 or ball.len > 4) return null;
    var i: usize = 0;
    while (i < ball.len and ball[i] >= 'A' and ball[i] <= 'Z') : (i += 1) {}
    if (i == 0 or i > 2 or i == ball.len) return null;
    var j = i;
    while (j < ball.len and ball[j] >= '0' and ball[j] <= '9') : (j += 1) {}
    if (j != ball.len or j - i > 2) return null;
    const num = std.fmt.parseInt(u16, ball[i..], 10) catch return null;
    return .{ .row = ball[0..i], .num = num };
}

pub fn ballLess(_: void, a: []const u8, b: []const u8) bool {
    const pa = splitBall(a) orelse {
        if (splitBall(b) == null) return std.mem.order(u8, a, b) == .lt;
        return false;
    };
    const pb = splitBall(b) orelse return true;
    if (pa.row.len != pb.row.len) return pa.row.len < pb.row.len;
    const row_ord = std.mem.order(u8, pa.row, pb.row);
    if (row_ord != .eq) return row_ord == .lt;
    return pa.num < pb.num;
}

pub fn portLess(_: void, a: []const u8, b: []const u8) bool {
    const is_std_a = a.len == 4 and a[0] == 'P' and ((a[1] >= '0' and a[1] <= '9') or (a[1] >= 'A' and a[1] <= 'F')) and (a[2] >= '0' and a[2] <= '9') and (a[3] >= '0' and a[3] <= '9');
    const is_std_b = b.len == 4 and b[0] == 'P' and ((b[1] >= '0' and b[1] <= '9') or (b[1] >= 'A' and b[1] <= 'F')) and (b[2] >= '0' and b[2] <= '9') and (b[3] >= '0' and b[3] <= '9');
    if (is_std_a != is_std_b) return is_std_a;
    return std.mem.order(u8, a, b) == .lt;
}

test "pinout_model ballLess and label fallbacks handle malformed inputs without trapping" {
    try std.testing.expect(ballLess({}, "A1", "A2"));
    try std.testing.expect(ballLess({}, "A1", "bad"));
    try std.testing.expect(!ballLess({}, "bad", "A1"));
    try std.testing.expect(ballLess({}, "bad1", "bad2"));
    try std.testing.expectEqualStrings("unknown", mramLabel('?'));
    try std.testing.expectEqualStrings("unknown", tempLabel('?'));
}
