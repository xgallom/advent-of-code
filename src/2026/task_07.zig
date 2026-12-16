const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const log = std.log;

const year = "2026";
const task = "07";

pub const std_options: std.Options = .{};
const max_u32 = std.math.maxInt(u32);
const max_i32 = std.math.maxInt(i32);

const Node = struct {
    key: []const u8,
    value: Coords = .invalid,
    is_resolved: bool = false,

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s}: ", .{self.key});
        if (self.is_resolved) {
            try writer.print("{f}", .{self.value});
        } else try writer.writeAll("unresolved");
    }
};

const Nodes = struct {
    items: Items.Slice = .empty,

    const Items = std.MultiArrayList(Node);
    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        self.items.deinit(gpa);
    }

    fn key(self: *const @This(), idx: u32) []const u8 {
        return self.items.items(.key)[idx];
    }

    fn value(self: *const @This(), idx: u32) *Coords {
        return &self.items.items(.value)[idx];
    }

    fn isResolved(self: *const @This(), idx: u32) bool {
        return self.items.items(.is_resolved)[idx];
    }

    fn setResolved(self: *const @This(), idx: u32) void {
        self.items.items(.is_resolved)[idx] = true;
    }

    fn findKey(self: *const @This(), node_key: []const u8) ?u32 {
        const items = self.items.items(.key);
        for (items, 0..) |walk_key, idx| {
            if (std.mem.eql(u8, walk_key, node_key)) return @intCast(idx);
        }
        return null;
    }

    const Inserter = struct {
        items: Items = .empty,
        index: std.StringHashMapUnmanaged(u32) = .empty,

        const empty: @This() = .{};

        fn deinit(self: *@This(), gpa: Allocator) void {
            self.items.deinit(gpa);
            self.index.deinit(gpa);
        }

        fn intern(self: *@This(), gpa: Allocator, aa: Allocator, node_key: []const u8) !u32 {
            const exists = self.index.get(node_key);
            if (exists) |idx| return idx;
            const idx = self.items.len;
            const owned_key = try aa.dupe(u8, node_key);
            try self.items.append(gpa, .{ .key = owned_key });
            try self.index.putNoClobber(gpa, owned_key, @intCast(idx));
            return @intCast(idx);
        }

        fn finish(self: *@This()) Nodes {
            return .{ .items = self.items.toOwnedSlice() };
        }
    };
};

const Equation = struct {
    nodes: [3]u32,
    coefs: [3]i32,
    rhs: Coords,
    node_count: u32,
    unknown_count: u32,
};

// Equations + CSR node index
const Equations = struct {
    items: Items.Slice = .empty,
    starts: []u32 = &.{},
    index: []u32 = &.{},

    const Items = std.MultiArrayList(Equation);
    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        self.items.deinit(gpa);
        gpa.free(self.starts);
        gpa.free(self.index);
    }

    fn nodes(self: *const @This(), idx: u32) []const u32 {
        const node_count = self.items.items(.node_count)[idx];
        return self.items.items(.nodes)[idx][0..node_count];
    }

    fn coefs(self: *const @This(), idx: u32) []const i32 {
        const node_count = self.items.items(.node_count)[idx];
        return self.items.items(.coefs)[idx][0..node_count];
    }

    fn rhs(self: *const @This(), idx: u32) Coords {
        return self.items.items(.rhs)[idx];
    }

    fn unknownCount(self: *const @This(), idx: u32) u32 {
        return self.items.items(.unknown_count)[idx];
    }

    fn decUnknownCount(self: *const @This(), idx: u32) u32 {
        const ptr = &self.items.items(.unknown_count)[idx];
        ptr.* -= 1;
        return ptr.*;
    }

    fn equationsForNode(self: *const @This(), node_idx: u32) []const u32 {
        return self.index[self.starts[node_idx]..self.starts[node_idx + 1]];
    }

    const Inserter = struct {
        items: Items = .empty,

        const empty: @This() = .{};

        fn deinit(self: *@This(), gpa: Allocator) void {
            self.items.deinit(gpa);
        }

        fn abs(self: *@This(), gpa: Allocator, node_idx: u32, coords: Coords) !void {
            try self.items.append(gpa, .{
                .nodes = .{ node_idx, max_u32, max_u32 },
                .coefs = .{ 1, 0, 0 },
                .rhs = coords,
                .node_count = 1,
                .unknown_count = 1,
            });
        }

        fn rel(self: *@This(), gpa: Allocator, eq_nodes: [2]u32, offset: Coords) !void {
            try self.items.append(gpa, .{
                .nodes = .{ eq_nodes[0], eq_nodes[1], max_u32 },
                .coefs = .{ 1, -1, 0 },
                .rhs = offset,
                .node_count = 2,
                .unknown_count = 2,
            });
        }

        fn avg(self: *@This(), gpa: Allocator, eq_nodes: [3]u32) !void {
            try self.items.append(gpa, .{
                .nodes = eq_nodes,
                .coefs = .{ 2, -1, -1 },
                .rhs = .zero,
                .node_count = 3,
                .unknown_count = 3,
            });
        }

        fn finish(self: *@This(), gpa: Allocator, node_count: u32) !Equations {
            var starts: std.ArrayList(u32) = try .initCapacity(gpa, node_count + 1);
            errdefer starts.deinit(gpa);
            var index: std.ArrayList(u32) = try .initCapacity(gpa, self.items.len * 3);
            errdefer index.deinit(gpa);
            for (0..node_count) |idx| {
                starts.appendAssumeCapacity(@intCast(index.items.len));
                for (
                    self.items.items(.nodes),
                    self.items.items(.node_count),
                    0..,
                ) |eq_nodes, eq_node_count, equation_idx| {
                    for (eq_nodes[0..eq_node_count]) |node_idx| {
                        if (node_idx == idx) try index.appendBounded(@intCast(equation_idx));
                    }
                }
            }
            starts.appendAssumeCapacity(@intCast(index.items.len));
            return .{
                .items = self.items.toOwnedSlice(),
                .starts = starts.toOwnedSliceAssert(),
                .index = try index.toOwnedSlice(gpa),
            };
        }
    };
};

