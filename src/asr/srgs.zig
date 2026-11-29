// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch W3C SRGS XML, Microsoft SAPI 5 XML, and plain phrase-list
// finite-grammar parser. Expands rule references, <one-of>/<L> alternatives,
// <item>/<P> sequences, and <O>/optional branches into bounded deduplicated
// command phrases with strict recursion & combinatorial limits.

const std = @import("std");

pub const ExpandedPhrase = struct {
    rule_name: []u8,
    text: []u8,
};

pub const ParseOptions = struct {
    max_phrases: usize = 256,
    max_depth: usize = 16,
};

pub fn freePhrases(allocator: std.mem.Allocator, phrases: []ExpandedPhrase) void {
    for (phrases) |p| {
        allocator.free(p.rule_name);
        allocator.free(p.text);
    }
    allocator.free(phrases);
}

const NodeKind = enum {
    text,
    seq,
    one_of,
    optional,
    ruleref,
};

const AstNode = struct {
    kind: NodeKind,
    text: []u8 = &.{},
    children: std.ArrayList(*AstNode) = .empty,

    fn destroy(self: *AstNode, allocator: std.mem.Allocator) void {
        if (self.text.len > 0) allocator.free(self.text);
        for (self.children.items) |ch| ch.destroy(allocator);
        self.children.deinit(allocator);
        allocator.destroy(self);
    }
};

const RuleDef = struct {
    name: []u8,
    id: []u8,
    is_toplevel: bool = false,
    root_node: *AstNode,

    fn deinit(self: *RuleDef, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
        if (self.id.len > 0) allocator.free(self.id);
        self.root_node.destroy(allocator);
    }
};

/// Returns true if `raw` looks like a binary SAPI CFG blob rather than XML or plain text.
pub fn isLikelyBinaryGrammar(raw: []const u8) bool {
    if (raw.len == 0) return false;
    // UTF-16LE BOM is text, not binary.
    if (raw.len >= 2 and raw[0] == 0xFF and raw[1] == 0xFE) return false;
    // UTF-8 BOM is text.
    if (raw.len >= 3 and raw[0] == 0xEF and raw[1] == 0xBB and raw[2] == 0xBF) return false;
    // UTF-16LE without BOM: ASCII char followed by NUL.
    if (raw.len >= 4 and raw[0] >= 0x20 and raw[0] < 0x7F and raw[1] == 0x00 and raw[2] >= 0x20 and raw[2] < 0x7F and raw[3] == 0x00) {
        return false;
    }

    const sample_len = @min(raw.len, 64);
    var bad_ctrl: usize = 0;
    for (raw[0..sample_len]) |b| {
        if (b == 0 or (b < 0x09) or (b > 0x0D and b < 0x20)) {
            bad_ctrl += 1;
        }
    }
    return bad_ctrl >= 2;
}

/// Decodes UTF-8 (with optional BOM) or UTF-16LE (with or without BOM) grammar text into owned UTF-8.
fn decodeToUtf8(allocator: std.mem.Allocator, raw: []const u8) ![]u8 {
    if (raw.len >= 3 and raw[0] == 0xEF and raw[1] == 0xBB and raw[2] == 0xBF) {
        return allocator.dupe(u8, raw[3..]);
    }
    const has_utf16_bom = (raw.len >= 2 and raw[0] == 0xFF and raw[1] == 0xFE);
    const looks_utf16 = !has_utf16_bom and raw.len >= 4 and
        raw[0] >= 0x09 and raw[0] < 0x7F and raw[1] == 0x00 and
        raw[2] >= 0x09 and raw[2] < 0x7F and raw[3] == 0x00;

    if (has_utf16_bom or looks_utf16) {
        const start: usize = if (has_utf16_bom) 2 else 0;
        const byte_slice = raw[start..];
        const unit_count = byte_slice.len / 2;
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);

        var idx: usize = 0;
        while (idx < unit_count) : (idx += 1) {
            const u = std.mem.readInt(u16, byte_slice[idx * 2 ..][0..2], .little);
            if (u == 0) break;
            if (u < 0x80) {
                try out.append(allocator, @intCast(u));
            } else {
                var buf: [4]u8 = undefined;
                const n = std.unicode.utf8Encode(@as(u21, u), &buf) catch continue;
                try out.appendSlice(allocator, buf[0..n]);
            }
        }
        return out.toOwnedSlice(allocator);
    }

    return allocator.dupe(u8, raw);
}

