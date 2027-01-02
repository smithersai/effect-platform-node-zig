const std = @import("std");
const t = std.testing;
const platform = @import("root.zig");
const shared = @import("platform_shared");
const fx = platform.effect;
const services = platform.NodeServices.filesAndPaths;

fn provider(dir: std.Io.Dir) platform.NodeFileSystem {
    return .{ .io = t.io, .dir = dir };
}

test "the facade and shared package use the very same service keys and exit types" {
    try t.expect(platform.NodeRuntime == shared.NodeRuntime);
    try t.expect(platform.NodeFileSystem == shared.NodeFileSystem);
    try t.expect(platform.StatRuntime == shared.StatRuntime);
    try t.expect(platform.StatMode == shared.StatMode);
    try t.expect(platform.NodePath == shared.NodePath);
    try t.expect(platform.node_url == shared.node_url);
    try t.expect(platform.node_path == shared.node_path);
    const relative = try platform.node_path.relativePosixAlloc(t.allocator, "/app", "src", "out");
    defer t.allocator.free(relative);
    try t.expectEqualStrings("../out", relative);
    try t.expectError(error.RelativeWorkingDirectory, platform.node_path.relativePosixAlloc(t.allocator, ".", "/src", "/out"));
    try t.expect(platform.FileUrl == shared.FileUrl);
    try t.expect(platform.UrlFailure == shared.UrlFailure);
    try t.expect(platform.Read == shared.Read);
    try t.expect(platform.Failure == shared.Failure);
    try t.expect(platform.Path == shared.Path);
    try t.expect(platform.FileSystem == shared.FileSystem);
    try t.expect(platform.effect == shared.effect);
    const fs = provider(.cwd());
    const plan = shared.effect.all(void, .{
        .paths = shared.effect.service(shared.Path, void),
        .files = shared.effect.service(shared.FileSystem, void),
    });
    const bound = services(&fs).provide(plan);
    const result = bound.run().success;
    try t.expectEqual(shared.NodePath.layer, result.paths);
    try t.expectEqual(&fs, result.files);
    const other = fx.service(platform.FileSystem, void).provideService(shared.FileSystem, &fs);
    try t.expectEqual(&fs, other.run().success);
}

test "a provided plan borrows its directory and rechecks the file on each run" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const fs = provider(tmp.dir);
    const entry = platform.Metadata{ .path = "case.json" };
    const exists = entry.exists();
    const check = services(&fs).provide(exists);
    try t.expect(exists.run() == .defect);
    try t.expect(!check.run().success);
    try tmp.dir.writeFile(t.io, .{ .sub_path = entry.path, .data = "first" });
    try t.expect(check.run().success);
    const request = platform.Read{ .path = entry.path, .allocator = t.allocator, .max_bytes = 5 };
    const read = services(&fs).provide(request.readFile());
    const first = read.run().success;
    defer t.allocator.free(first);
    try tmp.dir.writeFile(t.io, .{ .sub_path = entry.path, .data = "second" });
    try t.expectEqual(.too_large, read.run().failure.reason);
    try t.expectEqualStrings("first", first);
    try t.expect(exists.run() == .defect);
}

test "inner file and path bindings win without affecting siblings" {
    var a = t.tmpDir(.{});
    defer a.cleanup();
    var b = t.tmpDir(.{});
    defer b.cleanup();
    const outer = provider(a.dir);
    const inner = provider(b.dir);
    try a.dir.writeFile(t.io, .{ .sub_path = "case.json", .data = "{}" });
    const entry = platform.Metadata{ .path = "case.json" };
    const inside = platform.NodeServices.FilesAndPaths{ .files = &inner, .paths = platform.NodePath.layerWin32 };
    const outside = platform.NodeServices.FilesAndPaths{ .files = &outer, .paths = platform.NodePath.layerPosix };
    const path = fx.service(platform.Path, platform.Failure);
    const plan = outside.provide(fx.all(platform.Failure, .{
        .first = entry.exists(),
        .inner = inside.provide(entry.exists()),
        .inner_path = inside.provide(path),
        .outer_path = path,
        .last = entry.exists(),
    }));
    const values = plan.run().success;
    try t.expect(values.first and values.last and !values.inner);
    try t.expectEqualStrings("case.json", values.inner_path.basename("dir\\case.json"));
    try t.expectEqualStrings("dir\\case.json", values.outer_path.basename("dir\\case.json"));
    try t.expect(path.run() == .defect);
}

