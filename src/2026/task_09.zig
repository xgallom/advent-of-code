const builtin = @import("builtin");
const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "09";

pub const std_options: std.Options = .{};
const debug_output = false;

// degree - number of inbound traces
// free - number of empty or inbound traces
// free >= degree
// types:
// empty free 4 degree 0
// obstacle free 0 degree 0
// determined (only 2 free or traces) free == 2
// connectable (2 traces, any amount of free) degree == 2
// undeterminable (3 or more traces, or 1 or less free) degree > 2 or free < 2

const Dir = enum {
    r,
    d,
    l,
    u,

    fn fromFirstTo(m: u4) @This() {
        assert(@popCount(m) > 0);
        return @fromBackingInt(@intCast(@ctz(m)));
    }

    fn fromMaskTo(m: u4) @This() {
        return switch (m) {
            maskTo(.r) => .r,
            maskTo(.d) => .d,
            maskTo(.l) => .l,
            maskTo(.u) => .u,
            else => unreachable,
        };
    }

    fn invert(dir: @This()) @This() {
        return @fromBackingInt(@backingInt(dir) ^ 0x2);
    }

    test invert {
        std.testing.expectEqual(Dir.r, Dir.l.invert());
        std.testing.expectEqual(Dir.d, Dir.u.invert());
        std.testing.expectEqual(Dir.l, Dir.r.invert());
        std.testing.expectEqual(Dir.u, Dir.d.invert());
    }

    fn maskTo(dir: @This()) u4 {
        return @as(u4, 1) << @backingInt(dir);
    }

    fn maskFrom(dir: @This()) u4 {
        return dir.invert().maskTo();
    }

    var offsets: std.EnumArray(@This(), i16) = .initUndefined();
    fn idxOffset(dir: @This(), idx: usize) u16 {
        return @intCast(@as(i16, @intCast(idx)) + offsets.get(dir));
    }

    fn offset(dir: @This()) Coords {
        return switch (dir) {
            .r => .{ .x = 1, .y = 0 },
            .d => .{ .x = 0, .y = 1 },
            .l => .{ .x = -1, .y = 0 },
            .u => .{ .x = 0, .y = -1 },
        };
    }
};

const Surround = std.EnumArray(Dir, u8);

const sym = struct {
    const empty: u8 = 0x00;
    const obs: u8 = 0x10;
    const u: u8 = 0x08;
    const l: u8 = 0x04;
    const d: u8 = 0x02;
    const r: u8 = 0x01;

    fn fromChar(c: u8) u8 {
        return switch (c) {
            '#' => obs,
            'J' => u | l,
            '|' => u | d,
            'L' => u | r,
            '7' => l | d,
            '-' => l | r,
            'F' => d | r,
            '.' => empty,
            else => unreachable,
        };
    }

    fn toString(s: u8) []const u8 {
        return switch (s) {
            empty => ".",
            u | l => "\u{2518}",
            u | d => "\u{2502}",
            u | r => "\u{2514}",
            l | d => "\u{2510}",
            l | r => "\u{2500}",
            d | r => "\u{250C}",
            u => "v",
            l => ">",
            d => "^",
            r => "<",
            obs => "\u{2588}",
            else => "?",
        };
    }

    fn printTime(s: u8) u64 {
        return switch (s) {
            u | l => 13,
            u | d => 2,
            u | r => 11,
            l | d => 7,
            l | r => 3,
            d | r => 5,
            else => 0,
        };
    }
};

const frag = struct {
    const no_end = std.math.maxInt(u16);
    const completed = no_end - 1;

    fn isOpen(oe: u16) bool {
        return oe != completed;
    }

    fn isLoopEnd(oe: u16) bool {
        return oe < completed;
    }
};

const Mask = packed struct(u8) {
    on: u4,
    free: u4,

    const empty: @This() = .{ .on = 0, .free = 0xf };
    const obs: @This() = .{ .on = 0, .free = 0 };

    fn toSym(m: @This(), comptime behavior: enum { output, keep_endpoints }) u8 {
        return if (m.free == 0)
            sym.obs
        else if (behavior == .output and @popCount(m.on) != 2)
            sym.empty
        else
            m.on;
    }

    fn toString(m: @This()) []const u8 {
        return sym.toString(m.toSym(.keep_endpoints));
    }
};

