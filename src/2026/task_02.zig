const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "02";

pub const std_options: std.Options = .{};
const invalid_max = std.math.maxInt(u32);

const Waypoint = enum {
    r,
    o,
    y,
    g,
    b,
    v,
    total,

    pub const default: @This() = .r;

    fn init(c: u8) @This() {
        return switch (c) {
            'r' => .r,
            'o' => .o,
            'y' => .y,
            'g' => .g,
            'b' => .b,
            'v' => .v,
            else => unreachable,
        };
    }

    fn next(self: *@This(), to_wp: @This()) usize {
        defer self.* = to_wp;
        return self.step(to_wp);
    }

    fn step(self: @This(), to_wp: @This()) usize {
        const from: usize = @backingInt(self);
        const to: usize = @backingInt(to_wp);
        const ttl: usize = @backingInt(@This().total);
        const dist = (to + ttl - from) % ttl;
        return if (dist == 0) ttl else dist;
    }

    const Map = std.EnumArray(Waypoint, std.EnumArray(Waypoint, u8));
    const map: Map = blk: {
        var result: Map = .initUndefined();
        var iter_from = result.iterator();
        while (iter_from.next()) |e_from| {
            var iter_to = e_from.value.iterator();
            while (iter_to.next()) |e| e.value.* = @intCast(e_from.key.step(e.key));
        }
        break :blk result;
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

    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);

    // First star
    {
        var step: Waypoint = .default;
        var total: usize = 0;
        for (data.items) |c| {
            const to: Waypoint = .init(c);
            total += Waypoint.map.getPtrConst(step).get(to);
            step = to;
        }
        log.info("First star: {}", .{total});
    }

    // Second star
    {
        const Program = std.EnumArray(Waypoint, u32);
        var map = Waypoint.map;
        var program: Program = .initFill(0);
        for (data.items) |c| program.getPtr(.init(c)).* += 1;
        var step: Waypoint = .default;
        var total: usize = 0;
        for (0..data.items.len) |_| {
            const max, const max_dist = blk: {
                var iter = map.getPtr(step).iterator();
                var max: Waypoint = .total;
                var max_dist: u8 = 0;
                while (iter.next()) |e| {
                    if (e.value.* <= max_dist) continue;
                    if (program.get(e.key) == 0) continue;
                    max = e.key;
                    max_dist = e.value.*;
                }
                assert(max != .total);
                break :blk .{ max, max_dist };
            };
            assert(program.get(max) > 0);
            step = max;
            program.getPtr(max).* -= 1;
            total += max_dist;
        }
        log.info("Second star: {}", .{total});
    }
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *std.ArrayList(u8)) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        try data.appendSlice(gpa, line);
    }
}
