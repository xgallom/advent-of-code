const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "10";

pub const std_options: std.Options = .{};
const cols = 128;
const max_regions = 5;
const max_robots = 12;

const State = [max_robots]u16;

const Region = struct {
    buf: []u8,
};

const Data = struct {
    buf: []u8 = &.{},
    dists: []u16 = &.{},
    costs: []u16 = &.{},
    regions: [max_regions + 1]usize = undefined,
    count: usize = 0,

    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        gpa.free(self.buf);
        gpa.free(self.dists);
        gpa.free(self.costs);
    }

    fn region(self: *const @This(), idx: usize) []u8 {
        return self.buf[self.regions[idx]..self.regions[idx + 1]];
    }

    fn dist(self: *const @This(), idx: usize) []u16 {
        return self.dists[self.regions[idx]..self.regions[idx + 1]];
    }

    fn cost(self: *const @This(), idx: usize) []u16 {
        return self.costs[self.regions[idx]..self.regions[idx + 1]];
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.count) |idx| try writer.print("region {}:\n{s}", .{ idx, self.region(idx) });
    }
};

const Dir = enum {
    r,
    d,
    l,
    u,

    fn fromUsize(dir_n: usize) @This() {
        assert(dir_n < 4);
        return @fromBackingInt(@intCast(dir_n));
    }

    const offsets: std.EnumArray(Dir, i32) = .init(.{
        .r = 1,
        .d = cols,
        .l = -1,
        .u = -cols,
    });

    fn offset(dir: @This(), idx: usize) u16 {
        return @intCast(@as(i32, @intCast(idx)) + offsets.get(dir));
    }
};

const sym = struct {
    const empty = ' ';
    const path = '.';
    const wall = '#';
    const robot = '@';
    const shelter = 'S';

    fn isWalkable(s: u8) bool {
        return switch (s) {
            path, robot, shelter => true,
            else => false,
        };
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
        const min_inst = minimumInst(&data);
        log.info("First star: {}", .{min_inst});
    }

    // Second star
    {
        computeCosts(&data);
        const min_inst = try minimumBroadcast(gpa, &data);
        log.info("Second star: {}", .{min_inst});
    }

    const t_end = std.Io.Timestamp.now(io, .awake);
    log.info("Run took {f}", .{t_start.durationTo(t_end)});
}

fn Queue(
    comptime T: type,
    comptime N: comptime_int,
    comptime C: type,
    comptime compareFn: fn (ctx: C, l: T, r: T) std.math.Order,
) type {
    return struct {
        heap: Heap = .empty,
        buf: [capacity]T = undefined,

        const capacity = N;
        const Heap = std.PriorityQueue(T, void, compareFn);

        fn init(self: *@This()) void {
            self.heap = .{
                .items = self.buf[0..0],
                .cap = capacity,
                .context = {},
            };
        }

        fn reset(self: *@This()) void {
            self.heap.items.len = 0;
        }

        fn push(q: *@This(), item: T) void {
            const self = &q.heap;
            self.items.len += 1;
            assert(self.items.len <= capacity);
            self.items[self.items.len - 1] = item;
            siftUp(self, self.items.len - 1);
        }

        fn siftUp(self: *Heap, start_index: usize) void {
            const child = self.items[start_index];
            var child_index = start_index;
            while (child_index > 0) {
                const parent_index = ((child_index - 1) >> 1);
                const parent = self.items[parent_index];
                if (compareFn(self.context, child, parent) != .lt) break;
                self.items[child_index] = parent;
                child_index = parent_index;
            }
            self.items[child_index] = child;
        }

        fn pop(q: *@This()) ?T {
            return q.heap.pop();
        }
    };
}

const SingleItem = struct {
    idx: u16 = std.math.maxInt(u16),
    dist: u16 = 0,

    fn compareFn(_: void, l: @This(), r: @This()) std.math.Order {
        return std.math.order(l.dist, r.dist);
    }
};
const SingleQueue = Queue(SingleItem, 1 << 8, void, SingleItem.compareFn);