const Data = struct {
    buf: []u8 = &.{},
    rows: u32 = 0,
    cols: u32 = 0,

    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        gpa.free(self.buf);
        self.* = .{};
    }

    fn at(self: @This(), y: usize, x: usize) *u8 {
        assert(y < self.rows);
        assert(x < self.cols);
        return &self.buf[y * self.cols + x];
    }

    fn surround(self: @This(), y: usize, x: usize) Surround {
        return .init(.{
            .r = self.surroundAt(y, x, .r),
            .d = self.surroundAt(y, x, .d),
            .l = self.surroundAt(y, x, .l),
            .u = self.surroundAt(y, x, .u),
        });
    }

    fn surroundAt(self: @This(), y: usize, x: usize, comptime dir: Dir) u8 {
        return switch (dir) {
            .r => if (x >= self.cols - 1) sym.obs else self.at(y, x + 1).*,
            .d => if (y >= self.rows - 1) sym.obs else self.at(y + 1, x).*,
            .l => if (x <= 0) sym.obs else self.at(y, x - 1).*,
            .u => if (y <= 0) sym.obs else self.at(y - 1, x).*,
        };
    }

    fn line(self: @This(), y: usize) []u8 {
        return self.buf[y * self.cols ..][0..self.cols];
    }

    fn remap(self: @This()) void {
        for (self.buf) |*c| c.* = sym.fromChar(c.*);
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.rows) |y| {
            for (self.line(y)) |s| try writer.writeAll(sym.toString(s));
            try writer.writeByte('\n');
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

    var data: Data = .empty;
    defer data.deinit(gpa);
    try readFile(file_name, io, gpa, &data);
    const t_start = std.Io.Timestamp.now(io, .awake);

    Dir.offsets = .init(.{
        .r = 1,
        .d = @intCast(data.cols),
        .l = -1,
        .u = -@as(i16, @intCast(data.cols)),
    });

    data.remap();
    if (debug_output) log.info("dimensions: {}x{} ({})", .{ data.rows, data.cols, data.rows * data.cols });
    log.info("data:\n{f}", .{data});

    var edges_required: u32 = 0;
    var masks = try makeMasks(aa, data, &edges_required);
    defer masks.deinit(aa);

    // First star
    {
        log.info("resolve", .{});
        try resolve(aa, masks);
        try validate(data, masks);
        masks.write(data);
        if (debug_output) log.info("masks:\n{f}", .{masks});
        log.info("data:\n{f}", .{data});
        const pt = printTime(masks);
        log.info("First star: {}", .{pt});
    }

    // Second star
    {
        var edges_on: u32 = undefined;
        var fragments = try makeFragments(aa, &masks, &edges_on);
        defer fragments.deinit(aa);
        if (debug_output) log.info("fragments:\n{f}", .{fragments});
        if (debug_output) log.info("edges on: {}/{} ({})", .{ edges_on, edges_required, edges_required - edges_on });
        log.info("solve", .{});
        try solve(gpa, aa, masks, fragments, edges_on, edges_required);
        masks.write(data);
        if (debug_output) log.info("masks:\n{f}", .{masks});
        log.info("data:\n{f}", .{data});
        const pt = printTime(masks);
        log.info("Second star: {}", .{pt});
    }

    const t_end = std.Io.Timestamp.now(io, .awake);
    log.info("Run took {f}", .{t_start.durationTo(t_end)});
}

