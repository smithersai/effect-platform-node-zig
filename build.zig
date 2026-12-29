const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const lib = b.addModule("platform", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const opts = .{ .target = target, .optimize = optimize };
    lib.addImport("platform_shared", b.dependency("platform_shared", opts).module("platform"));
    const tests = b.addTest(.{ .root_module = lib });
    b.step("test", "Run unit tests").dependOn(&b.addRunArtifact(tests).step);

    const demo = b.addExecutable(.{
        .name = "check-fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/demo.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "platform", .module = lib }},
        }),
    });
    b.installArtifact(demo);
    b.step("example", "Check the example workspace").dependOn(&b.addRunArtifact(demo).step);

    const runner = b.addExecutable(.{
        .name = "platform-batch",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/parity.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "platform", .module = lib }},
        }),
    });
    const compare = b.addSystemCommand(&.{ "node", "tests/parity.mjs" });
    compare.addArtifactArg(runner);
    b.step("parity", "Compare with Effect Node 4.2.1").dependOn(&compare.step);
}