const Data = struct {
    nodes: Nodes = .empty,
    eqs: Equations = .empty,

    const empty: @This() = .{};

    fn deinit(self: *@This(), gpa: Allocator) void {
        self.nodes.deinit(gpa);
        self.eqs.deinit(gpa);
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.nodes.items.len) |idx| try writer.print("{f}", .{self.equationWriter(@intCast(idx))});
    }

    fn equationWriter(self: *const @This(), idx: u32) EquationWriter {
        return .{ .data = self, .idx = idx };
    }

    const EquationWriter = struct {
        data: *const Data,
        idx: u32,

        pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
            const data = self.data;
            const idx = self.idx;
            const node = data.nodes.items.get(idx);
            const eqs = data.eqs.equationsForNode(idx);
            try writer.print("{f}\n", .{node});
            for (eqs) |eq_idx| {
                const nodes = data.eqs.nodes(eq_idx);
                const coefs = data.eqs.coefs(eq_idx);
                const rhs = data.eqs.rhs(eq_idx);
                const unknown_count = data.eqs.unknownCount(eq_idx);
                for (nodes, coefs, 0..) |node_idx, coef, n| try writer.print("{s}{}{s}", .{
                    if (n > 0) " + " else "    ",
                    coef,
                    data.nodes.key(node_idx),
                });
                try writer.print(" = {f} ({} unresolved)\n", .{ rhs, unknown_count });
            }
        }
    };
};