const Masks = struct {
    buf: []Mask = &.{},
    rows: u32 = 0,
    cols: u32 = 0,

    const empty: @This() = .{};

    fn init(aa: Allocator, rows: usize, cols: usize) !@This() {
        const self: @This() = .{
            .buf = try aa.alloc(Mask, rows * cols),
            .rows = @intCast(rows),
            .cols = @intCast(cols),
        };
        @memset(self.buf, .obs);
        return self;
    }

    fn deinit(self: *@This(), aa: Allocator) void {
        aa.free(self.buf);
        self.* = .{};
    }

    fn write(self: @This(), data: Data) void {
        assert(data.rows == self.rows);
        assert(data.cols == self.cols);
        for (0..self.rows) |y| {
            for (0..self.cols) |x| {
                const m = self.at(y, x);
                data.at(y, x).* = m.toSym(if (debug_output) .keep_endpoints else .output);
            }
        }
    }

    fn at(self: @This(), y: usize, x: usize) *Mask {
        assert(y < self.rows);
        assert(x < self.cols);
        return &self.buf[y * self.cols + x];
    }

    fn line(self: @This(), y: usize) []Mask {
        return self.buf[y * self.cols ..][0..self.cols];
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.rows) |y| {
            for (0..self.cols) |x| {
                const s = self.at(y, x);
                try writer.print("{x}{x}{s} ", .{ s.free, s.on, s.toString() });
            }
            try writer.writeByte('\n');
        }
    }
};

fn makeMasks(aa: Allocator, data: Data, edges_required: *u32) !Masks {
    var ms: Masks = try .init(aa, data.rows, data.cols);
    errdefer ms.deinit(aa);
    edges_required.* = 0;
    for (0..ms.rows) |y| {
        for (data.line(y), 0..) |s, x| {
            if (s == sym.obs) continue;
            edges_required.* += 1;
            if (s != sym.empty) {
                ms.at(y, x).* = .{
                    .on = @intCast(s),
                    .free = @intCast(s),
                };
                continue;
            }
            const sur = data.surround(y, x);
            var on: u4 = 0;
            var free: u4 = 0;
            for (0..4) |dir_n| {
                const dir: Dir = @fromBackingInt(@intCast(dir_n));
                if (sur.get(dir) & dir.maskFrom() != 0) {
                    on |= dir.maskTo();
                    free |= dir.maskTo();
                } else if (sur.get(dir) == sym.empty) {
                    free |= dir.maskTo();
                }
            }
            ms.at(y, x).* = .{ .on = on, .free = free };
        }
    }
    return ms;
}

fn printTime(ms: Masks) u64 {
    var sum: u64 = 0;
    for (0..ms.rows) |y| {
        for (ms.line(y), 0..) |m, x| {
            const pt = sym.printTime(m.toSym(.output));
            sum += pt * (1 + y + 1000 * x);
        }
    }
    return sum;
}

const Queue = struct {
    buf: []Item = &.{},
    head: u32 = 0,
    tail: u32 = 0,

    const Item = struct {
        idx: u16,
        dir: Dir,
        op: Operation,

        const Operation = enum { set, clr };
    };

    fn init(aa: Allocator, ms: Masks) !@This() {
        return .{ .buf = try aa.alloc(Item, ms.rows * ms.cols * 8) };
    }

    fn deinit(q: *@This(), aa: Allocator) void {
        aa.free(q.buf);
        q.* = .{};
    }

    fn reset(q: *@This()) void {
        q.head = 0;
        q.tail = 0;
    }

    fn push(q: *@This(), item: Item) void {
        assert(q.tail < q.buf.len);
        q.buf[q.tail] = item;
        q.tail += 1;
    }

    fn pop(q: *@This()) ?Item {
        if (q.head >= q.tail) return null;
        defer q.head += 1;
        return q.buf[q.head];
    }

    fn popLast(q: *@This()) ?Item {
        if (q.tail == 0) return null;
        q.tail -= 1;
        return q.buf[q.tail];
    }
};