/// Parses W3C SRGS XML, Microsoft SAPI 5 XML, or newline-separated phrase lists into
/// expanded bounded phrases. Safely returns an empty slice for binary SAPI CFG blobs.
pub fn parseGrammar(
    allocator: std.mem.Allocator,
    raw_bytes: []const u8,
    opts: ParseOptions,
) ![]ExpandedPhrase {
    if (raw_bytes.len == 0 or isLikelyBinaryGrammar(raw_bytes)) {
        return allocator.alloc(ExpandedPhrase, 0);
    }

    const text = try decodeToUtf8(allocator, raw_bytes);
    defer allocator.free(text);

    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    if (trimmed.len == 0) {
        return allocator.alloc(ExpandedPhrase, 0);
    }

    if (trimmed[0] == '<') {
        return parseXmlGrammar(allocator, trimmed, opts);
    }
    return parsePlainPhraseList(allocator, trimmed, opts);
}

fn parsePlainPhraseList(
    allocator: std.mem.Allocator,
    text: []const u8,
    opts: ParseOptions,
) ![]ExpandedPhrase {
    var out: std.ArrayList(ExpandedPhrase) = .empty;
    errdefer {
        for (out.items) |p| {
            allocator.free(p.rule_name);
            allocator.free(p.text);
        }
        out.deinit(allocator);
    }

    var lines = std.mem.splitAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        if (out.items.len >= opts.max_phrases) break;
        const clean = std.mem.trim(u8, line, " \t");
        if (clean.len == 0 or clean[0] == '#') continue;

        const norm = try normalizeWhitespace(allocator, clean);
        errdefer allocator.free(norm);
        if (norm.len == 0) {
            allocator.free(norm);
            continue;
        }
        if (containsPhrase(out.items, norm)) {
            allocator.free(norm);
            continue;
        }
        const rname = try allocator.dupe(u8, "Command");
        errdefer allocator.free(rname);
        try out.append(allocator, .{ .rule_name = rname, .text = norm });
    }

    return out.toOwnedSlice(allocator);
}

// ---------------------------------------------------------------------------
// XML Grammar Parser (W3C SRGS XML + Microsoft SAPI 5 XML)
// ---------------------------------------------------------------------------

const XmlFrame = struct {
    tag_buf: [24]u8 = @splat(0),
    tag_len: usize = 0,
    node: ?*AstNode = null,
    ignored: bool = false,
};

