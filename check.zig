const std = @import("std");
const c = @cImport({
    @cDefine("PCRE2_CODE_UNIT_WIDTH", "8");
    @cInclude("pcre2.h");
});
const Profile = enum { addr, mailbox, legacy, app };
const Patterns = std.EnumArray(Profile, ?*c.pcre2_code_8);
const Bytes = []const u8;

fn compile(allocator: std.mem.Allocator, source: Bytes, profile: Profile) !*c.pcre2_code_8 {
    const pattern = if (profile == .addr) source else blk: {
        const marker = try std.fmt.allocPrint(allocator, "(?<{s}>){{0}}", .{@tagName(profile)});
        const pos = std.mem.indexOf(u8, source, marker) orelse return error.MissingProfile;
        const selected = try allocator.dupe(u8, source);
        selected[pos + marker.len - 2] = '1';
        break :blk selected;
    };
    var err: c_int = undefined;
    var offset: usize = undefined;
    return c.pcre2_compile_8(pattern.ptr, pattern.len, c.PCRE2_EXTENDED | c.PCRE2_UTF, &err, &offset, null) orelse {
        std.debug.print("PCRE2 error {d} at regex byte {d}\n", .{ err, offset });
        return error.CompileFailed;
    };
}

fn string(allocator: std.mem.Allocator, field: Bytes) !Bytes {
    if (field.len < 2 or field[0] != '"' or field[field.len - 1] != '"') return error.ExpectedString;
    return std.json.parseFromSliceLeaky(Bytes, allocator, field, .{});
}

fn check(allocator: std.mem.Allocator, patterns: *const Patterns, line: Bytes) !bool {
    var fields = std.mem.splitScalar(u8, line, '\t');
    const sign = fields.first();
    if (sign.len != 1 or (sign[0] != '+' and sign[0] != '-')) return error.InvalidSign;
    const mode = fields.next() orelse return error.MissingProfile;
    const profile = std.meta.stringToEnum(Profile, mode) orelse return error.UnknownProfile;
    const input = try string(allocator, fields.next() orelse return error.MissingInput);
    const names = [_][:0]const u8{ "local_part", "domain", "display_name", "addr_spec" };
    var expected: [names.len]?Bytes = undefined;
    const local = fields.next();
    if (local) |field| {
        if (sign[0] != '+') return error.UnexpectedCapture;
        expected[0] = try string(allocator, field);
        expected[1] = try string(allocator, fields.next() orelse return error.MissingDomain);
        const display = fields.next() orelse return error.MissingDisplay;
        expected[2] = if (std.mem.eql(u8, display, "null")) null else try string(allocator, display);
        expected[3] = try std.mem.concat(allocator, u8, &.{ expected[0].?, "@", expected[1].? });
        if (fields.next() != null) return error.ExtraField;
    }

    const re = patterns.get(profile).?;
    const data = c.pcre2_match_data_create_from_pattern_8(re, null) orelse return error.OutOfMemory;
    defer c.pcre2_match_data_free_8(data);
    const result = c.pcre2_match_8(re, input.ptr, input.len, 0, 0, data, null);
    if (result == c.PCRE2_ERROR_NOMATCH) return sign[0] == '-';
    if (result <= 0) return error.MatchFailed;
    if (sign[0] == '-') return false;
    if (local == null) return true;

    const offsets = c.pcre2_get_ovector_pointer_8(data);
    for (names, expected) |name, want| {
        const group = c.pcre2_substring_number_from_name_8(re, name.ptr);
        if (group <= 0) return error.UnknownCapture;
        const i: usize = @intCast(2 * group);
        // PCRE2_UNSET is ~(size_t)0. Zig 0.16 cannot import that cast.
        if (offsets[i] == std.math.maxInt(usize)) {
            if (want != null) return false;
        } else {
            const actual = input[offsets[i]..offsets[i + 1]];
            if (!std.mem.eql(u8, actual, want orelse return false)) return false;
        }
    }
    return true;
}

pub fn main(init: std.process.Init) !u8 {
    const allocator = init.arena.allocator();
    const source = try std.Io.Dir.cwd().readFileAlloc(init.io, "email.regex", allocator, .unlimited);
    var patterns = Patterns.initFill(null);
    defer for (patterns.values) |re| c.pcre2_code_free_8(re);
    for (std.enums.values(Profile)) |profile| patterns.set(profile, try compile(allocator, source, profile));

    var in_buf: [8192]u8 = undefined;
    var out_buf: [4096]u8 = undefined;
    var in = std.Io.File.stdin().readerStreaming(init.io, &in_buf);
    var out = std.Io.File.stdout().writerStreaming(init.io, &out_buf);
    var arena = std.heap.ArenaAllocator.init(init.gpa);
    defer arena.deinit();
    var rows: usize = 0;
    var failed = false;
    while (true) {
        defer _ = arena.reset(.retain_capacity);
        var line = std.Io.Writer.Allocating.init(arena.allocator());
        const n = try in.interface.streamDelimiterEnding(&line.writer, '\n');
        if (in.interface.bufferedLen() != 0) in.interface.toss(1) else if (n == 0) break;
        rows += 1;
        const bytes = line.written();
        const ok = check(arena.allocator(), &patterns, std.mem.cutSuffix(u8, bytes, "\r") orelse bytes) catch |err| {
            std.debug.print("row {d}: {s}\n", .{ rows, @errorName(err) });
            return 2;
        };
        try out.interface.print("{s} {d}\n", .{ if (ok) "ok" else "FAIL", rows });
        failed = failed or !ok;
    }
    if (rows == 0) return error.EmptyCorpus;
    try out.interface.flush();
    return @intFromBool(failed);
}
