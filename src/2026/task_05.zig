const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "05";

pub const std_options: std.Options = .{};
var digit_buf: [128]u8 = undefined;

const max_value = 9999;

const Button = struct {
    type: Type = .invalid,
    from: u8 = 0,
    to: u8 = 0,

    const Type = enum(u8) {
        invalid,
        digit,
        mul,
        div,
        replace,
        oct,
        bksp,
    };

    fn isPrimary(self: @This()) bool {
        return switch (self.type) {
            .digit => true,
            .replace => self.from == 0,
            else => false,
        };
    }

    fn apply(self: Button, value: u64) u64 {
        switch (self.type) {
            .digit => return value * 10 + self.to,
            .mul => return value * self.to,
            .div => return value / self.to,
            .replace => {
                if (value == 0) return if (self.from == 0) self.to else 0;
                var acc = value;
                var end: usize = 0;
                while (acc > 0) : (acc /= 10) {
                    digit_buf[end] = @intCast(acc % 10);
                    end += 1;
                }
                for (digit_buf[0..end]) |*d| {
                    if (d.* == self.from) d.* = self.to;
                }
                acc = 0;
                for (0..end) |r_idx| {
                    const idx = end - r_idx - 1;
                    acc *= 10;
                    acc += digit_buf[idx];
                }
                return acc;
            },
            .oct => {
                if (value == 0) return 0;
                var acc = value;
                var end: usize = 0;
                while (acc > 0) : (acc /= 8) {
                    digit_buf[end] = @intCast(acc % 8);
                    end += 1;
                }
                acc = 0;
                for (0..end) |r_idx| {
                    const idx = end - r_idx - 1;
                    acc *= 10;
                    acc += digit_buf[idx];
                }
                return acc;
            },
            .bksp => return value / 10,
            else => unreachable,
        }
    }

    pub fn format(
        self: @This(),
        writer: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        switch (self.type) {
            .digit => try writer.print("[{}]", .{self.to}),
            .mul => try writer.print("[*{}]", .{self.to}),
            .div => try writer.print("[/{}]", .{self.to}),
            .replace => try writer.print("[{}->{}]", .{ self.from, self.to }),
            .oct => try writer.print("[oct]", .{}),
            .bksp => try writer.print("[bksp]", .{}),
            else => unreachable,
        }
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

    var data: std.ArrayList(Button) = .empty;
    defer data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);
    log.info("Buttons:", .{});
    for (data.items, 0..) |btn, n| log.info("[{}] {f}", .{ n, btn });

    // First star
    {
        const v0: u64 = 0;
        var index: std.AutoHashMapUnmanaged(u64, void) = .empty;
        defer index.deinit(gpa);
        try index.ensureTotalCapacity(
            gpa,
            @intCast(data.items.len * data.items.len * data.items.len +
                data.items.len * data.items.len +
                data.items.len),
        );
        for (data.items) |b0| {
            const v1 = b0.apply(v0);
            index.putAssumeCapacity(v1, {});
            for (data.items) |b1| {
                const v2 = b1.apply(v1);
                index.putAssumeCapacity(v2, {});
                for (data.items) |b2| {
                    const v3 = b2.apply(v2);
                    index.putAssumeCapacity(v3, {});
                }
            }
        }
        var acc: u64 = 0;
        var iter = index.keyIterator();
        while (iter.next()) |v| acc += v.*;
        log.info("First star: {}", .{acc});
    }

    // Second star
    {
        const queue = try aa.alloc(u16, max_value + 1);
        const reached = try aa.alloc(bool, max_value + 1);
        @memset(reached, false);
        var head: usize = 0;
        var tail: usize = 1;
        queue[0] = 0;
        reached[0] = true;
        while (head < tail) : (head += 1) {
            const value = queue[head];
            for (data.items) |button| {
                const next = button.apply(value);
                if (next > max_value) continue;
                if (reached[next]) continue;
                reached[next] = true;
                queue[tail] = @intCast(next);
                tail += 1;
            }
        }
        var acc: u64 = 0;
        for (reached, 0..) |is_reached, value| {
            if (is_reached) acc += value;
        }
        log.info("Second star: {}", .{acc});
    }
}

fn parse(data: []const u8) Button {
    switch (data.len) {
        3 => return .{ .type = .digit, .to = parseDigit(data[1]) },
        4 => return .{
            .type = switch (data[1]) {
                '*' => .mul,
                '/' => .div,
                else => {
                    log.err("failed parsing {s}", .{data});
                    unreachable;
                },
            },
            .to = parseDigit(data[2]),
        },
        5 => if (std.mem.eql(u8, data, "[oct]")) {
            return .{ .type = .oct };
        } else unreachable,
        6 => if (std.mem.eql(u8, data, "[bksp]")) {
            return .{ .type = .bksp };
        } else {
            assert(data[2] == '-');
            assert(data[3] == '>');
            return .{ .type = .replace, .from = parseDigit(data[1]), .to = parseDigit(data[4]) };
        },
        else => {
            log.err("failed parsing {s}", .{data});
            unreachable;
        },
    }
}

fn parseDigit(c: u8) u8 {
    assert(isDigit(c));
    return c - '0';
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *std.ArrayList(Button)) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        var iter = std.mem.splitScalar(u8, line, ' ');
        while (iter.next()) |button| try data.append(gpa, parse(button));
    }
}
