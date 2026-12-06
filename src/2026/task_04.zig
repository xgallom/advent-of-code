const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "04";

pub const std_options: std.Options = .{};

const Char = enum {
    r,
    o,
    y,
    g,
    b,
    v,
    total,
    any,

    pub const default: @This() = .r;

    fn init(c: u8) @This() {
        return switch (c) {
            'r' => .r,
            'o' => .o,
            'y' => .y,
            'g' => .g,
            'b' => .b,
            'v' => .v,
            '?' => .any,
            else => unreachable,
        };
    }

    fn next(self: @This()) @This() {
        assert(self != .any);
        assert(self != .total);
        return @fromBackingInt(@intCast((@backingInt(self) + 1) % @backingInt(Char.total)));
    }
};

const Lines = struct {
    data: std.ArrayList(u8) = .empty,
    index: std.ArrayList(u32) = .empty,
    max_len: usize = 0,

    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        self.data.deinit(gpa);
        self.index.deinit(gpa);
    }

    fn iterator(self: *const @This()) Iterator {
        return .{ .self = self };
    }

    const Iterator = struct {
        self: *const Lines,
        idx: usize = 0,

        fn next(i: *@This()) ?[]const u8 {
            if (i.idx < i.self.index.items.len) {
                defer i.idx += 1;
                const start = i.self.index.items[i.idx];
                const end = if (i.idx == i.self.index.items.len - 1)
                    i.self.data.items.len
                else
                    i.self.index.items[i.idx + 1];
                return i.self.data.items[start..end];
            }
            return null;
        }
    };
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    const aa = init.arena.allocator();
    const args = try init.minimal.args.toSlice(aa);

    var file_name: []const u8 = undefined;
    if (args.len > 1) {
        file_name = try std.fmt.allocPrint(aa, "data/{s}/{s}.txt", .{ year, args[1] });
    } else {
        file_name = try std.fmt.allocPrint(aa, "data/{s}/task_{s}.txt", .{ year, task });
    }

    log.info("Advent of code {s} task {s}", .{ year, task });
    for (args[1..], 1..) |arg, n| log.info("arg {}: {s}", .{ n, arg });

    var data: Lines = .empty;
    defer data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);

    // First star
    {
        var iter = data.iterator();
        const code_buf = try aa.alloc(Char, data.max_len);
        var total: usize = 0;
        while (iter.next()) |s| {
            const code = blk: {
                var idx: usize = 0;
                for (s) |c| {
                    const char: Char = .init(c);
                    code_buf[idx] = char;
                    idx += 1;
                }
                break :blk code_buf[0..idx];
            };
            const min = shortestCode(code);
            total += min;
        }
        log.info("First star: {}", .{total});
    }

    // Second star
    {
        const code_buf = try aa.alloc(Char, data.data.items.len);
        const code = blk: {
            var idx: usize = 0;
            for (data.data.items) |c| {
                const char: Char = .init(c);
                code_buf[idx] = char;
                idx += 1;
            }
            break :blk code_buf[0..idx];
        };
        const min = shortestCode(code);
        log.info("Second star: {}", .{min});
    }
}

fn shortestCode(code: []const Char) usize {
    assert(code.len > 0);
    for (1..code.len) |period| {
        if (periodFits(code, period)) return period;
    }
    return code.len;
}

fn periodFits(code: []const Char, period: usize) bool {
    assert(period > 0);
    assert(period < code.len);
    const count = code.len / period;
    const over = code.len % period;
    for (0..period) |p| {
        var acc: Char = .any;
        for (0..count) |o| {
            const idx = period * o + p;
            const char = code[idx];
            if (char == .any) continue;
            if (acc == .any) acc = char;
            if (acc != char) return false;
        }
        if (p < over) {
            const idx = period * count + p;
            const char = code[idx];
            if (char == .any) continue;
            if (acc == .any) acc = char;
            if (acc != char) return false;
        }
    }
    return true;
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *Lines) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        const idx = data.data.items.len;
        try data.data.appendSlice(gpa, line);
        try data.index.append(gpa, @intCast(idx));
        data.max_len = @max(data.max_len, line.len);
    }
}