fn minimumInst(data: *const Data) u64 {
    var q: SingleQueue = .{};
    q.init();
    var result: u64 = 1;
    for (0..data.count) |r_idx| result *= minimumRegion(&q, data.region(r_idx), data.dist(r_idx));
    return result;
}

fn minimumRegion(q: *SingleQueue, buf: []const u8, dist: []u16) u32 {
    var result: u32 = 0;
    var starts: State = undefined;
    var r_len: usize = 0;
    for (buf, 0..) |c, idx| {
        if (c == sym.robot) {
            starts[r_len] = @intCast(idx);
            r_len += 1;
        }
    }
    for (starts[0..r_len]) |start| {
        dist[start] = 0;
        q.reset();
        q.push(.{ .idx = start, .dist = 0 });
        while (q.pop()) |i| {
            if (i.dist > dist[i.idx]) continue;
            if (buf[i.idx] == sym.shelter) {
                result += i.dist;
                break;
            }
            for (0..4) |dir_n| {
                const dir: Dir = .fromUsize(dir_n);
                const next = dir.offset(i.idx);
                if (!sym.isWalkable(buf[next])) continue;
                const next_dist = i.dist + 1;
                if (next_dist < dist[next]) {
                    dist[next] = next_dist;
                    q.push(.{ .idx = next, .dist = next_dist });
                }
            }
        }
    }
    return result;
}

fn computeCosts(data: *const Data) void {
    var q: SingleQueue = .{};
    q.init();
    for (0..data.count) |r_idx| computeRegionCosts(&q, data.region(r_idx), data.cost(r_idx));
}

fn computeRegionCosts(q: *SingleQueue, buf: []const u8, cost: []u16) void {
    var starts: State = undefined;
    var r_len: usize = 0;
    for (buf, 0..) |c, idx| {
        if (c == sym.shelter) {
            starts[r_len] = @intCast(idx);
            r_len += 1;
        }
    }
    for (starts[0..r_len]) |start| {
        cost[start] = 0;
        q.reset();
        q.push(.{ .idx = start, .dist = 0 });
        var r_count: usize = 0;
        while (q.pop()) |i| {
            if (i.dist > cost[i.idx]) continue;
            if (buf[i.idx] == sym.robot) r_count += 1;
            for (0..4) |dir_n| {
                const dir: Dir = .fromUsize(dir_n);
                const next = dir.offset(i.idx);
                if (!sym.isWalkable(buf[next])) continue;
                const next_cost = i.dist + 1;
                if (next_cost < cost[next]) {
                    cost[next] = next_cost;
                    q.push(.{ .idx = next, .dist = next_cost });
                }
            }
        }
        assert(r_count == 1);
    }
}

const StateItem = struct {
    dist: u32 = 0,
    cost: u32 = 0,
    items: @This().State = @splat(std.math.maxInt(u16)),

    const State = [max_robots]u16;

    fn init(dist: u32, cost: u32, items: []const u16) @This() {
        var self: @This() = .{ .dist = dist, .cost = cost };
        @memcpy(self.items[0..items.len], items);
        return self;
    }

    fn compareFn(_: void, l: @This(), r: @This()) std.math.Order {
        return std.math.order(l.totalCost(), r.totalCost()).differ() orelse
            std.math.order(l.cost, r.cost);
    }

    fn totalCost(self: *const @This()) u32 {
        return self.dist + self.cost;
    }
};
const StateQueue = Queue(StateItem, 1 << 26, void, StateItem.compareFn);

const VisitedItem = struct {
    items: [max_robots]u16 = @splat(std.math.maxInt(u16)),

    fn init(items: []const u16) @This() {
        var self: @This() = .{};
        @memcpy(self.items[0..items.len], items);
        return self;
    }
};
const VisitedIndex = std.AutoHashMapUnmanaged(VisitedItem, u32);

