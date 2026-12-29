//! Check that a replay workspace has no unexpected output.
const std = @import("std");
const platform = @import("platform");
const fx = platform.effect;
const Exit = fx.Exit(bool, platform.Failure);

fn report(_: void, exit: *const Exit) void {
    switch (exit.*) {
        .failure => |failure| std.debug.print("{s} failed for {s}\n", .{ @tagName(failure.operation), failure.path }),
        .defect => |text| std.debug.print("{s}\n", .{text}),
        else => unreachable,
    }
}

fn finish(_: void, exit: *const Exit, code: u8) u8 {
    if (exit.* != .success) return code;
    if (exit.success) {
        std.debug.print("unexpected output\n", .{});
        return 2;
    }
    std.debug.print("output absent\n", .{});
    return 0;
}

pub fn main(init: std.process.Init) !u8 {
    const fs = platform.NodeFileSystem{ .io = init.io, .dir = std.Io.Dir.cwd() };
    const services = platform.NodeServices.filesAndPaths(&fs);
    const paths = services.provide(fx.service(platform.Path, void)).run().success;
    const directory = try paths.joinAlloc(init.gpa, &.{ "examples", "workspace" });
    defer init.gpa.free(directory);
    const info = try fs.stat(directory);
    if (info.kind != .directory) return error.ExpectedWorkspaceDirectory;
    const name = try paths.joinAlloc(init.gpa, &.{ directory, "output.txt" });
    defer init.gpa.free(name);
    const request = platform.Metadata{ .path = name };
    const check = services.provide(request.exists());
    return platform.NodeRuntime.runMain(&check, {}, .{ .report = report, .teardown = finish });
}
