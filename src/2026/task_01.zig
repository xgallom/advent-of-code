const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "01";

pub const std_options: std.Options = .{};
const invalid_max = std.math.maxInt(u32);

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

    var data: std.ArrayList(u32) = .empty;
    defer data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);

    const CountHashMap = std.AutoHashMapUnmanaged(u32, u32);
    var counts: CountHashMap = .empty;
    defer counts.deinit(gpa);
    try counts.ensureTotalCapacity(gpa, @intCast(data.items.len));
    for (data.items) |item| {
        const i = counts.getOrPutAssumeCapacity(item);
        if (i.found_existing) {
            i.value_ptr.* += 1;
        } else i.value_ptr.* = 1;
    }

    // First star
    {
        var maxs: [3]CountHashMap.KV = @splat(.{ .key = invalid_max, .value = 0 });
        for (&maxs, 0..) |*max, n| {
            var iter = counts.iterator();
            loop: while (iter.next()) |e| {
                for (maxs[0..n]) |old_max| if (e.key_ptr.* == old_max.key) continue :loop;
                if (max.value < e.value_ptr.*) max.* = .{ .key = e.key_ptr.*, .value = e.value_ptr.* };
            }
        }
        var result: u64 = 1;
        for (&maxs) |max| result *= max.key;
        log.info("First star: {}", .{result});
    }

    // Second star
    {
        var mins: [3]CountHashMap.KV = @splat(.{ .key = invalid_max, .value = std.math.maxInt(u32) });
        for (&mins, 0..) |*min, n| {
            var iter = counts.iterator();
            loop: while (iter.next()) |e| {
                for (mins[0..n]) |old_max| if (e.key_ptr.* == old_max.key) continue :loop;
                if (min.value > e.value_ptr.*) min.* = .{ .key = e.key_ptr.*, .value = e.value_ptr.* };
            }
        }
        var result: u64 = 1;
        for (&mins) |min| result *= min.key;
        log.info("Second star: {}", .{result});
    }
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *std.ArrayList(u32)) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        try data.append(gpa, try std.fmt.parseInt(u32, line, 10));
    }
}