fn minimumBroadcast(gpa: Allocator, data: *const Data) !u64 {
    const q = try gpa.create(StateQueue);
    defer gpa.destroy(q);
    var visited: VisitedIndex = .empty;
    defer visited.deinit(gpa);
    q.init();
    try visited.ensureTotalCapacity(gpa, 1 << 26);
    var result: u64 = 1;
    for (0..data.count) |r_idx| {
        log.info("region {}", .{r_idx});
        const region = try minimumRegionBroadcast(
            gpa,
            &visited,
            q,
            data.region(r_idx),
            data.dist(r_idx),
            data.cost(r_idx),
        );
        log.info("region {}: {}", .{ r_idx, region });
        result *= region;
    }
    return result;
}

fn minimumRegionBroadcast(
    gpa: Allocator,
    visited: *VisitedIndex,
    q: *StateQueue,
    buf: []const u8,
    dist: []u16,
    cost: []const u16,
) !u32 {
    var starts: StateItem.State = undefined;
    var r_len: usize = 0;
    @memset(dist, std.math.maxInt(u16));
    for (buf, 0..) |c, idx| {
        if (c == sym.robot) {
            starts[r_len] = @intCast(idx);
            r_len += 1;
        }
    }
    visited.clearRetainingCapacity();
    q.reset();
    {
        const start: StateItem = .init(0, itemsCost(cost, starts[0..r_len]), starts[0..r_len]);
        q.push(start);
        try visited.putNoClobber(gpa, .init(starts[0..r_len]), 0);
    }
    while (q.pop()) |i| {
        if (visited.get(.init(i.items[0..r_len])).? < i.dist) continue;
        if (i.cost == 0) return i.dist;
        for (0..4) |dir_n| {
            const dir: Dir = .fromUsize(dir_n);
            var next = i.items;
            if (!move(buf, next[0..r_len], dir)) continue;
            const next_state: StateItem = .init(
                i.dist + 1,
                itemsCost(cost, next[0..r_len]),
                next[0..r_len],
            );
            const v = try visited.getOrPut(gpa, .init(next[0..r_len]));
            if (v.found_existing and next_state.dist >= v.value_ptr.*) continue;
            v.value_ptr.* = next_state.dist;
            q.push(next_state);
        }
    }
    unreachable;
}

const StateFormatter = struct {
    buf: []const u8,
    state: []const u16,

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        var idx: usize = 0;
        while (idx < self.buf.len) : (idx += 1) {
            for (self.state) |i| {
                if (idx == i) {
                    try writer.writeByte('@');
                    break;
                }
            } else try writer.writeByte(if (self.buf[idx] == '@') '.' else self.buf[idx]);
        }
    }
};

fn itemsCost(cost: []const u16, items: []const u16) u32 {
    var result: u32 = 0;
    for (items) |idx| {
        assert(cost[idx] != std.math.maxInt(u16));
        result = @max(result, cost[idx]);
    }
    return result;
}

fn allInShelter(buf: []const u8, items: []const u16) bool {
    for (items) |idx| if (buf[idx] != sym.shelter) return false;
    return true;
}

fn move(buf: []const u8, items: []u16, dir: Dir) bool {
    var result = false;
    for (items) |*i| {
        const next = dir.offset(i.*);
        if (sym.isWalkable(buf[next])) {
            result = true;
            i.* = next;
        }
    }
    return result;
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *Data) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var al: std.ArrayList(u8) = .empty;
    defer al.deinit(gpa);
    data.regions[0] = 0;
    data.regions[1] = 0;
    data.count = 1;

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        const dst = try al.addManyAsArray(gpa, cols);
        @memcpy(dst[0..line.len], line);
        @memset(dst[line.len..], sym.empty);
        dst[cols - 1] = '\n';
        data.regions[data.count] += cols;
        if (line.len == 0) {
            data.regions[data.count + 1] = data.regions[data.count];
            data.count += 1;
        }
    }
    log.debug("{}, {any}", .{ data.count, data.regions });
    data.buf = try al.toOwnedSlice(gpa);
    data.dists = try gpa.alloc(u16, data.buf.len);
    data.costs = try gpa.alloc(u16, data.buf.len);
    @memset(data.dists, std.math.maxInt(u16));
    @memset(data.costs, std.math.maxInt(u16));
}