fn resolve(aa: Allocator, ms: Masks) !void {
    var q: Queue = try .init(aa, ms);
    defer q.deinit(aa);
    var was_modified = true;
    while (was_modified) {
        was_modified = false;
        q.reset();
        for (ms.buf, 0..) |*m, idx| {
            if (m.on == m.free) continue;
            if (@popCount(m.free) == 2) {
                was_modified = true;
                propagate(&q, m, @intCast(idx), .set);
            } else if (@popCount(m.on) == 2) {
                was_modified = true;
                propagate(&q, m, @intCast(idx), .clr);
            }
        }
        while (q.pop()) |i| {
            const m = &ms.buf[i.idx];
            switch (i.op) {
                .set => {
                    const mask = i.dir.maskTo();
                    if (m.on & mask == 0) {
                        was_modified = true;
                        m.on |= mask;
                        if (@popCount(m.on) > 2) {
                            log.debug("on overflow at {}: {}", .{ i.idx, m.on });
                            unreachable;
                        }
                        if (@popCount(m.on) == 2) propagate(&q, m, i.idx, .clr);
                    }
                },
                .clr => {
                    const mask = i.dir.maskTo();
                    if (m.free & mask != 0) {
                        was_modified = true;
                        m.free &= ~mask;
                        if (@popCount(m.free) == 2) propagate(&q, m, i.idx, .set);
                    }
                },
            }
        }
    }
}

fn propagate(q: *Queue, m: *Mask, idx: u16, comptime op: Queue.Item.Operation) void {
    const toggled = m.free ^ m.on;
    switch (op) {
        .set => m.on = m.free,
        .clr => m.free = m.on,
    }
    for (0..4) |dir_n| {
        const dir: Dir = @fromBackingInt(@intCast(dir_n));
        if (toggled & dir.maskTo() != 0) q.push(.{
            .idx = dir.idxOffset(idx),
            .dir = dir.invert(),
            .op = op,
        });
    }
}

fn validate(data: Data, ms: Masks) !void {
    for (data.buf, ms.buf, 0..) |s, m, idx| {
        if (s == sym.obs) continue;
        const pc_on = @popCount(m.on);
        const pc_free = @popCount(m.free);
        if (pc_free < 2) {
            log.err("no free out trace detected: {f}, {x} {x}", .{ Coords.fromIndex(idx, data.cols), m.on, m.free });
            return error.NoSolution;
        }
        if (pc_on > 2) {
            log.err(
                "trace with more than 2 edges detected: {f}, {x} {x}",
                .{ Coords.fromIndex(idx, data.cols), m.on, m.free },
            );
            return error.InvalidState;
        }
        if (pc_on == 2) {
            if (m.on != m.free) {
                log.err("invalid trace detected: {f}, {x} {x}", .{ Coords.fromIndex(idx, data.cols), m.on, m.free });
                return error.InvalidState;
            }
        }
    }
}

const Fragments = struct {
    buf: []u16 = &.{},
    rows: u32 = 0,
    cols: u32 = 0,

    fn init(aa: Allocator, ms: Masks) !@This() {
        return .{
            .buf = try aa.alloc(u16, ms.rows * ms.cols),
            .rows = @intCast(ms.rows),
            .cols = @intCast(ms.cols),
        };
    }

    fn deinit(self: *@This(), aa: Allocator) void {
        aa.free(self.buf);
        self.* = .{};
    }

    fn at(self: @This(), y: usize, x: usize) *u16 {
        assert(y < self.rows);
        assert(x < self.cols);
        return &self.buf[y * self.cols + x];
    }

    fn line(self: @This(), y: usize) []u16 {
        return self.buf[y * self.cols ..][0..self.cols];
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.rows) |y| {
            for (self.line(y)) |oe| {
                if (frag.isLoopEnd(oe)) {
                    try writer.print("{f} ", .{Coords.fromIndex(oe, self.cols)});
                } else {
                    try writer.writeAll(if (oe == frag.completed) "con " else "mul ");
                }
            }
            try writer.writeByte('\n');
        }
    }
};

fn makeFragments(aa: Allocator, ms: *Masks, edges_on: *u32) !Fragments {
    var fs: Fragments = try .init(aa, ms.*);
    errdefer fs.deinit(aa);
    @memset(fs.buf, frag.no_end);
    edges_on.* = 0;
    for (ms.buf, fs.buf, 0..) |*m, *oe, idx| {
        const pc = @popCount(m.on);
        if (pc == 2) {
            oe.* = frag.completed;
            edges_on.* += 1;
            continue;
        }
        if (pc != 1 or oe.* != frag.no_end) continue;
        follow(ms, fs, m, oe, @intCast(idx));
        edges_on.* += 1;
    }
    return fs;
}

