const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const client = b.addExecutable(.{
        .name = "statusblocks",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/client/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const server = b.addExecutable(.{
        .name = "statusblocks-server",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/server/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(client);
    b.installArtifact(server);

    const run_step = b.step("run", "Run the client app");
    const run_cmd = b.addRunArtifact(client);

    const run_step_server = b.step("run-server", "Run the server app");
    const run_cmd_server = b.addRunArtifact(server);

    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    run_step_server.dependOn(&run_cmd_server.step);
    run_cmd_server.step.dependOn(b.getInstallStep());
    run_cmd_server.addPassthruArgs();
}