test "unrelated services remain absent, including after failure and interruption" {
    const Missing = struct {
        pub const Service = *const u32;
    };
    const fs = provider(.cwd());
    const bundle = services(&fs);
    const required = bundle.provide(fx.service(Missing, void));
    const optional = bundle.provide(fx.serviceOption(Missing, void));
    try t.expect(required.run() == .defect);
    try t.expectEqual(null, optional.run().success);
    const Plan = fx.Effect(void, error{Unavailable});
    const failed = bundle.provide(Plan.fail(error.Unavailable));
    try t.expectEqual(error.Unavailable, failed.run().failure);
    const interrupted = bundle.provide(Plan.interrupt(7));
    try t.expectEqual(7, interrupted.run().interrupted.?);
    const lookup = fx.serviceOption(platform.FileSystem, void);
    try t.expectEqual(null, lookup.run().success);
    try t.expectEqual(&fs, bundle.provide(lookup).run().success.?);
}

test "scope and filesystem identities survive the public service wrapper" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const fs = provider(tmp.dir);
    const file = shared.Metadata{ .path = "data" };
    const scoped = fx.scoped(1, file.exists());
    try t.expect(scoped.run() == .defect);
    const from_public = services(&fs).provide(scoped);
    const direct = scoped.provideService(platform.FileSystem, &fs);
    try t.expect(!from_public.run().success);
    try t.expect(!direct.run().success);
    try tmp.dir.writeFile(t.io, .{ .sub_path = "data", .data = "ok" });
    try t.expect(from_public.run().success);
    try t.expect(direct.run().success);
}

test "a metadata request follows the provider's runtime without changing Node defaults" {
    const Host = struct {
        fn stat(ctx: ?*anyopaque, dir: std.Io.Dir, name: []const u8, options: std.Io.Dir.StatFileOptions) std.Io.Dir.StatFileError!std.Io.File.Stat {
            var entry = try t.io.vtable.dirStatFile(ctx, dir, name, options);
            entry.mtime = .{ .nanoseconds = 1_000_600_000 };
            return entry;
        }
    };

    var table = t.io.vtable.*;
    table.dirStatFile = Host.stat;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const defaults = platform.NodeFileSystem{
        .io = .{ .userdata = t.io.userdata, .vtable = &table },
        .dir = tmp.dir,
    };
    try t.expectEqual(platform.StatRuntime.node, defaults.stat_runtime);
    try t.expectEqual(platform.StatMode.bigint, defaults.stat_mode);
    var node = defaults;
    node.stat_mode = .number;
    var bun = node;
    bun.stat_runtime = .bun;
    const query = shared.Metadata{ .path = "." };
    const plan = query.stat();
    try t.expectEqual(@as(?i64, 1000), services(&defaults).provide(plan).run().success.modified_at_ms);
    try t.expectEqual(@as(?i64, 1001), services(&node).provide(plan).run().success.modified_at_ms);
    try t.expectEqual(@as(?i64, 1000), services(&bun).provide(plan).run().success.modified_at_ms);
    try t.expectEqual(@as(?i64, 1001), services(&node).provide(plan).run().success.modified_at_ms);

    const sub_ms: std.Io.Timestamp = .{ .nanoseconds = 1_000_600_000 };
    try t.expectEqual(@as(?i64, 1000), platform.modifiedAtMsFor(sub_ms, .number, .bun));
    try t.expectEqual(@as(?i64, 1001), platform.modifiedAtMsFor(sub_ms, .number, .node));

    const time: std.Io.Timestamp = .{ .nanoseconds = 1_735_116_390_032_999_999 };
    try t.expectEqual(@as(?i64, 1_735_116_390_032), platform.modifiedAtMs(time, .bigint));
    try t.expectEqual(@as(?i64, 1_735_116_390_033), platform.modifiedAtMsFor(time, .number, .bun));
}