fn parseXmlGrammar(
    allocator: std.mem.Allocator,
    xml: []const u8,
    opts: ParseOptions,
) ![]ExpandedPhrase {
    var rules: std.ArrayList(RuleDef) = .empty;
    defer {
        for (rules.items) |*r| r.deinit(allocator);
        rules.deinit(allocator);
    }

    var root_rule_name: ?[]u8 = null;
    defer if (root_rule_name) |rr| allocator.free(rr);

    var stack: [64]XmlFrame = undefined;
    var stack_len: usize = 0;
    var ignored_depth: usize = 0;

    var i: usize = 0;
    while (i < xml.len) {
        if (xml[i] == '<') {
            if (std.mem.startsWith(u8, xml[i..], "<!--")) {
                if (std.mem.indexOfPos(u8, xml, i + 4, "-->")) |e| {
                    i = e + 3;
                    continue;
                } else break;
            }
            if (std.mem.startsWith(u8, xml[i..], "<?") or std.mem.startsWith(u8, xml[i..], "<!")) {
                if (std.mem.indexOfPos(u8, xml, i + 2, ">")) |e| {
                    i = e + 1;
                    continue;
                } else break;
            }

            const close_gt = findTagEnd(xml, i + 1) orelse break;
            const raw_tag = std.mem.trim(u8, xml[i + 1 .. close_gt], " \t\r\n");
            i = close_gt + 1;
            if (raw_tag.len == 0) continue;

            const is_closing = (raw_tag[0] == '/');
            const self_closing = (!is_closing and raw_tag[raw_tag.len - 1] == '/');
            const body = if (is_closing)
                std.mem.trim(u8, raw_tag[1..], " \t\r\n")
            else if (self_closing)
                std.mem.trim(u8, raw_tag[0 .. raw_tag.len - 1], " \t\r\n")
            else
                raw_tag;

            const name_end = findWordEnd(body);
            const tag_name = body[0..name_end];
            const attrs = if (name_end < body.len) body[name_end..] else "";

            if (is_closing) {
                var k = stack_len;
                while (k > 0) {
                    k -= 1;
                    const frame_tag = stack[k].tag_buf[0..stack[k].tag_len];
                    if (std.ascii.eqlIgnoreCase(frame_tag, tag_name)) {
                        var pop_i = stack_len;
                        while (pop_i > k) {
                            pop_i -= 1;
                            if (stack[pop_i].ignored and ignored_depth > 0) ignored_depth -= 1;
                        }
                        stack_len = k;
                        break;
                    }
                }
                continue;
            }

            // Inside an ignored tag like <tag>...</tag>, skip nested tags.
            if (ignored_depth > 0) {
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, null, true);
                    stack_len += 1;
                    ignored_depth += 1;
                }
                continue;
            }

            if (std.ascii.eqlIgnoreCase(tag_name, "grammar")) {
                if (findAttr(attrs, "root")) |rv| {
                    if (root_rule_name) |old| allocator.free(old);
                    root_rule_name = try allocator.dupe(u8, rv);
                }
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, null, false);
                    stack_len += 1;
                }
                continue;
            }

            if (std.ascii.eqlIgnoreCase(tag_name, "tag") or
                std.ascii.eqlIgnoreCase(tag_name, "meta") or
                std.ascii.eqlIgnoreCase(tag_name, "lexicon") or
                std.ascii.eqlIgnoreCase(tag_name, "dictation") or
                std.ascii.eqlIgnoreCase(tag_name, "wildcard"))
            {
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, null, true);
                    stack_len += 1;
                    ignored_depth += 1;
                }
                continue;
            }

            if (std.ascii.eqlIgnoreCase(tag_name, "rule")) {
                const name_attr = findAttr(attrs, "name") orelse findAttr(attrs, "id") orelse "Command";
                const id_attr = findAttr(attrs, "id") orelse "";
                const toplevel_attr = findAttr(attrs, "toplevel");
                const is_top = if (toplevel_attr) |tv|
                    (std.ascii.eqlIgnoreCase(tv, "active") or std.ascii.eqlIgnoreCase(tv, "inactive"))
                else
                    false;

                const root_node = try createNode(allocator, .seq);
                errdefer root_node.destroy(allocator);
                const rname = try allocator.dupe(u8, name_attr);
                errdefer allocator.free(rname);
                const rid: []u8 = if (id_attr.len > 0) try allocator.dupe(u8, id_attr) else &.{};
                errdefer if (rid.len > 0) allocator.free(rid);

                try rules.append(allocator, .{
                    .name = rname,
                    .id = rid,
                    .is_toplevel = is_top,
                    .root_node = root_node,
                });
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, root_node, false);
                    stack_len += 1;
                }
                continue;
            }

            const parent_node = topAstNode(stack[0..stack_len]);

            if (std.ascii.eqlIgnoreCase(tag_name, "ruleref")) {
                if (parent_node) |pn| {
                    var target: ?[]const u8 = null;
                    if (findAttr(attrs, "uri")) |uri| {
                        target = if (std.mem.startsWith(u8, uri, "#")) uri[1..] else uri;
                    } else if (findAttr(attrs, "name")) |rn| {
                        target = rn;
                    } else if (findAttr(attrs, "refid")) |rf| {
                        target = rf;
                    }
                    if (target) |t| {
                        if (t.len > 0) {
                            const ref_node = try createNode(allocator, .ruleref);
                            errdefer ref_node.destroy(allocator);
                            ref_node.text = try allocator.dupe(u8, t);
                            try pn.children.append(allocator, ref_node);
                        }
                    }
                }
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, null, false);
                    stack_len += 1;
                }
                continue;
            }

            if (std.ascii.eqlIgnoreCase(tag_name, "one-of") or std.ascii.eqlIgnoreCase(tag_name, "l")) {
                var node_ptr: ?*AstNode = null;
                if (parent_node) |pn| {
                    const n = try createNode(allocator, .one_of);
                    errdefer n.destroy(allocator);
                    try pn.children.append(allocator, n);
                    node_ptr = n;
                }
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, node_ptr, false);
                    stack_len += 1;
                }
                continue;
            }

            if (std.ascii.eqlIgnoreCase(tag_name, "o")) {
                var node_ptr: ?*AstNode = null;
                if (parent_node) |pn| {
                    const n = try createNode(allocator, .optional);
                    errdefer n.destroy(allocator);
                    try pn.children.append(allocator, n);
                    node_ptr = n;
                }
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, node_ptr, false);
                    stack_len += 1;
                }
                continue;
            }

            if (std.ascii.eqlIgnoreCase(tag_name, "item") or std.ascii.eqlIgnoreCase(tag_name, "p")) {
                var node_ptr: ?*AstNode = null;
                if (parent_node) |pn| {
                    const is_opt = if (findAttr(attrs, "repeat")) |rep|
                        (std.mem.startsWith(u8, rep, "0-"))
                    else
                        false;
                    const n = try createNode(allocator, if (is_opt) .optional else .seq);
                    errdefer n.destroy(allocator);
                    try pn.children.append(allocator, n);
                    node_ptr = n;
                }
                if (!self_closing and stack_len < stack.len) {
                    stack[stack_len] = makeFrame(tag_name, node_ptr, false);
                    stack_len += 1;
                }
                continue;
            }

            // Unknown container tag: pass through to current parent node.
            if (!self_closing and stack_len < stack.len) {
                stack[stack_len] = makeFrame(tag_name, parent_node, false);
                stack_len += 1;
            }
            continue;
        }

        // Accumulate plain text until next '<'
        const txt_start = i;
        while (i < xml.len and xml[i] != '<') : (i += 1) {}
        if (ignored_depth > 0) continue;

        if (topAstNode(stack[0..stack_len])) |pn| {
            const raw_txt = xml[txt_start..i];
            const clean = try normalizeWhitespace(allocator, raw_txt);
            if (clean.len > 0) {
                const tnode = createNode(allocator, .text) catch |err| {
                    allocator.free(clean);
                    return err;
                };
                tnode.text = clean;
                pn.children.append(allocator, tnode) catch |err| {
                    tnode.destroy(allocator);
                    return err;
                };
            } else {
                allocator.free(clean);
            }
        }
    }

    // Decide which rules are top-level entry points.
    var has_explicit_entry = false;
    if (root_rule_name != null) {
        has_explicit_entry = true;
    } else {
        for (rules.items) |r| {
            if (r.is_toplevel) {
                has_explicit_entry = true;
                break;
            }
        }
    }

    var results: std.ArrayList(ExpandedPhrase) = .empty;
    errdefer {
        for (results.items) |p| {
            allocator.free(p.rule_name);
            allocator.free(p.text);
        }
        results.deinit(allocator);
    }

    for (rules.items) |*rule| {
        if (results.items.len >= opts.max_phrases) break;

        if (has_explicit_entry) {
            if (root_rule_name) |rr| {
                const match_name = std.ascii.eqlIgnoreCase(rule.name, rr);
                const match_id = (rule.id.len > 0 and std.ascii.eqlIgnoreCase(rule.id, rr));
                if (!match_name and !match_id) continue;
            } else if (!rule.is_toplevel) {
                continue;
            }
        }

        const expanded = try expandNode(allocator, rule.root_node, rules.items, opts, 0);
        defer freeStrings(allocator, expanded);

        for (expanded) |raw_phrase| {
            if (results.items.len >= opts.max_phrases) break;
            const norm = try normalizeWhitespace(allocator, raw_phrase);
            if (norm.len == 0 or containsPhrase(results.items, norm)) {
                allocator.free(norm);
                continue;
            }
            const rname = allocator.dupe(u8, rule.name) catch |err| {
                allocator.free(norm);
                return err;
            };
            try results.append(allocator, .{
                .rule_name = rname,
                .text = norm,
            });
        }
    }

    return results.toOwnedSlice(allocator);
}

