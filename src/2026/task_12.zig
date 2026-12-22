const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "12";

const Cost = u64;
const inf_cost: Cost = std.math.maxInt(Cost);
const root_room_key = 'T';
const rec_depth = 8;
const dir_count = 4;
const max_cols = 32;
const max_rooms = 36;
const max_nodes = max_cols * max_cols * dir_count;
const queue_capacity = max_nodes * dir_count;

const Data = struct {
    buf: []u8 = &.{},
    room_index: []u8 = &.{},
    room_rows: u8 = std.math.maxInt(u8),
    room_cols: u8 = std.math.maxInt(u8),
    rooms_len: u16 = 0,
    rooms_rec: [max_rooms]u16 = undefined,
    rooms_flt: [max_rooms]u16 = undefined,
    room_keys: [max_rooms]u8 = undefined,

    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        gpa.free(self.buf);
        gpa.free(self.room_index);
        self.* = .{};
    }

    fn roomRec(self: *const @This(), room_idx: usize) []const u8 {
        const len = @as(usize, self.room_rows) * max_cols;
        return self.buf[self.rooms_rec[room_idx]..][0..len];
    }

    fn roomFlt(self: *const @This(), room_idx: usize) []const u8 {
        const len = @as(usize, self.room_rows) * max_cols;
        return self.buf[self.rooms_flt[room_idx]..][0..len];
    }

    fn line(self: *const @This(), offset: usize, y: usize) []const u8 {
        assert(offset % max_cols == 0);
        return self.buf[offset + y * max_cols ..][0..max_cols];
    }

    fn remapRec(self: *const @This()) void {
        for (0..self.rooms_len) |room_idx| {
            const offset = self.rooms_rec[room_idx];
            for (0..self.room_rows) |y| {
                for (self.buf[offset + y * max_cols ..][0..self.room_cols]) |*c| c.* = self.room_index[c.*];
            }
        }
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.rooms_len) |idx| {
            try writer.print(
                "Room \"{c}\" [{}]: {} {}\n\n",
                .{ self.room_keys[idx], idx, self.rooms_rec[idx], self.rooms_flt[idx] },
            );
            for (0..self.room_rows) |y| try writer.writeAll(self.line(self.rooms_rec[idx], y));
            try writer.writeByte('\n');
            for (0..self.room_rows) |y| try writer.writeAll(self.line(self.rooms_flt[idx], y));
            try writer.writeByte('\n');
        }
    }
};

