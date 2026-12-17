const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "08";

pub const std_options: std.Options = .{};
const capacity = 1 << 30;
const mask = capacity - 1;

const Data = struct {
    seed: []const u8 = &.{},
    key_idx: usize = 0,
    key_end: usize = 0,
    buf: []u8 = &.{},
    head: usize = 0,
    tail: usize = 0,
    step: usize = 0,

    fn deinit(self: *@This(), gpa: Allocator) void {
        gpa.free(self.seed);
        gpa.free(self.buf);
    }

    fn prepare(self: *@This(), gpa: Allocator) !void {
        self.buf = try gpa.alloc(u8, capacity);
        @memcpy(self.buf[0..self.seed.len], self.seed);
        self.tail = self.seed.len;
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

    var data: Data = .{};
    defer data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);
    try data.prepare(gpa);

    // First star
    {
        log.info("Seed: {s}", .{data.seed});
        log.info("Key offset: {}", .{data.key_idx});
        log.info("Key end: {}", .{data.key_end});
        extend(&data, data.key_end);
        const key = data.buf[data.key_idx..data.key_end];
        log.info("First star: {s}", .{key});
    }

    // Second star
    {
        data.key_idx += 100_000_000_000_000;
        data.key_end += 100_000_000_000_000;
        log.info("Seed: {s}", .{data.seed});
        log.info("Key offset: {}", .{data.key_idx});
        log.info("Key end: {}", .{data.key_end});
        const step = finalStep(&data);
        const src_start = step - 1;
        const src_end = src_start + step;
        const step_end = stepOffset(&data, step);
        const step_start = step_end - step;
        log.info("Final step: {}", .{step});
        log.info("Source end: {}", .{src_end});
        extend(&data, src_end);
        var key_buf: [64]u8 = undefined;
        for (data.key_idx..data.key_end, 0..) |idx, n| {
            const offset = idx - step_start;
            const r_offset = src_end - offset - 1;
            key_buf[n] = data.buf[r_offset];
        }
        log.info("Second star: {s}", .{key_buf[0 .. data.key_end - data.key_idx]});
    }
}

fn extend(data: *Data, end: usize) void {
    while (data.tail < end) {
        data.step += 1;
        for (0..data.step) |n| {
            const r_idx = data.step - n - 1;
            data.buf[data.tail] = data.buf[data.head + r_idx];
            data.tail += 1;
        }
        data.head += 1;
    }
}

fn finalStep(data: *const Data) usize {
    var approx = std.math.sqrt(2 * data.key_end);
    while (stepOffset(data, approx) >= data.key_end) : (approx -= 1) {}
    while (stepOffset(data, approx) < data.key_end) : (approx += 1) {}
    return approx;
}

// https://en.wikipedia.org/wiki/Triangular_number
fn tn(n: u64) u64 {
    return n * (n + 1) / 2;
}

fn stepOffset(data: *const Data, n: u64) u64 {
    return data.seed.len + tn(n);
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *Data) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var n: usize = 0;

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        switch (n) {
            0 => {
                const prefix = "Seed: ";
                assert(std.mem.eql(u8, line[0..prefix.len], prefix));
                data.seed = try gpa.dupe(u8, line[prefix.len..]);
            },
            1 => {
                const prefix = "Password start: ";
                assert(std.mem.eql(u8, line[0..prefix.len], prefix));
                data.key_idx = try std.fmt.parseInt(usize, line[prefix.len..], 10) - 1;
            },
            2 => {
                const prefix = "Password length: ";
                assert(std.mem.eql(u8, line[0..prefix.len], prefix));
                data.key_end = data.key_idx + try std.fmt.parseInt(usize, line[prefix.len..], 10);
            },
            else => unreachable,
        }
        n += 1;
    }
    assert(n == 3);
}