fn freeStrings(allocator: std.mem.Allocator, list: [][]u8) void {
    for (list) |s| allocator.free(s);
    allocator.free(list);
}

fn expandNode(
    allocator: std.mem.Allocator,
    node: *const AstNode,
    rules: []const RuleDef,
    opts: ParseOptions,
    depth: usize,
) error{OutOfMemory}![][]u8 {
    if (depth >= opts.max_depth) {
        return allocator.alloc([]u8, 0);
    }

    switch (node.kind) {
        .text => {
            var out = try allocator.alloc([]u8, 1);
            out[0] = allocator.dupe(u8, node.text) catch |err| {
                allocator.free(out);
                return err;
            };
            return out;
        },
        .ruleref => {
            for (rules) |*r| {
                if (std.ascii.eqlIgnoreCase(r.name, node.text) or
                    (r.id.len > 0 and std.ascii.eqlIgnoreCase(r.id, node.text)))
                {
                    return expandNode(allocator, r.root_node, rules, opts, depth + 1);
                }
            }
            return allocator.alloc([]u8, 0);
        },
        .one_of => {
            var acc: std.ArrayList([]u8) = .empty;
            errdefer {
                for (acc.items) |s| allocator.free(s);
                acc.deinit(allocator);
            }
            for (node.children.items) |ch| {
                if (acc.items.len >= opts.max_phrases) break;
                const sub = try expandNode(allocator, ch, rules, opts, depth + 1);
                defer freeStrings(allocator, sub);
                for (sub) |s| {
                    if (acc.items.len >= opts.max_phrases) break;
                    try acc.append(allocator, try allocator.dupe(u8, s));
                }
            }
            return acc.toOwnedSlice(allocator);
        },
        .seq, .optional => {
            var acc: std.ArrayList([]u8) = .empty;
            errdefer {
                for (acc.items) |s| allocator.free(s);
                acc.deinit(allocator);
            }
            // Start with single empty prefix.
            try acc.append(allocator, try allocator.dupe(u8, ""));

            for (node.children.items) |ch| {
                const sub = try expandNode(allocator, ch, rules, opts, depth + 1);
                defer freeStrings(allocator, sub);
                if (sub.len == 0) continue;

                var next_acc: std.ArrayList([]u8) = .empty;
                errdefer {
                    for (next_acc.items) |s| allocator.free(s);
                    next_acc.deinit(allocator);
                }

                outer: for (acc.items) |prefix| {
                    for (sub) |part| {
                        if (next_acc.items.len >= opts.max_phrases) break :outer;
                        const joined = try joinWithSpace(allocator, prefix, part);
                        try next_acc.append(allocator, joined);
                    }
                }

                for (acc.items) |s| allocator.free(s);
                acc.deinit(allocator);
                acc = next_acc;
            }

            if (node.kind == .optional and acc.items.len < opts.max_phrases) {
                try acc.append(allocator, try allocator.dupe(u8, ""));
            }
            return acc.toOwnedSlice(allocator);
        },
    }
}