const Dir = enum(u2) {
    r,
    d,
    l,
    u,

    fn fromUsize(dir_n: usize) @This() {
        return @fromBackingInt(@intCast(dir_n));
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

    fn index(dir: @This()) u2 {
        return @backingInt(dir);
    }
};

const sym = struct {
    const empty = ' ';
    const obs = '#';
    const path = '.';

    fn isWalkable(s: u8) bool {
        return s == path;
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
    data.remapRec();

    // First star
    {
        var w = try gpa.create(Work);
        defer gpa.destroy(w);
        w.q.init();
        w.runs = @splat(0);
        w.run = 0;
        const levels = try gpa.alloc(Level, 2);
        defer gpa.free(levels);
        var src = &levels[0];
        var dst = &levels[1];
        mapRoomsFlt(src, w, &data);
        for (0..rec_depth + 1) |_| {
            mapRoomsRec(dst, w, src, &data);
            std.mem.swap(*Level, &src, &dst);
        }
        log.info("First star: {}", .{src[data.room_index[root_room_key]][Dir.l.index()][Dir.r.index()]});
    }

    const t_end = std.Io.Timestamp.now(io, .awake);
    log.info("Run took {f}", .{t_start.durationTo(t_end)});
}

const Level = [max_rooms]Map;
const Map = [dir_count][dir_count]Cost;

const Work = struct {
    q: Queue,
    cost: [max_nodes]Cost,
    runs: [max_nodes]u32,
    run: u32,
};

fn mapRoomsRec(level: *Level, w: *Work, src: *const Level, data: *const Data) void {
    for (0..data.rooms_len) |room_idx| mapRoomRec(&level[room_idx], w, src, data.roomRec(room_idx), data.room_cols);
}

fn mapRoomsFlt(level: *Level, w: *Work, data: *const Data) void {
    for (0..data.rooms_len) |room_idx| mapRoomFlt(&level[room_idx], w, data.roomFlt(room_idx), data.room_cols);
}

fn mapRoomRec(dst: *Map, w: *Work, src: *const Level, rec: []const u8, room_side: u32) void {
    assert(room_side % 2 == 1);
    const mid = room_side / 2;
    dst.* = @splat(@splat(inf_cost));
    for (0..dir_count) |dir_from_n| {
        for (0..room_side) |idx_from| {
            const start = boundaryNode(.fromUsize(dir_from_n), @intCast(idx_from), room_side);
            mapRoomPathsRec(w, src, rec, room_side, start);
            for (0..dir_count) |dir_to_n| {
                for (0..room_side) |idx_to| {
                    const end = boundaryNode(.fromUsize(dir_to_n), @intCast(idx_to), room_side);
                    if (end == start or w.runs[end] != w.run) continue;
                    assert(idx_from == mid);
                    assert(idx_to == mid);
                    dst[dir_from_n][dir_to_n] = w.cost[end];
                }
            }
        }
    }
}

fn mapRoomFlt(dst: *Map, w: *Work, flt: []const u8, room_side: u32) void {
    assert(room_side % 2 == 1);
    const mid = room_side / 2;
    const idx_from_dir: std.EnumArray(Dir, u32) = .init(.{
        .r = mid * max_cols + room_side - 1,
        .d = (room_side - 1) * max_cols + mid,
        .l = mid * max_cols,
        .u = mid,
    });
    dst.* = @splat(@splat(inf_cost));
    for (0..dir_count) |dir_from_n| {
        const start = idx_from_dir.get(.fromUsize(dir_from_n));
        mapRoomPathsFlt(w, flt, room_side, start);
        for (0..dir_count) |dir_to_n| {
            const end = idx_from_dir.get(.fromUsize(dir_to_n));
            if (end == start or w.runs[end] != w.run) continue;
            dst[dir_from_n][dir_to_n] = w.cost[end];
        }
    }
}

fn mapRoomPathsRec(w: *Work, src: *const Level, rec: []const u8, room_side: u32, start: u32) void {
    w.run += 1;
    w.q.reset();
    w.q.push(.{ .cost = 0, .node = start });
    while (w.q.pop()) |item| {
        if (w.runs[item.node] == w.run) continue;
        w.runs[item.node] = w.run;
        w.cost[item.node] = item.cost;
        const map_idx = item.node / dir_count;
        const dir_from_n = item.node % dir_count;
        const map_y = map_idx / room_side;
        const map_x = map_idx % room_side;
        const room_idx = rec[map_y * max_cols + map_x];
        for (0..dir_count) |dir_to_n| {
            const cost = src[room_idx][dir_from_n][dir_to_n];
            if (cost == inf_cost) continue;
            w.q.push(.{
                .cost = item.cost + cost,
                .node = @intCast(map_idx * dir_count + dir_to_n),
            });
        }
        if (gateNeighbor(.fromUsize(dir_from_n), map_idx, room_side)) |next| w.q.push(.{
            .cost = item.cost + 1,
            .node = next,
        });
    }
}

fn mapRoomPathsFlt(w: *Work, flt: []const u8, room_side: u32, start: u32) void {
    w.run += 1;
    w.q.reset();
    w.q.push(.{ .cost = 0, .node = start });
    while (w.q.pop()) |item| {
        if (w.runs[item.node] == w.run) continue;
        w.runs[item.node] = w.run;
        w.cost[item.node] = item.cost;
        for (0..dir_count) |dir_to_n| {
            if (nextMapIndex(.fromUsize(dir_to_n), item.node, room_side)) |next| {
                if (sym.isWalkable(flt[next])) w.q.push(.{
                    .cost = item.cost + 1,
                    .node = next,
                });
            }
        }
    }
}

fn gateNeighbor(dir: Dir, map_idx: u32, room_side: u32) ?u32 {
    const map_y = map_idx / room_side;
    const map_x = map_idx % room_side;
    const next_map_idx = switch (dir) {
        .r => if (map_x + 1 == room_side) return null else map_idx + 1,
        .d => if (map_y + 1 == room_side) return null else map_idx + room_side,
        .l => if (map_x == 0) return null else map_idx - 1,
        .u => if (map_y == 0) return null else map_idx - room_side,
    };
    return next_map_idx * dir_count + dir.invert().index();
}

fn boundaryNode(dir: Dir, idx: u32, room_side: u32) u32 {
    const map_x: u32, const map_y: u32 = switch (dir) {
        .r => .{ room_side - 1, idx },
        .d => .{ idx, room_side - 1 },
        .l => .{ 0, idx },
        .u => .{ idx, 0 },
    };
    return (map_y * room_side + map_x) * dir_count + dir.index();
}

fn nextMapIndex(dir: Dir, map_idx: u32, room_side: u32) ?u32 {
    const map_y = map_idx / max_cols;
    const map_x = map_idx % max_cols;
    return switch (dir) {
        .r => if (map_x + 1 == room_side) return null else map_idx + 1,
        .d => if (map_y + 1 == room_side) return null else map_idx + max_cols,
        .l => if (map_x == 0) return null else map_idx - 1,
        .u => if (map_y == 0) return null else map_idx - max_cols,
    };
}

const Queue = struct {
    heap: Heap = .empty,
    buf: [queue_capacity]Item = undefined,

    const Heap = std.PriorityQueue(Item, void, Item.compareFn);

    const Item = struct {
        cost: Cost,
        node: u32,

        fn compareFn(_: void, l: @This(), r: @This()) std.math.Order {
            return std.math.order(l.cost, r.cost);
        }
    };

    fn init(self: *@This()) void {
        self.* = .{
            .heap = .{
                .items = self.buf[0..0],
                .cap = queue_capacity,
                .context = {},
            },
        };
    }

    fn reset(self: *@This()) void {
        self.heap.items.len = 0;
    }

    fn push(q: *@This(), item: Item) void {
        const self = &q.heap;
        assert(self.items.len < self.cap);
        self.items.len += 1;
        self.items[self.items.len - 1] = item;
        siftUp(self, self.items.len - 1);
    }

    fn siftUp(self: *Heap, start_index: usize) void {
        const child = self.items[start_index];
        var child_index = start_index;
        while (child_index > 0) {
            const parent_index = ((child_index - 1) >> 1);
            const parent = self.items[parent_index];
            if (Item.compareFn(self.context, child, parent) != .lt) break;
            self.items[child_index] = parent;
            child_index = parent_index;
        }
        self.items[child_index] = child;
    }

    fn pop(q: *@This()) ?Item {
        return q.heap.pop();
    }
};

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, data: *Data) !void {
    const ParseState = struct {
        state: State = .init,
        buf: []const u8 = &.{},
        rec_idx: u16 = undefined,
        flt_idx: u16 = undefined,
        cols: u8 = std.math.maxInt(u8),
        rec_rows: u8 = 0,
        flt_rows: u8 = 0,
        key: u8 = undefined,
        const State = enum { init, init_empty, recursive, mundane };
    };

    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var al: std.ArrayList(u8) = .empty;
    defer al.deinit(gpa);

    data.room_index = try gpa.alloc(u8, 1 << 8);
    @memset(data.room_index, std.math.maxInt(u8));

    var p: ParseState = .{};

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        assert(line.len < max_cols);
        const idx = al.items.len;
        p.buf = line;
        const dst = try al.addManyAsArray(gpa, max_cols);
        @memcpy(dst[0..line.len], line);
        @memset(dst[line.len..], sym.empty);
        dst[max_cols - 1] = '\n';
        switch (p.state) {
            .init => if (hasString(&p.buf, "Room \"")) {
                p.cols = std.math.maxInt(u8);
                p.rec_rows = 0;
                p.flt_rows = 0;
                p.key = try skipChar(&p.buf);
                try skipString(&p.buf, "\":");
                p.state = .init_empty;
                assert(p.buf.len == 0);
            } else assert(line.len == 0),
            .init_empty => {
                assert(line.len == 0);
                p.state = .recursive;
            },
            .recursive => {
                if (line.len == 0) {
                    if (data.room_rows == std.math.maxInt(u8)) data.room_rows = p.rec_rows;
                    assert(data.room_rows == p.rec_rows);
                    p.state = .mundane;
                } else {
                    if (p.rec_rows == 0) {
                        p.cols = @intCast(line.len);
                        p.rec_idx = @intCast(idx);
                        if (data.room_cols == std.math.maxInt(u8)) data.room_cols = p.cols;
                    }
                    assert(data.room_cols == line.len);
                    p.rec_rows += 1;
                }
            },
            .mundane => {
                if (line.len == 0) {
                    assert(data.room_rows == p.flt_rows);
                    p.state = .init;
                    data.room_index[p.key] = @intCast(data.rooms_len);
                    data.rooms_rec[data.rooms_len] = p.rec_idx;
                    data.rooms_flt[data.rooms_len] = p.flt_idx;
                    data.room_keys[data.rooms_len] = p.key;
                    data.rooms_len += 1;
                } else {
                    if (p.flt_rows == 0) p.flt_idx = @intCast(idx);
                    assert(data.room_cols == line.len);
                    p.flt_rows += 1;
                }
            },
        }
    }
    assert(p.state == .init or p.state == .mundane);
    if (p.state == .mundane) {
        assert(data.room_rows == p.flt_rows);
        p.state = .init;
        data.room_index[p.key] = @intCast(data.rooms_len);
        data.rooms_rec[data.rooms_len] = p.rec_idx;
        data.rooms_flt[data.rooms_len] = p.flt_idx;
        data.room_keys[data.rooms_len] = p.key;
        data.rooms_len += 1;
    }
    assert(data.room_cols == data.room_rows);
    assert(data.room_cols % 2 == 1);
    data.buf = try al.toOwnedSlice(gpa);
}

fn parseNumber(comptime T: type, buf: *[]const u8) !T {
    const end = for (buf.*, 0..) |c, idx| {
        if (c == ' ') break idx;
    } else buf.len;
    defer buf.* = buf.*[end..];
    return std.fmt.parseInt(T, buf.*[0..end], 10);
}

fn skipChar(buf: *[]const u8) !u8 {
    if (buf.len < 1) return error.InvalidFormat;
    defer buf.* = buf.*[1..];
    return buf.*[0];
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
