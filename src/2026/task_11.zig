const std = @import("std");

const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "11";

pub const std_options: std.Options = .{};
const Lit = i64;
const Acc = i128;
const AccU = u128;
const acc_init: Acc = 2026;
const acc_min: Acc = std.math.minInt(Acc);
const acc_max: Acc = std.math.maxInt(Acc);

const Op = enum {
    add_lit,
    sub_acc,
};

const Cond = enum {
    none,
    lt,
    gt,
};

const Interval = struct {
    lo: Acc,
    hi: Acc,
};

const Instruction = struct {
    op: Op,
    cond: Cond = .none,
    lit: Lit,
    cond_lit: Lit = 0,

    fn addLit(lit: Lit) @This() {
        return .{ .op = .add_lit, .lit = lit };
    }

    fn subAcc(lit: Lit) @This() {
        return .{ .op = .sub_acc, .lit = lit };
    }

    fn lt(self: *@This(), cond_lit: Lit) void {
        self.cond = .lt;
        self.cond_lit = cond_lit;
    }

    fn gt(self: *@This(), cond_lit: Lit) void {
        self.cond = .gt;
        self.cond_lit = cond_lit;
    }

    fn image(self: @This(), acc: Acc) Acc {
        return if (self.passes(acc)) self.compute(acc) else acc;
    }

    fn compute(self: @This(), acc: Acc) Acc {
        return switch (self.op) {
            .add_lit => acc + self.lit,
            .sub_acc => self.lit - acc,
        };
    }

    fn passes(self: @This(), acc: Acc) bool {
        return switch (self.cond) {
            .none => true,
            .lt => acc < self.cond_lit,
            .gt => acc > self.cond_lit,
        };
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.writeAll("acc = ");
        switch (self.op) {
            .add_lit => try writer.print("acc + {}", .{self.lit}),
            .sub_acc => try writer.print("{} - acc", .{self.lit}),
        }
        switch (self.cond) {
            .none => {},
            .lt => try writer.print(" if acc < {}", .{self.cond_lit}),
            .gt => try writer.print(" if acc > {}", .{self.cond_lit}),
        }
    }
};

const Data = struct {
    insts: []Instruction = &.{},

    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        gpa.free(self.insts);
        self.* = .{};
    }

    fn applyAll(self: @This(), init: Acc) Acc {
        var acc = init;
        for (self.insts) |inst| acc = inst.image(acc);
        return acc;
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (self.insts, 0..) |inst, idx| try writer.print("{}: {f}\n", .{ idx, inst });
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

    var data: Data = .empty;
    defer data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);
    const t_start = std.Io.Timestamp.now(io, .awake);
    log.info("data:\n{f}", .{data});

    // First star
    {
        const acc = data.applyAll(acc_init);
        log.info("First star: {}", .{acc});
    }

    // Second star
    {
        const count = try countPreImages(gpa, data.insts, acc_init);
        log.info("Second star: {}", .{count});
    }

    const t_end = std.Io.Timestamp.now(io, .awake);
    log.info("Run took {f}", .{t_start.durationTo(t_end)});
}

fn countPreImages(gpa: Allocator, insts: []const Instruction, init: Acc) !AccU {
    const runs = try gpa.alloc(Runs, 2);
    defer gpa.free(runs);
    var src = &runs[0];
    var dst = &runs[1];
    runs[0].len = 0;
    runs[1].len = 0;
    src.push(.{ .lo = init, .hi = init });
    for (0..insts.len) |r_idx| {
        const idx = insts.len - r_idx - 1;
        preImage(insts[idx], dst, src);
        const s = stats(dst);
        log.info(
            "inst idx {}: <{}, {}> {} total, {} runs",
            .{ idx, s.lo, s.hi, s.count, s.runs },
        );
        std.mem.swap(*Runs, &src, &dst);
    }
    return src.count();
}

const Runs = struct {
    lo: [capacity]Lit = undefined,
    hi: [capacity]Lit = undefined,
    len: usize = 0,

    const empty: @This() = .{};
    const capacity = 1 << 17;

    fn push(self: *@This(), item: Interval) void {
        assert(item.lo <= item.hi);
        if (self.len > 0) {
            const last = self.len - 1;
            assert(item.lo > self.hi[last]);
            if (item.lo == self.hi[last] + 1) {
                self.hi[last] = @intCast(item.hi);
                return;
            }
        }
        assert(self.len < capacity);
        self.lo[self.len] = @intCast(item.lo);
        self.hi[self.len] = @intCast(item.hi);
        self.len += 1;
    }

    fn count(self: *const Runs) AccU {
        var total: AccU = 0;
        for (self.lo[0..self.len], self.hi[0..self.len]) |lo, hi| {
            total += @intCast(hi - lo + 1);
        }
        return total;
    }
};

fn preImage(inst: Instruction, dst: *Runs, src: *const Runs) void {
    dst.len = 0;
    switch (inst.cond) {
        .none => preImageTransform(dst, src, inst.op, inst.lit),
        else => preImageCond(inst, dst, src),
    }
}