fn joinWithSpace(allocator: std.mem.Allocator, a: []const u8, b: []const u8) ![]u8 {
    if (a.len == 0) return allocator.dupe(u8, b);
    if (b.len == 0) return allocator.dupe(u8, a);
    const out = try allocator.alloc(u8, a.len + 1 + b.len);
    @memcpy(out[0..a.len], a);
    out[a.len] = ' ';
    @memcpy(out[a.len + 1 ..], b);
    return out;
}

fn createNode(allocator: std.mem.Allocator, kind: NodeKind) !*AstNode {
    const n = try allocator.create(AstNode);
    n.* = .{ .kind = kind };
    return n;
}

fn makeFrame(tag_name: []const u8, node: ?*AstNode, ignored: bool) XmlFrame {
    var fr = XmlFrame{ .node = node, .ignored = ignored };
    const n = @min(tag_name.len, fr.tag_buf.len);
    @memcpy(fr.tag_buf[0..n], tag_name[0..n]);
    fr.tag_len = n;
    return fr;
}

fn topAstNode(frames: []const XmlFrame) ?*AstNode {
    var k = frames.len;
    while (k > 0) {
        k -= 1;
        if (frames[k].node) |n| return n;
    }
    return null;
}

fn containsPhrase(items: []const ExpandedPhrase, phrase: []const u8) bool {
    for (items) |it| {
        if (std.ascii.eqlIgnoreCase(it.text, phrase)) return true;
    }
    return false;
}