fn follow(ms: *Masks, fs: Fragments, s_m: *const Mask, s_oe: *u16, s_idx: u16) void {
    var to: Dir = .fromMaskTo(s_m.on);
    var walk = to.idxOffset(s_idx);
    while (true) {
        const m = ms.buf[walk];
        if (@popCount(m.on) == 1) {
            const d_oe = &fs.buf[walk];
            assert(d_oe.* == frag.no_end);
            s_oe.* = walk;
            d_oe.* = s_idx;
            return;
        }
        const new_to = m.on ^ to.maskFrom();
        assert(@popCount(new_to) == 1);
        to = .fromMaskTo(new_to);
        walk = to.idxOffset(walk);
    }
}

const BranchStack = struct {
    buf: []align(@alignOf(u16)) u8 = &.{},
    items: []Item = &.{},
    stride: usize = 0,
    rows: u32 = 0,
    cols: u32 = 0,
    head: u32 = 0,

    const Item = struct {
        edges_on: u32,
        idx: u16 = std.math.maxInt(u16),
        dir: Dir = undefined,
    };

    const State = struct {
        ms: Masks,
        fs: Fragments,
        item: *Item,
    };

    fn init(gpa: Allocator, aa: Allocator, ms: Masks, fs: Fragments, edges_on: u32, edges_required: u32) !@This() {
        assert(ms.rows == fs.rows);
        assert(ms.cols == fs.cols);
        assert(edges_required > edges_on);
        const cap = edges_required - edges_on;
        const stride = std.mem.alignForward(usize, ms.rows * ms.cols * (@sizeOf(u16) + @sizeOf(Mask)), @alignOf(u16));
        const self: @This() = .{
            .buf = try gpa.alignedAlloc(u8, .fromByteUnits(@alignOf(u16)), cap * stride),
            .items = try aa.alloc(Item, cap),
            .head = 0,
            .rows = ms.rows,
            .cols = ms.cols,
            .stride = stride,
        };
        const i = self.get();
        i.item.* = .{ .edges_on = edges_on };
        @memcpy(i.ms.buf, ms.buf);
        @memcpy(i.fs.buf, fs.buf);
        return self;
    }

    fn deinit(self: *@This(), gpa: Allocator, aa: Allocator) void {
        gpa.free(self.buf);
        aa.free(self.items);
        self.* = .{};
    }

    fn push(self: *@This(), idx: u16, dir: Dir) *Item {
        assert(idx != std.math.maxInt(u16));
        const parent = self.items[self.head].edges_on;
        self.head += 1;
        assert(self.head < self.items.len);
        self.items[self.head] = .{ .edges_on = parent, .idx = idx, .dir = dir };
        @memcpy(self.slice(self.head), self.slice(self.head - 1));
        return &self.items[self.head];
    }

    fn pop(self: *@This()) ?Item {
        if (self.head == 0) return null;
        defer self.head -= 1;
        return self.items[self.head];
    }

    fn get(self: *const @This()) State {
        assert(self.head < self.items.len);
        const buf = self.slice(self.head);
        return .{
            .ms = self.masks(buf),
            .fs = self.fragments(buf),
            .item = &self.items[self.head],
        };
    }

    fn slice(self: *const @This(), idx: usize) []align(@alignOf(u16)) u8 {
        return @alignCast(self.buf[idx * self.stride ..][0..self.stride]);
    }

    fn masks(self: *const @This(), buf: []align(@alignOf(u16)) u8) Masks {
        const start = self.rows * self.cols * @sizeOf(u16);
        const len = self.rows * self.cols * @sizeOf(Mask);
        return .{
            .buf = @ptrCast(buf[start..][0..len]),
            .rows = self.rows,
            .cols = self.cols,
        };
    }

    fn fragments(self: *const @This(), buf: []align(@alignOf(u16)) u8) Fragments {
        const end = self.rows * self.cols * @sizeOf(u16);
        return .{
            .buf = @ptrCast(@alignCast(buf[0..end])),
            .rows = self.rows,
            .cols = self.cols,
        };
    }
};

