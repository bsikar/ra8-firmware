//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CSS selector matching engine: type, universal, ID, multi-class, attribute
//! matchers, structural pseudo-classes (`:first-child`, `:last-child`,
//! `:only-child`, `:root`, `:empty`), and descendant/child/sibling combinators.

const std = @import("std");
const xhtml = @import("xhtml.zig");
const css = @import("css.zig");

pub fn matchesSelector(doc: *const xhtml.Document, node_idx: xhtml.NodeIndex, sel: *const css.Selector) bool {
    if (sel.parts.len == 0) return false;
    return matchPart(doc, node_idx, sel.parts, sel.parts.len - 1);
}

fn matchPart(doc: *const xhtml.Document, node_idx: xhtml.NodeIndex, parts: []const css.CompoundSelector, part_idx: usize) bool {
    if (node_idx == xhtml.none) return false;
    if (!matchesCompound(doc, node_idx, &parts[part_idx])) return false;
    if (part_idx == 0) return true;

    const prev_part = &parts[part_idx - 1];
    const node = doc.node(node_idx);

    switch (prev_part.combinator_to_next) {
        .child => {
            const p = node.parent;
            if (p == xhtml.none or doc.node(p).kind != .element) return false;
            return matchPart(doc, p, parts, part_idx - 1);
        },
        .descendant => {
            var anc = node.parent;
            while (anc != xhtml.none) {
                const anc_node = doc.node(anc);
                if (anc_node.kind == .element) {
                    if (matchPart(doc, anc, parts, part_idx - 1)) return true;
                }
                anc = anc_node.parent;
            }
            return false;
        },
        .adjacent_sibling => {
            const prev_el = prevElementSibling(doc, node_idx);
            if (prev_el == xhtml.none) return false;
            return matchPart(doc, prev_el, parts, part_idx - 1);
        },
        .general_sibling => {
            var sib = prevElementSibling(doc, node_idx);
            while (sib != xhtml.none) {
                if (matchPart(doc, sib, parts, part_idx - 1)) return true;
                sib = prevElementSibling(doc, sib);
            }
            return false;
        },
        .none => return false,
    }
}

fn prevElementSibling(doc: *const xhtml.Document, node_idx: xhtml.NodeIndex) xhtml.NodeIndex {
    var cur = doc.node(node_idx).prev_sibling;
    while (cur != xhtml.none) {
        if (doc.node(cur).kind == .element) return cur;
        cur = doc.node(cur).prev_sibling;
    }
    return xhtml.none;
}

fn nextElementSibling(doc: *const xhtml.Document, node_idx: xhtml.NodeIndex) xhtml.NodeIndex {
    var cur = doc.node(node_idx).next_sibling;
    while (cur != xhtml.none) {
        if (doc.node(cur).kind == .element) return cur;
        cur = doc.node(cur).next_sibling;
    }
    return xhtml.none;
}

fn matchesCompound(doc: *const xhtml.Document, node_idx: xhtml.NodeIndex, comp: *const css.CompoundSelector) bool {
    const node = doc.node(node_idx);
    if (node.kind != .element) return false;

    if (comp.tag) |t| {
        if (node.tag != t) return false;
    }
    if (comp.id) |want_id| {
        const got_id = node.id() orelse return false;
        if (!std.mem.eql(u8, got_id, want_id)) return false;
    }
    for (comp.classes) |cls| {
        if (!node.hasClass(cls)) return false;
    }
    if (comp.attr) |am| {
        const got = node.getAttr(am.name) orelse return false;
        switch (am.op) {
            .none, .exists => {},
            .equals => if (!std.mem.eql(u8, got, am.value)) return false,
            .includes => {
                var found = false;
                var it = std.mem.tokenizeAny(u8, got, " \t\r\n");
                while (it.next()) |tok| {
                    if (std.mem.eql(u8, tok, am.value)) {
                        found = true;
                        break;
                    }
                }
                if (!found) return false;
            },
            .prefix => if (!std.mem.startsWith(u8, got, am.value)) return false,
        }
    }
    switch (comp.pseudo) {
        .none => {},
        .first_child => if (prevElementSibling(doc, node_idx) != xhtml.none) return false,
        .last_child => if (nextElementSibling(doc, node_idx) != xhtml.none) return false,
        .only_child => {
            if (prevElementSibling(doc, node_idx) != xhtml.none or nextElementSibling(doc, node_idx) != xhtml.none) {
                return false;
            }
        },
        .root => {
            if (node.parent == xhtml.none or doc.node(node.parent).kind != .document) return false;
        },
        .empty => {
            if (node.first_child != xhtml.none) return false;
        },
    }
    return true;
}