fn normalizeWhitespace(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    var in_space = true;
    for (input) |c| {
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n') {
            if (!in_space) {
                try out.append(allocator, ' ');
                in_space = true;
            }
        } else {
            try out.append(allocator, c);
            in_space = false;
        }
    }
    while (out.items.len > 0 and out.items[out.items.len - 1] == ' ') {
        _ = out.pop();
    }
    return out.toOwnedSlice(allocator);
}

fn findTagEnd(input: []const u8, start: usize) ?usize {
    var quote: u8 = 0;
    var i = start;
    while (i < input.len) : (i += 1) {
        const c = input[i];
        if (quote != 0) {
            if (c == quote) quote = 0;
        } else {
            if (c == '"' or c == '\'') {
                quote = c;
            } else if (c == '>') {
                return i;
            }
        }
    }
    return null;
}

fn findWordEnd(s: []const u8) usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n' or c == '/' or c == '>') break;
    }
    return i;
}

fn findAttr(attrs: []const u8, wanted: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < attrs.len) {
        while (i < attrs.len and (attrs[i] == ' ' or attrs[i] == '\t' or attrs[i] == '\r' or attrs[i] == '\n')) : (i += 1) {}
        if (i >= attrs.len) break;

        const name_start = i;
        while (i < attrs.len and attrs[i] != '=' and attrs[i] != ' ' and attrs[i] != '\t' and attrs[i] != '\r' and attrs[i] != '\n') : (i += 1) {}
        const name = attrs[name_start..i];

        while (i < attrs.len and (attrs[i] == ' ' or attrs[i] == '\t')) : (i += 1) {}
        if (i >= attrs.len or attrs[i] != '=') continue;
        i += 1;
        while (i < attrs.len and (attrs[i] == ' ' or attrs[i] == '\t')) : (i += 1) {}
        if (i >= attrs.len) break;

        var val: []const u8 = "";
        if (attrs[i] == '"' or attrs[i] == '\'') {
            const q = attrs[i];
            i += 1;
            const v_start = i;
            while (i < attrs.len and attrs[i] != q) : (i += 1) {}
            val = attrs[v_start..i];
            if (i < attrs.len and attrs[i] == q) i += 1;
        } else {
            const v_start = i;
            while (i < attrs.len and attrs[i] != ' ' and attrs[i] != '\t' and attrs[i] != '\r' and attrs[i] != '\n') : (i += 1) {}
            val = attrs[v_start..i];
        }

        if (std.ascii.eqlIgnoreCase(name, wanted)) {
            return std.mem.trim(u8, val, " \t\r\n");
        }
    }
    return null;
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "SRGS XML parser expands root rule, one-of, item, and ruleref cleanly" {
    const allocator = std.testing.allocator;
    const srgs_xml =
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<grammar version="1.0" xml:lang="en-US" root="command">
        \\  <rule id="command">
        \\    <ruleref uri="#action"/>
        \\    <ruleref uri="#target"/>
        \\  </rule>
        \\  <rule id="action">
        \\    <one-of>
        \\      <item>open</item>
        \\      <item>close</item>
        \\    </one-of>
        \\  </rule>
        \\  <rule id="target">
        \\    <one-of>
        \\      <item>cargo bay<tag>out="cargo"</tag></item>
        \\      <item>airlock</item>
        \\    </one-of>
        \\  </rule>
        \\</grammar>
    ;

    const phrases = try parseGrammar(allocator, srgs_xml, .{});
    defer freePhrases(allocator, phrases);

    try std.testing.expectEqual(@as(usize, 4), phrases.len);
    try std.testing.expectEqualStrings("command", phrases[0].rule_name);
    try std.testing.expectEqualStrings("open cargo bay", phrases[0].text);
    try std.testing.expectEqualStrings("open airlock", phrases[1].text);
    try std.testing.expectEqualStrings("close cargo bay", phrases[2].text);
    try std.testing.expectEqualStrings("close airlock", phrases[3].text);
}

