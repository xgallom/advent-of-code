const std = @import("std");

const ExeConfig = struct {
    year: []const u8,
    task: []const u8,
    root_source_file: []const u8,
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const exe_configs = [_]ExeConfig{
        // 2024
        // .{ .year = "2024", .task = "01", .root_source_file = "src/2024/task_01.zig" },
        // .{ .year = "2024", .task = "02", .root_source_file = "src/2024/task_02.zig" },
        // .{ .year = "2024", .task = "03", .root_source_file = "src/2024/task_03.zig" },
        // .{ .year = "2024", .task = "04", .root_source_file = "src/2024/task_04.zig" },
        // .{ .year = "2024", .task = "05", .root_source_file = "src/2024/task_05.zig" },
        // .{ .year = "2024", .task = "06", .root_source_file = "src/2024/task_06.zig" },
        // .{ .year = "2024", .task = "07", .root_source_file = "src/2024/task_07.zig" },
        // .{ .year = "2024", .task = "08", .root_source_file = "src/2024/task_08.zig" },
        // .{ .year = "2024", .task = "09", .root_source_file = "src/2024/task_09.zig" },
        // .{ .year = "2024", .task = "10", .root_source_file = "src/2024/task_10.zig" },
        // .{ .year = "2024", .task = "11", .root_source_file = "src/2024/task_11.zig" },
        // .{ .year = "2024", .task = "12", .root_source_file = "src/2024/task_12.zig" },
        // .{ .year = "2024", .task = "13", .root_source_file = "src/2024/task_13.zig" },
        // .{ .year = "2024", .task = "14", .root_source_file = "src/2024/task_14.zig" },
        // .{ .year = "2024", .task = "15", .root_source_file = "src/2024/task_15.zig" },
        // .{ .year = "2024", .task = "16", .root_source_file = "src/2024/task_16.zig" },
        // .{ .year = "2024", .task = "17", .root_source_file = "src/2024/task_17.zig" },
        // .{ .year = "2024", .task = "18", .root_source_file = "src/2024/task_18.zig" },
        // .{ .year = "2024", .task = "19", .root_source_file = "src/2024/task_19.zig" },
        // .{ .year = "2024", .task = "20", .root_source_file = "src/2024/task_20.zig" },
        // .{ .year = "2024", .task = "21", .root_source_file = "src/2024/task_21.zig" },
        // .{ .year = "2024", .task = "22", .root_source_file = "src/2024/task_22.zig" },
        // .{ .year = "2024", .task = "23", .root_source_file = "src/2024/task_23.zig" },
        // .{ .year = "2024", .task = "24", .root_source_file = "src/2024/task_24.zig" },
        // .{ .year = "2024", .task = "25", .root_source_file = "src/2024/task_25.zig" },
        // 2025
        // .{ .year = "2025", .task = "01", .root_source_file = "src/2025/task_01.zig" },
        // .{ .year = "2025", .task = "02", .root_source_file = "src/2025/task_02.zig" },
        // .{ .year = "2025", .task = "03", .root_source_file = "src/2025/task_03.zig" },
        // .{ .year = "2025", .task = "04", .root_source_file = "src/2025/task_04.zig" },
        // .{ .year = "2025", .task = "05", .root_source_file = "src/2025/task_05.zig" },
        // .{ .year = "2025", .task = "06", .root_source_file = "src/2025/task_06.zig" },
        // .{ .year = "2025", .task = "07", .root_source_file = "src/2025/task_07.zig" },
        // .{ .year = "2025", .task = "08", .root_source_file = "src/2025/task_08.zig" },
        // .{ .year = "2025", .task = "09", .root_source_file = "src/2025/task_09.zig" },
        // .{ .year = "2025", .task = "10", .root_source_file = "src/2025/task_10.zig" },
        // .{ .year = "2025", .task = "11", .root_source_file = "src/2025/task_11.zig" },
        // .{ .year = "2025", .task = "12", .root_source_file = "src/2025/task_12.zig" },
        // 2026
        .{ .year = "2026", .task = "01", .root_source_file = "src/2026/task_01.zig" },
        .{ .year = "2026", .task = "02", .root_source_file = "src/2026/task_02.zig" },
        .{ .year = "2026", .task = "03", .root_source_file = "src/2026/task_03.zig" },
        .{ .year = "2026", .task = "04", .root_source_file = "src/2026/task_04.zig" },
        .{ .year = "2026", .task = "05", .root_source_file = "src/2026/task_05.zig" },
        .{ .year = "2026", .task = "06", .root_source_file = "src/2026/task_06.zig" },
        .{ .year = "2026", .task = "07", .root_source_file = "src/2026/task_07.zig" },
        .{ .year = "2026", .task = "08", .root_source_file = "src/2026/task_08.zig" },
        .{ .year = "2026", .task = "09", .root_source_file = "src/2026/task_09.zig" },
        .{ .year = "2026", .task = "10", .root_source_file = "src/2026/task_10.zig" },
        .{ .year = "2026", .task = "11", .root_source_file = "src/2026/task_11.zig" },
        .{ .year = "2026", .task = "12", .root_source_file = "src/2026/task_12.zig" },
    };

    for (exe_configs[0..]) |exe_config| {
        const name = b.fmt("advent-of-code-{s}-{s}", .{ exe_config.year, exe_config.task });
        const exe = b.addExecutable(.{
            .name = name,
            .root_module = b.addModule(name, .{
                .root_source_file = b.path(exe_config.root_source_file),
                .target = target,
                .optimize = optimize,
            }),
        });

        const install_exe = b.addInstallArtifact(exe, .{});
        b.getInstallStep().dependOn(&install_exe.step);

        const run_cmd = b.addRunArtifact(exe);
        run_cmd.step.dependOn(&install_exe.step);
        run_cmd.addPassthruArgs();

        const run_step = b.step(
            b.fmt("run-{s}-{s}", .{ exe_config.year, exe_config.task }),
            b.fmt("Run advent of code year {s} task {s}", .{ exe_config.year, exe_config.task }),
        );
        run_step.dependOn(&run_cmd.step);

        const exe_tests = b.addTest(.{
            .root_module = exe.root_module,
        });
        const run_exe_tests = b.addRunArtifact(exe_tests);

        const test_step = b.step(
            b.fmt("test-{s}-{s}", .{ exe_config.year, exe_config.task }),
            b.fmt("Run advent of code year {s} task {s} tests", .{ exe_config.year, exe_config.task }),
        );
        test_step.dependOn(&run_exe_tests.step);
    }
}