fn preImageTransform(dst: *Runs, src: *const Runs, op: Op, lit: Lit) void {
    switch (op) {
        .add_lit => for (src.lo[0..src.len], src.hi[0..src.len]) |lo, hi| {
            const x = preImageInterval(.{ .lo = lo, .hi = hi }, lit, .add_lit);
            dst.push(x);
        },
        .sub_acc => for (0..src.len) |r_idx| {
            const idx = src.len - r_idx - 1;
            const x = preImageInterval(.{ .lo = src.lo[idx], .hi = src.hi[idx] }, lit, .sub_acc);
            dst.push(x);
        },
    }
}

fn preImageCond(inst: Instruction, dst: *Runs, src: *const Runs) void {
    const identity: Interval, const transform: Interval = switch (inst.cond) {
        .none => unreachable,
        .lt => .{ .{ .lo = inst.cond_lit, .hi = acc_max }, .{ .lo = acc_min, .hi = inst.cond_lit - 1 } },
        .gt => .{ .{ .lo = acc_min, .hi = inst.cond_lit }, .{ .lo = inst.cond_lit + 1, .hi = acc_max } },
    };
    switch (inst.op) {
        inline else => |op| {
            var i_idx: usize = 0;
            var t_idx: usize = 0;
            var i = nextIdentity(src, &i_idx, identity);
            var t = nextTransform(src, &t_idx, transform, inst.lit, op);
            while (i != null or t != null) {
                const take_i = if (i == null) false else if (t == null) true else i.?.lo < t.?.lo;
                if (take_i) {
                    dst.push(i.?);
                    i = nextIdentity(src, &i_idx, identity);
                } else {
                    dst.push(t.?);
                    t = nextTransform(src, &t_idx, transform, inst.lit, op);
                }
            }
        },
    }
}

inline fn nextIdentity(src: *const Runs, i_idx: *usize, identity: Interval) ?Interval {
    while (i_idx.* < src.len) {
        const idx = i_idx.*;
        const int: Interval = .{ .lo = @max(src.lo[idx], identity.lo), .hi = @min(src.hi[idx], identity.hi) };
        i_idx.* += 1;
        if (int.lo <= int.hi) return int;
    }
    return null;
}

inline fn nextTransform(src: *const Runs, t_idx: *usize, transform: Interval, lit: Lit, comptime op: Op) ?Interval {
    while (t_idx.* < src.len) {
        const idx = switch (comptime op) {
            .add_lit => t_idx.*,
            .sub_acc => src.len - t_idx.* - 1,
        };
        const x = preImageInterval(.{ .lo = src.lo[idx], .hi = src.hi[idx] }, lit, op);
        const int: Interval = .{ .lo = @max(x.lo, transform.lo), .hi = @min(x.hi, transform.hi) };
        t_idx.* += 1;
        if (int.lo <= int.hi) return int;
    }
    return null;
}

inline fn preImageInterval(i: Interval, lit: Lit, comptime op: Op) Interval {
    return switch (comptime op) {
        .add_lit => .{ .lo = i.lo - lit, .hi = i.hi - lit },
        .sub_acc => .{ .lo = lit - i.hi, .hi = lit - i.lo },
    };
}

fn stats(src: *const Runs) struct { lo: Acc, hi: Acc, count: AccU, runs: AccU } {
    var lo = acc_max;
    var hi = acc_min;
    var count: AccU = 0;
    for (src.lo[0..src.len], src.hi[0..src.len]) |s_lo, s_hi| {
        lo = @min(lo, s_lo);
        hi = @max(hi, s_hi);
        count += @intCast(s_hi - s_lo + 1);
    }
    return .{ .lo = lo, .hi = hi, .count = count, .runs = src.len };
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *Data) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var insts: std.ArrayList(Instruction) = .empty;
    defer insts.deinit(gpa);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        try parse(gpa, &insts, line);
    }
    data.insts = try insts.toOwnedSlice(gpa);
}

fn parse(gpa: Allocator, insts: *std.ArrayList(Instruction), line: []const u8) !void {
    const inst = try insts.addOne(gpa);
    var buf = line;
    try skipString(&buf, "acc = ");
    if (hasString(&buf, "acc + ")) {
        const lit = try parseNumber(Lit, &buf);
        inst.* = .addLit(lit);
    } else {
        const lit = try parseNumber(Lit, &buf);
        try skipString(&buf, " - acc");
        inst.* = .subAcc(lit);
    }
    if (hasString(&buf, " if acc ")) {
        if (hasString(&buf, "< ")) {
            const cond_lit = try parseNumber(Lit, &buf);
            inst.lt(cond_lit);
        } else {
            try skipString(&buf, "> ");
            const cond_lit = try parseNumber(Lit, &buf);
            inst.gt(cond_lit);
        }
    }
    assert(buf.len == 0);
}

fn parseNumber(comptime T: type, buf: *[]const u8) !T {
    const end = for (buf.*, 0..) |c, idx| {
        if (c == ' ') break idx;
    } else buf.len;
    defer buf.* = buf.*[end..];
    return std.fmt.parseInt(T, buf.*[0..end], 10);
}

fn skipString(buf: *[]const u8, str: []const u8) !void {
    if (!hasString(buf, str)) return error.InvalidFormat;
}

fn hasString(buf: *[]const u8, str: []const u8) bool {
    if (buf.len < str.len) return false;
    if (!std.mem.eql(u8, buf.*[0..str.len], str)) return false;
    buf.* = buf.*[str.len..];
    return true;
}
