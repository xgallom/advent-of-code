const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "06";

pub const std_options: std.Options = .{};
const Map = std.ArrayList(Edges);
const Net = std.ArrayList(Coords);
const Edges = [4]u32;

const Coords = struct {
    y: i32,
    x: i32,
};

const Orientation = struct {
    swap_xy: bool,
    flip_x: bool,
    flip_y: bool,
};

const max_u32 = std.math.maxInt(u32);
const max_items = 1 << 11;
const target_id = 2026;
const fixed_coords: []const Coords = &.{
    .{ .x = 47, .y = 30 },
    .{ .x = 29, .y = 59 },
    .{ .x = 56, .y = 35 },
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
    try data.appendNTimes(gpa, @splat(max_u32), max_items);
    defer data.deinit(gpa);
    try readFile(file_name, io, &data);

    // First star
    {
        const center = try findCenter(data.items, gpa);
        log.info("First star: {}", .{center});
    }

    // Second star
    {
        const coords = try findCoords(data.items, gpa, target_id);
        log.info("Second star: {}, {}", .{ coords.x, coords.y });
    }
}

fn findCenter(data: []const Edges, gpa: Allocator) !u32 {
    const queue = try gpa.alloc(u32, max_items);
    defer gpa.free(queue);
    const distance = try gpa.alloc(u32, max_items);
    defer gpa.free(distance);
    @memset(distance, max_u32);

    var tail: usize = 0;
    for (data, 0..) |*to, from| {
        const count = degree(to);
        if (count == 2) {
            distance[from] = 0;
            queue[tail] = @intCast(from);
            tail += 1;
        }
    }

    var head: usize = 0;
    while (head < tail) : (head += 1) {
        const from = queue[head];
        for (&data[from]) |to| {
            if (to == max_u32) break;
            if (distance[to] != max_u32) continue;
            distance[to] = distance[from] + 1;
            queue[tail] = to;
            tail += 1;
        }
    }

    const center = queue[tail - 1];
    assert(distance[queue[tail - 2]] < distance[queue[tail - 1]]);
    return center;
}

fn findCoords(data: []const Edges, gpa: Allocator, target: u32) !Coords {
    assert(target < data.len);
    const queue = try gpa.alloc(u32, max_items);
    defer gpa.free(queue);
    const distance_a = try gpa.alloc(u32, max_items);
    defer gpa.free(distance_a);
    const distance_b = try gpa.alloc(u32, max_items);
    defer gpa.free(distance_b);

    const corner_a = cornerFirst(data);
    distanceFill(data, distance_a, queue, corner_a);
    const corner_b = cornerAdjacent(data, distance_a, corner_a);
    distanceFill(data, distance_b, queue, corner_b);
    const side_max: i32 = @intCast(distance_a[corner_b]);

    var local: [fixed_coords.len + 1]Coords = undefined;
    for (&local, 1..) |*coords, anchor| {
        const id: u32 = if (anchor <= fixed_coords.len) @intCast(anchor) else target;
        coords.* = coordsLocal(distance_a[id], distance_b[id], side_max);
    }

    var result: Coords = undefined;
    var match_count: u32 = 0;
    for (0..8) |index| {
        const orientation: Orientation = .{
            .swap_xy = index & 1 != 0,
            .flip_x = index & 2 != 0,
            .flip_y = index & 4 != 0,
        };
        const origin = orient(orientation, local[0]);
        const offset: Coords = .{
            .x = fixed_coords[0].x - origin.x,
            .y = fixed_coords[0].y - origin.y,
        };
        if (!anchorsFit(orientation, offset, local[0..fixed_coords.len])) continue;
        const placed = orient(orientation, local[fixed_coords.len]);
        result = .{ .x = placed.x + offset.x, .y = placed.y + offset.y };
        match_count += 1;
    }
    assert(match_count == 1);
    return result;
}

fn anchorsFit(orientation: Orientation, offset: Coords, local: []const Coords) bool {
    assert(local.len == fixed_coords.len);
    for (local, fixed_coords) |coords, fixed| {
        const placed = orient(orientation, coords);
        if (placed.x + offset.x != fixed.x) return false;
        if (placed.y + offset.y != fixed.y) return false;
    }
    return true;
}

fn orient(orientation: Orientation, coords: Coords) Coords {
    const swapped: Coords = if (orientation.swap_xy)
        .{ .x = coords.y, .y = coords.x }
    else
        coords;
    return .{
        .x = if (orientation.flip_x) -swapped.x else swapped.x,
        .y = if (orientation.flip_y) -swapped.y else swapped.y,
    };
}

fn coordsLocal(distance_a: u32, distance_b: u32, side_max: i32) Coords {
    assert(distance_a != max_u32);
    assert(distance_b != max_u32);
    const da: i32 = @intCast(distance_a);
    const db: i32 = @intCast(distance_b);
    const coords: Coords = .{
        .x = @divExact(da - db + side_max, 2),
        .y = @divExact(da + db - side_max, 2),
    };
    assert(coords.x >= 0 and coords.x <= side_max);
    assert(coords.y >= 0 and coords.y <= side_max);
    return coords;
}

fn cornerFirst(data: []const Edges) u32 {
    for (data, 0..) |*edges, node| {
        if (degree(edges) == 2) return @intCast(node);
    }
    unreachable;
}

fn cornerAdjacent(data: []const Edges, distance_a: []const u32, corner_a: u32) u32 {
    var corner: u32 = corner_a;
    var distance_min: u32 = max_u32;
    for (data, distance_a, 0..) |*edges, distance, node| {
        if (node == corner_a) continue;
        if (degree(edges) != 2) continue;
        if (distance < distance_min) {
            distance_min = distance;
            corner = @intCast(node);
        }
    }
    assert(corner != corner_a);
    return corner;
}

fn distanceFill(data: []const Edges, distance: []u32, queue: []u32, source: u32) void {
    assert(distance.len == data.len);
    @memset(distance, max_u32);
    distance[source] = 0;
    queue[0] = source;

    var tail: usize = 1;
    var head: usize = 0;
    while (head < tail) : (head += 1) {
        const from = queue[head];
        for (&data[from]) |to| {
            if (to == max_u32) break;
            if (distance[to] != max_u32) continue;
            distance[to] = distance[from] + 1;
            queue[tail] = to;
            tail += 1;
        }
    }
}

fn degree(edges: *const [4]u32) u32 {
    for (edges, 0..) |edge, n| {
        if (edge == max_u32) return @intCast(n);
    }
    return @intCast(edges.len);
}

fn readFile(file_name: []const u8, io: std.Io, data: *Map) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        var iter = std.mem.splitScalar(u8, line, '-');
        const from = try std.fmt.parseInt(u32, iter.next() orelse unreachable, 10);
        var iter_2 = std.mem.splitScalar(u8, iter.rest(), ',');
        while (iter_2.next()) |to_s| {
            const to = try std.fmt.parseInt(u32, to_s, 10);
            try addEdge(data, from, to);
            try addEdge(data, to, from);
        }
    }
}

fn addEdge(data: *Map, from: u32, to: u32) !void {
    const edges = &data.items[from];
    for (edges, 0..) |*edge, n| {
        if (edge.* == to) return;
        if (edge.* > to) {
            assert(edges[3] == max_u32);
            @memmove(edges[n + 1 .. 4], edges[n..3]);
            edge.* = to;
            return;
        }
    }
    unreachable;
}
