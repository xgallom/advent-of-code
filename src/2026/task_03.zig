const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "03";

pub const std_options: std.Options = .{};

const sym_tree = '#';

const Map = struct {
    data: std.ArrayList(u8) = .empty,
    rows: u32 = 0,
    cols: u32 = 0,

    const empty: @This() = .{};

    pub fn get(self: *const @This(), row: usize, col: usize) u8 {
        return self.data.items[row * self.cols + col];
    }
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

    var data: Map = .empty;
    defer data.data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);

    // First star
    {
        var total: usize = 0;
        for (0..data.rows) |t| {
            for (0..data.cols) |l| {
                const tl = data.get(t, l) == sym_tree;
                const len = @min(data.rows - t, data.cols - l);
                for (1..len) |d| {
                    const r = l + d;
                    const b = t + d;
                    const tr = data.get(t, r) == sym_tree;
                    const bl = data.get(b, l) == sym_tree;
                    const br = data.get(b, r) == sym_tree;
                    if (tl & tr & bl & br) total += 1;
                }
            }
        }
        log.info("First star: {}", .{total});
    }

    // Second star
    {
        var total: usize = 0;
        for (0..data.rows) |t| {
            for (0..data.cols) |l| {
                const tl = data.get(t, l) == sym_tree;
                for (0..data.rows - t) |yr| {
                    for (1..data.cols - l) |xr| {
                        if (t + yr + xr >= data.rows) continue;
                        if (l < yr) continue;
                        const tr = data.get(t + yr, l + xr) == sym_tree;
                        const bl = data.get(t + xr, l - yr) == sym_tree;
                        const br = data.get(t + yr + xr, l + xr - yr) == sym_tree;
                        if (tl & tr & bl & br) total += 1;
                    }
                }
            }
        }
        log.info("Second star: {}", .{total});
    }
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *Map) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        try data.data.appendSlice(gpa, line);
        if (data.cols > 0) {
            assert(line.len == data.cols);
        } else data.cols = @intCast(line.len);
        data.rows += 1;
    }
}