const Coords = struct {
    x: i32,
    y: i32,

    const zero: @This() = .{ .x = 0, .y = 0 };
    const invalid: @This() = .{ .x = max_i32, .y = max_i32 };

    fn add(lhs: @This(), rhs: @This()) @This() {
        return .{ .x = lhs.x + rhs.x, .y = lhs.y + rhs.y };
    }

    fn mul(lhs: @This(), rhs: @This()) @This() {
        return .{ .x = lhs.x * rhs.x, .y = lhs.y * rhs.y };
    }

    fn div(lhs: @This(), rhs: @This()) @This() {
        return .{ .x = @divExact(lhs.x, rhs.x), .y = @divExact(lhs.y, rhs.y) };
    }

    fn scale(self: @This(), scl: i32) @This() {
        return .{ .x = self.x * scl, .y = self.y * scl };
    }

    fn scaleRecip(self: @This(), scl: i32) @This() {
        return .{ .x = @divExact(self.x, scl), .y = @divExact(self.y, scl) };
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{},{}", .{ self.x, self.y });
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
    try readFile(file_name, io, gpa, aa, &data);
    try resolve(gpa, &data);
    try solveResidual(gpa, &data);
    try verify(&data);
    // log.info("data:\n{f}", .{data});

    // First star
    {
        const idx = data.nodes.findKey("SHOVEL") orelse unreachable;
        assert(data.nodes.isResolved(idx));
        const coords = data.nodes.value(idx);
        log.info("First star: {f}", .{coords});
    }

    // Second star
    {
        const idx = data.nodes.findKey("X") orelse unreachable;
        assert(data.nodes.isResolved(idx));
        const coords = data.nodes.value(idx);
        log.info("Second star: {f}", .{coords});
    }
}

fn resolve(gpa: Allocator, data: *const Data) !void {
    var queue: std.ArrayList(u32) = try .initCapacity(gpa, data.nodes.items.len);
    defer queue.deinit(gpa);
    for (0..data.eqs.items.len) |eq_idx| {
        if (tryResolve(data, @intCast(eq_idx))) |resolved_idx| queue.appendAssumeCapacity(resolved_idx);
    }
    var head: usize = 0;
    while (head < queue.items.len) : (head += 1) {
        const node_idx = queue.items[head];
        const eqs = data.eqs.equationsForNode(node_idx);
        for (eqs) |eq_idx| {
            if (data.eqs.decUnknownCount(eq_idx) != 1) continue;
            if (tryResolve(data, eq_idx)) |resolved_idx| queue.appendAssumeCapacity(resolved_idx);
        }
    }
}

fn tryResolve(data: *const Data, eq_idx: u32) ?u32 {
    if (data.eqs.unknownCount(eq_idx) != 1) return null;
    const nodes = data.eqs.nodes(eq_idx);
    const unresolved_idx = for (nodes, 0..) |node_idx, idx| {
        if (!data.nodes.isResolved(node_idx)) break idx;
    } else return null;
    const coefs = data.eqs.coefs(eq_idx);
    var acc = data.eqs.rhs(eq_idx);
    for (nodes, coefs, 0..) |node_idx, coef, idx| {
        if (idx == unresolved_idx) continue;
        assert(data.nodes.isResolved(node_idx));
        const val = data.nodes.value(node_idx);
        acc = acc.add(val.scale(-coef));
    }
    data.nodes.value(nodes[unresolved_idx]).* = acc.scaleRecip(coefs[unresolved_idx]);
    data.nodes.setResolved(nodes[unresolved_idx]);
    return nodes[unresolved_idx];
}

fn solveResidual(gpa: Allocator, data: *const Data) !void {
    var system = try Residual.build(gpa, data);
    defer system.deinit(gpa);

    const rank = try system.eliminate();
    const assigned = system.assign(data, rank);
    log.info(
        "residual: {} equations, {} unknowns, rank {}, resolved {}",
        .{ system.row_count, system.column_count, rank, assigned },
    );
}

const Residual = struct {
    row_count: u32,
    column_count: u32,
    cells: []i128,
    column_nodes: []u32,
    pivot_columns: []u32,

    const no_column = max_u32;
    const Error = error{ Contradiction, Overflow };

    fn deinit(self: *Residual, gpa: Allocator) void {
        gpa.free(self.cells);
        gpa.free(self.column_nodes);
        gpa.free(self.pivot_columns);
    }

    fn build(gpa: Allocator, data: *const Data) !Residual {
        const node_count: u32 = @intCast(data.nodes.items.len);
        var column_count: u32 = 0;
        for (0..node_count) |node_idx| {
            if (!data.nodes.isResolved(@intCast(node_idx))) column_count += 1;
        }
        var row_count: u32 = 0;
        for (0..data.eqs.items.len) |eq_idx| {
            if (data.eqs.unknownCount(@intCast(eq_idx)) > 0) row_count += 1;
        }

        const column_of_node = try gpa.alloc(u32, node_count);
        defer gpa.free(column_of_node);
        const column_nodes = try gpa.alloc(u32, column_count);
        errdefer gpa.free(column_nodes);
        const pivot_columns = try gpa.alloc(u32, column_count);
        errdefer gpa.free(pivot_columns);
        const cells = try gpa.alloc(i128, @as(usize, row_count) * (column_count + 2));
        errdefer gpa.free(cells);

        var next_column: u32 = 0;
        for (column_of_node, 0..) |*column, node_idx| {
            if (data.nodes.isResolved(@intCast(node_idx))) {
                column.* = no_column;
                continue;
            }
            column.* = next_column;
            column_nodes[next_column] = @intCast(node_idx);
            next_column += 1;
        }
        assert(next_column == column_count);

        @memset(cells, 0);
        var system: Residual = .{
            .row_count = row_count,
            .column_count = column_count,
            .cells = cells,
            .column_nodes = column_nodes,
            .pivot_columns = pivot_columns,
        };
        system.fillRows(data, column_of_node);
        return system;
    }

    fn fillRows(self: *Residual, data: *const Data, column_of_node: []const u32) void {
        const rhs_x = self.column_count;
        const rhs_y = self.column_count + 1;
        var row_idx: u32 = 0;
        for (0..data.eqs.items.len) |eq_idx| {
            const unknown_count = data.eqs.unknownCount(@intCast(eq_idx));
            if (unknown_count == 0) continue;
            assert(unknown_count >= 2);

            const cells = self.row(row_idx);
            const rhs = data.eqs.rhs(@intCast(eq_idx));
            cells[rhs_x] = rhs.x;
            cells[rhs_y] = rhs.y;
            const nodes = data.eqs.nodes(@intCast(eq_idx));
            const coefs = data.eqs.coefs(@intCast(eq_idx));
            for (nodes, coefs) |node_idx, coef| {
                const column = column_of_node[node_idx];
                if (column != no_column) {
                    cells[column] += coef;
                    continue;
                }
                const known = data.nodes.value(node_idx).*;
                cells[rhs_x] -= @as(i128, coef) * known.x;
                cells[rhs_y] -= @as(i128, coef) * known.y;
            }
            row_idx += 1;
        }
        assert(row_idx == self.row_count);
    }

    fn row(self: *const Residual, row_idx: u32) []i128 {
        const stride: usize = self.column_count + 2;
        return self.cells[@as(usize, row_idx) * stride ..][0..stride];
    }

    fn eliminate(self: *Residual) Error!u32 {
        var rank: u32 = 0;
        for (0..self.column_count) |column_idx| {
            if (rank == self.row_count) break;
            const column: u32 = @intCast(column_idx);
            const pivot_row = self.findPivot(rank, column) orelse continue;
            self.swapRows(rank, pivot_row);
            self.pivot_columns[rank] = column;
            for (0..self.row_count) |row_idx| {
                if (row_idx == rank) continue;
                try self.cancel(@intCast(row_idx), rank, column);
            }
            rank += 1;
        }
        try self.checkConsistent(rank);
        return rank;
    }

    fn findPivot(self: *const Residual, from_row: u32, column: u32) ?u32 {
        var best: ?u32 = null;
        var best_abs: u128 = 0;
        for (from_row..self.row_count) |row_idx| {
            const coef_abs = @abs(self.row(@intCast(row_idx))[column]);
            if (coef_abs == 0) continue;
            if (best != null and coef_abs >= best_abs) continue;
            best = @intCast(row_idx);
            best_abs = coef_abs;
        }
        return best;
    }

    fn swapRows(self: *Residual, lhs_idx: u32, rhs_idx: u32) void {
        if (lhs_idx == rhs_idx) return;
        for (self.row(lhs_idx), self.row(rhs_idx)) |*lhs, *rhs| std.mem.swap(i128, lhs, rhs);
    }

    fn cancel(self: *Residual, target_idx: u32, pivot_idx: u32, column: u32) Error!void {
        const target = self.row(target_idx);
        const pivot = self.row(pivot_idx);
        if (target[column] == 0) return;

        const common: i128 = @intCast(std.math.gcd(@abs(target[column]), @abs(pivot[column])));
        const target_scale = @divExact(pivot[column], common);
        const pivot_scale = @divExact(target[column], common);
        var row_gcd: u128 = 0;
        for (target, pivot) |*cell, pivot_cell| {
            cell.* = try combine(cell.*, target_scale, pivot_cell, pivot_scale);
            if (cell.* != 0) row_gcd = std.math.gcd(row_gcd, @abs(cell.*));
        }
        assert(target[column] == 0);
        if (row_gcd <= 1) return;
        for (target) |*cell| cell.* = @divExact(cell.*, @as(i128, @intCast(row_gcd)));
    }

    fn combine(lhs: i128, lhs_scale: i128, rhs: i128, rhs_scale: i128) Error!i128 {
        const lhs_scaled, const lhs_overflow = @mulWithOverflow(lhs, lhs_scale);
        const rhs_scaled, const rhs_overflow = @mulWithOverflow(rhs, rhs_scale);
        const diff, const diff_overflow = @subWithOverflow(lhs_scaled, rhs_scaled);
        if (lhs_overflow | rhs_overflow | diff_overflow != 0) return error.Overflow;
        return diff;
    }

    fn checkConsistent(self: *const Residual, rank: u32) Error!void {
        for (rank..self.row_count) |row_idx| {
            const cells = self.row(@intCast(row_idx));
            for (cells[0..self.column_count]) |coef| assert(coef == 0);
            if (cells[self.column_count] != 0) return error.Contradiction;
            if (cells[self.column_count + 1] != 0) return error.Contradiction;
        }
    }

    fn assign(self: *const Residual, data: *const Data, rank: u32) u32 {
        var assigned: u32 = 0;
        for (0..rank) |row_idx| {
            const cells = self.row(@intCast(row_idx));
            const column = self.pivot_columns[row_idx];
            if (!self.isOnlyPivot(cells, column)) continue;

            const x = exactQuotient(cells[self.column_count], cells[column]) orelse continue;
            const y = exactQuotient(cells[self.column_count + 1], cells[column]) orelse continue;
            const node_idx = self.column_nodes[column];
            data.nodes.value(node_idx).* = .{ .x = x, .y = y };
            data.nodes.setResolved(node_idx);
            assigned += 1;
        }
        return assigned;
    }

    fn isOnlyPivot(self: *const Residual, cells: []const i128, pivot_column: u32) bool {
        for (cells[0..self.column_count], 0..) |coef, column| {
            if (column != pivot_column and coef != 0) return false;
        }
        return true;
    }

    fn exactQuotient(numerator: i128, denominator: i128) ?i32 {
        if (@rem(numerator, denominator) != 0) return null;
        return std.math.cast(i32, @divExact(numerator, denominator));
    }
};

fn verify(data: *const Data) !void {
    loop: for (0..data.eqs.items.len) |eq_idx_usize| {
        const eq_idx: u32 = @intCast(eq_idx_usize);
        const nodes = data.eqs.nodes(eq_idx);
        for (nodes) |node_idx| {
            if (!data.nodes.isResolved(node_idx)) continue :loop;
        }
        const coefs = data.eqs.coefs(eq_idx);
        const rhs = data.eqs.rhs(eq_idx);
        var sum_x: i64 = 0;
        var sum_y: i64 = 0;
        for (nodes, coefs) |node_idx, coef| {
            const val = data.nodes.value(node_idx).*;
            sum_x += @as(i64, coef) * val.x;
            sum_y += @as(i64, coef) * val.y;
        }
        if (sum_x == rhs.x and sum_y == rhs.y) continue;
        log.err("contradiction in equation {}", .{eq_idx});
        return error.Contradiction;
    }
}

fn readFile(file_name: []const u8, io: std.Io, gpa: Allocator, aa: Allocator, data: *Data) !void {
    var file = try std.Io.Dir.cwd().openFile(io, file_name, .{});
    defer file.close(io);

    var nodes: Nodes.Inserter = .empty;
    defer nodes.deinit(gpa);
    var eqs: Equations.Inserter = .empty;
    defer eqs.deinit(gpa);

    var buf: [1024]u8 = undefined;
    var reader = file.reader(io, &buf);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        try parse(gpa, aa, &nodes, &eqs, line);
    }
    data.nodes = nodes.finish();
    data.eqs = try eqs.finish(gpa, @intCast(data.nodes.items.len));
}