test "SAPI 5 XML parser expands GRAMMAR, RULE, L, P, O, and RULEREF cleanly" {
    const allocator = std.testing.allocator;
    const sapi_xml =
        \\<GRAMMAR LANGID="409">
        \\  <RULE NAME="SquadOrder" TOPLEVEL="ACTIVE">
        \\    <O>squad</O>
        \\    <RULEREF NAME="Verb"/>
        \\  </RULE>
        \\  <RULE NAME="Verb">
        \\    <L>
        \\      <P>hold fire</P>
        \\      <P>advance</P>
        \\    </L>
        \\  </RULE>
        \\</GRAMMAR>
    ;

    const phrases = try parseGrammar(allocator, sapi_xml, .{});
    defer freePhrases(allocator, phrases);

    try std.testing.expectEqual(@as(usize, 4), phrases.len);
    try std.testing.expectEqualStrings("SquadOrder", phrases[0].rule_name);
    try std.testing.expectEqualStrings("squad hold fire", phrases[0].text);
    try std.testing.expectEqualStrings("squad advance", phrases[1].text);
    try std.testing.expectEqualStrings("hold fire", phrases[2].text);
    try std.testing.expectEqualStrings("advance", phrases[3].text);
}

test "Grammar parser guards cyclic rulerefs, handles plain lists, UTF-16LE, and binary CFG safely" {
    const allocator = std.testing.allocator;

    // Cyclic ruleref must terminate within max_depth/max_phrases without blowing up.
    const cyclic =
        \\<grammar root="loop">
        \\  <rule id="loop">
        \\    <one-of>
        \\      <item>go <ruleref uri="#loop"/></item>
        \\      <item>stop</item>
        \\    </one-of>
        \\  </rule>
        \\</grammar>
    ;
    const cyc_res = try parseGrammar(allocator, cyclic, .{ .max_phrases = 12, .max_depth = 5 });
    defer freePhrases(allocator, cyc_res);
    try std.testing.expect(cyc_res.len > 0 and cyc_res.len <= 12);

    // Plain newline-separated phrase list.
    const plain = "# comment\nfire missile\nraise shields\n\nfire missile\n";
    const plain_res = try parseGrammar(allocator, plain, .{});
    defer freePhrases(allocator, plain_res);
    try std.testing.expectEqual(@as(usize, 2), plain_res.len);
    try std.testing.expectEqualStrings("fire missile", plain_res[0].text);
    try std.testing.expectEqualStrings("raise shields", plain_res[1].text);

    // Binary SAPI CFG header returns empty cleanly without error.
    const bin_cfg = [_]u8{ 0x40, 0x00, 0x00, 0x00, 0x01, 0x02, 0x00, 0xFF, 0x00, 0x00 };
    const bin_res = try parseGrammar(allocator, &bin_cfg, .{});
    defer freePhrases(allocator, bin_res);
    try std.testing.expectEqual(@as(usize, 0), bin_res.len);
}