fn solve(gpa: Allocator, aa: Allocator, ms: Masks, fs: Fragments, init_edges_on: u32, edges_required: u32) !void {
    if (init_edges_on == edges_required) return;
    assert(init_edges_on < edges_required);
    var st: BranchStack = try .init(gpa, aa, ms, fs, init_edges_on, edges_required);
    defer st.deinit(gpa, aa);
    var q: Queue = try .init(aa, ms);
    defer q.deinit(aa);
    if (init_edges_on + 1 != edges_required) {
        const ss = st.get();
        for (ss.ms.buf, ss.fs.buf, 0..) |s_m, s_oe, s_idx| {
            if (@popCount(s_m.on) == 1 and s_idx < s_oe) forbidLoop(&q, ss, @intCast(s_idx), s_oe);
        }
    }
    loop: while (true) {
        while (q.popLast()) |qi| {
            const ss = st.get();
            switch (qi.op) {
                .set => switch (solveSet(&q, ss, qi.idx, qi.dir, edges_required)) {
                    .skip => continue,
                    .contradiction => if (st.pop()) |old_i| {
                        q.reset();
                        q.push(.{
                            .idx = old_i.idx,
                            .dir = old_i.dir,
                            .op = .clr,
                        });
                    } else return error.NoSolution,
                    .solution => break :loop,
                },
                .clr => switch (solveClr(&q, ss, qi.idx, qi.dir)) {
                    .skip => continue,
                    .contradiction => if (st.pop()) |old_i| {
                        q.reset();
                        q.push(.{
                            .idx = old_i.idx,
                            .dir = old_i.dir,
                            .op = .clr,
                        });
                    } else return error.NoSolution,
                },
            }
        }
        {
            const ss = st.get();
            for (ss.ms.buf, ss.fs.buf, 0..) |s_ms, s_eo, s_idx| {
                if (@popCount(s_ms.on) != 1) continue;
                const free = s_ms.free & ~s_ms.on;
                const dir: Dir = .fromFirstTo(free);
                const d_idx = dir.idxOffset(s_idx);
                assert(s_eo != d_idx or ss.item.edges_on + 1 == edges_required);
                if (@popCount(free) > 1) _ = st.push(@intCast(s_idx), dir);
                q.push(.{
                    .idx = @intCast(s_idx),
                    .dir = dir,
                    .op = .set,
                });
                break;
            } else return error.NoSolution;
        }
    }
    {
        const ss = st.get();
        @memcpy(ms.buf, ss.ms.buf);
        @memcpy(fs.buf, ss.fs.buf);
    }
}

fn solveSet(
    q: *Queue,
    ss: BranchStack.State,
    s_idx: u16,
    dir: Dir,
    edges_required: u32,
) enum { skip, contradiction, solution } {
    const s_m = &ss.ms.buf[s_idx];
    const s_oe = &ss.fs.buf[s_idx];
    const d_idx = dir.idxOffset(s_idx);
    const d_m = &ss.ms.buf[d_idx];
    const d_oe = &ss.fs.buf[d_idx];
    if (s_m.on & dir.maskTo() != 0) return .skip;
    assert(d_m.on & dir.maskFrom() == 0);
    if (s_m.free & dir.maskTo() == 0) return .contradiction;
    const s_pc = @popCount(s_m.on);
    const d_pc = @popCount(d_m.on);
    assert(s_pc <= 2 and d_pc <= 2);
    if (s_pc == 2 or d_pc == 2) return .contradiction;
    if (d_oe.* == s_idx) {
        assert(s_oe.* == d_idx);
        if (ss.item.edges_on + 1 != edges_required) return .contradiction;
    }
    const a = if (s_pc == 1) s_oe.* else s_idx;
    const b = if (d_pc == 1) d_oe.* else d_idx;
    s_m.on |= dir.maskTo();
    d_m.on |= dir.maskFrom();
    ss.fs.buf[a] = b;
    ss.fs.buf[b] = a;
    if (s_pc == 1) s_oe.* = frag.completed;
    if (d_pc == 1) d_oe.* = frag.completed;
    ss.item.edges_on += 1;
    if (ss.item.edges_on == edges_required) return .solution;
    if (ss.item.edges_on + 1 < edges_required) forbidLoop(q, ss, a, b);
    propagateSet(q, ss, s_idx);
    propagateSet(q, ss, d_idx);
    return .skip;
}