fn parse(gpa: Allocator, aa: Allocator, nodes: *Nodes.Inserter, eqs: *Equations.Inserter, line: []const u8) !void {
    var buf = line;
    const key = parseKey(&buf);
    try skipString(&buf, " is ");
    const src = try nodes.intern(gpa, aa, key);
    if (hasString(&buf, "between ")) {
        const key0 = parseKey(&buf);
        try skipString(&buf, " and ");
        const key1 = parseKey(&buf);
        assert(buf.len == 0);
        const id0 = try nodes.intern(gpa, aa, key0);
        const id1 = try nodes.intern(gpa, aa, key1);
        try eqs.avg(gpa, .{ src, id0, id1 });
    } else if (hasString(&buf, "at ")) {
        const coords = try parseCoords(&buf);
        assert(buf.len == 0);
        try eqs.abs(gpa, src, coords);
    } else {
        const offset = try parseCoords(&buf);
        try skipString(&buf, " from ");
        const key_from = parseKey(&buf);
        assert(buf.len == 0);
        const from = try nodes.intern(gpa, aa, key_from);
        try eqs.rel(gpa, .{ src, from }, offset);
    }
}

fn parseKey(buf: *[]const u8) []const u8 {
    const end = for (buf.*, 0..) |c, idx| {
        if (c == ' ') break idx;
    } else buf.len;
    defer buf.* = buf.*[end..];
    return buf.*[0..end];
}

fn parseCoords(buf: *[]const u8) !Coords {
    const mid = for (buf.*, 0..) |c, idx| {
        if (c == ',') break idx;
    } else unreachable;
    const end = for (buf.*[mid + 1 ..], mid + 1..) |c, idx| {
        if (c == ' ') break idx;
    } else buf.len;
    const x = try std.fmt.parseInt(i32, buf.*[0..mid], 10);
    const y = try std.fmt.parseInt(i32, buf.*[mid + 1 .. end], 10);
    buf.* = buf.*[end..];
    return .{ .x = x, .y = y };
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