fn propagateSet(q: *Queue, ss: BranchStack.State, s_idx: u16) void {
    const s_m = ss.ms.buf[s_idx];
    if (@popCount(s_m.on) != 2) return;
    const off = ~s_m.on & s_m.free;
    for (0..4) |dir_n| {
        const dir: Dir = @fromBackingInt(@intCast(dir_n));
        if (off & dir.maskTo() != 0) q.push(.{
            .idx = s_idx,
            .dir = dir,
            .op = .clr,
        });
    }
}

fn solveClr(q: *Queue, ss: BranchStack.State, s_idx: u16, dir: Dir) enum { skip, contradiction } {
    const s_m = &ss.ms.buf[s_idx];
    const d_idx = dir.idxOffset(s_idx);
    const d_m = &ss.ms.buf[d_idx];
    if (s_m.free & dir.maskTo() == 0) return .skip;
    assert(d_m.free & dir.maskFrom() != 0);
    if (s_m.on & dir.maskTo() != 0) return .contradiction;
    const s_pc = @popCount(s_m.free);
    const d_pc = @popCount(d_m.free);
    assert(s_pc >= 2 and d_pc >= 2);
    if (s_pc == 2 or d_pc == 2) return .contradiction;
    s_m.free &= ~dir.maskTo();
    d_m.free &= ~dir.maskFrom();
    propagateClr(q, ss, s_idx);
    propagateClr(q, ss, d_idx);
    return .skip;
}

fn propagateClr(q: *Queue, ss: BranchStack.State, s_idx: u16) void {
    const s_m = ss.ms.buf[s_idx];
    if (@popCount(s_m.free) != 2) return;
    assert(@popCount(s_m.on) <= 2);
    const free = s_m.free & ~s_m.on;
    for (0..4) |dir_n| {
        const dir: Dir = @fromBackingInt(@intCast(dir_n));
        if (free & dir.maskTo() != 0) q.push(.{
            .idx = s_idx,
            .dir = dir,
            .op = .set,
        });
    }
}

fn forbidLoop(q: *Queue, ss: BranchStack.State, s_idx: u16, d_idx: u16) void {
    const s_m = ss.ms.buf[s_idx];
    const free = s_m.free & ~s_m.on;
    inline for (0..4) |dir_n| {
        const dir: Dir = @fromBackingInt(@intCast(dir_n));
        if (free & dir.maskTo() != 0 and dir.idxOffset(s_idx) == d_idx) q.push(.{
            .idx = s_idx,
            .dir = dir,
            .op = .clr,
        });
    }
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *Data) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var al: std.ArrayList(u8) = .empty;
    defer al.deinit(gpa);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        if (data.cols == 0) {
            data.cols = @intCast(line.len);
        } else assert(data.cols == line.len);
        try al.appendSlice(gpa, line);
        data.rows += 1;
    }
    data.buf = try al.toOwnedSlice(gpa);
}

const Coords = struct {
    x: i32,
    y: i32,

    const zero: @This() = .{ .x = 0, .y = 0 };
    const invalid: @This() = .{ .x = std.math.maxInt(i32), .y = std.math.maxInt(i32) };

    fn fromIndex(idx: usize, cols: usize) @This() {
        return .{ .x = @intCast(idx % cols), .y = @intCast(idx / cols) };
    }

    fn fromUsize(y: usize, x: usize) @This() {
        return .{ .x = @intCast(x), .y = @intCast(y) };
    }

    fn add(lhs: @This(), rhs: @This()) @This() {
        return .{ .x = lhs.x + rhs.x, .y = lhs.y + rhs.y };
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{},{}", .{ self.x, self.y });
    }
};
