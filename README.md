# Effect Node for Zig

Check that a command left no output file in a replay workspace. Run
the check again after creating the file to see the failure case.

This library implements a synchronous subset of
[`@effect/platform-node` 4.2.1](https://www.npmjs.com/package/@effect/platform-node/v/4.2.1).
It combines file reads and lexical paths in one scope. Its command runner,
keys and error types come from
[the shared Node package](https://github.com/smithersai/effect-platform-node-shared-zig).
There is no dependency on Node when running a Zig application.

## Try the command

Start in an empty directory on Linux x86-64 with Git and Zig 0.17.1.
The initial build needs a writable cache and network access to GitHub
for four public Zig dependencies. It may take several minutes.

```sh
git clone --depth 1 --branch main https://github.com/smithersai/effect-platform-node-zig.git
cd effect-platform-node-zig
zig build example
zig build test --summary all
```

Expect `output absent` on standard error and a passing test summary.
The [example](examples/demo.zig) checks the directory first so that a
missing workspace is an error. Run from the root of the clone.

To try the opposite case, use the installed executable in a temporary
working directory. This leaves the original example unchanged.

```sh
zig build
bin="$PWD/zig-out/bin/check-fixture"
(
  set -eu
  tmp=$(mktemp -d)
  trap 'rm -rf -- "$tmp"' EXIT
  mkdir -p "$tmp/examples/workspace"
  cd "$tmp"
  "$bin"
  touch examples/workspace/output.txt
  code=0
  "$bin" || code=$?
  test "$code" = 2
)
```

Expect two lines on standard error.

```text
output absent
unexpected output
```

## Use it in a project

From the parent directory of the clone, create a sibling project.

```sh
mkdir inspect_workspace
cd inspect_workspace
zig init
```

Insert this entry inside `.dependencies` in `build.zig.zon`.

```zig
.platform = .{ .path = "../effect-platform-node-zig" },
```

After creating the executable `exe` in `build.zig`, add these lines.

```zig
const dep = b.dependency("platform", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("platform", dep.module("platform"));
```

Replace `src/main.zig` with this program.

```zig
const std = @import("std");
const platform = @import("platform");
const fx = platform.effect;

pub fn main(init: std.process.Init) !void {
    const fs = platform.NodeFileSystem{ .dir = std.Io.Dir.cwd(), .io = init.io };
    const services = platform.NodeServices.filesAndPaths(&fs);
    const request = platform.Metadata{ .path = "src/main.zig" };
    const check = services.provide(fx.all(platform.Failure, .{
        .paths = fx.service(platform.Path, platform.Failure),
        .present = request.exists(),
    }));
    switch (check.run()) {
        .success => |v| std.debug.print("{s} present = {}\n", .{ v.paths.basename(request.path), v.present }),
        .failure => |err| return err.cause,
        .defect => return error.MissingService,
        .interrupted => return error.Canceled,
    }
}
```

Run `zig build run` in `inspect_workspace`. Expect
`main.zig present = true` on standard error. Change the request to
`src/missing.zig` in this fresh project and expect
`missing.zig present = false`. Restore the original example.

## What the scope provides

- `NodeServices.filesAndPaths(&fs)` borrows a filesystem and uses the host
  path syntax. For a different lexical dialect, initialize
  `NodeServices.FilesAndPaths{ .files = &fs, .paths = platform.NodePath.layerWin32 }`
  or choose `layerPosix`. The filesystem still uses the host OS.
- `services.provide(plan)` returns a lazy plan. Each run sees current file
  contents. A provider inside the plan takes precedence for that scope.
  Keep the directory, filesystem, allocator, requests and input strings
  alive for all runs and uses of borrowed results.
- `Metadata.exists()`, `Metadata.stat()` and `Read.readFile()` use the
  same `FileSystem` key as the shared library. Free each successful read
  with the supplied allocator. See [the service contracts](https://github.com/smithersai/effect-platform-node-shared-zig#service-contracts)
  for bounds, errors and timestamp precision.
- `FileUrl.plan()` converts local URLs and absolute paths in the scoped
  dialect. A `.resolve` request locates a simple relative module reference.
  The [worked example](https://github.com/smithersai/effect-platform-node-shared-zig#convert-a-local-file-url)
  uses the same request and failure types. Use `services.provide(request.plan())`
  to supply the dialect from this scope. Free each successful result with
  the request allocator. A decoded NUL is valid text and fails a file read.
- `NodeRuntime.runMain` runs a borrowed command once and returns a byte.
  The caller supplies the reporter and can replace the status in teardown.
  Keep error payloads alive until teardown completes. This runner does
  not handle OS signals or asynchronous cleanup.

Use trusted, stable directories. Absolute names, parent segments and
links can escape the selected directory. Checking presence provides no
guarantee about later access. Avoid concurrent replacement and device
files. The package omits writes, watchers, arbitrary URL parsing, a general
Layer runtime, terminal I/O, standard streams and child processes.
Keep the original Node implementation for callers that require those
services or a complete `NodeServices.layer`.

## Compare with Node

Run these commands from the library checkout. The last two require
Node.js 24.22.2, npm and access to the npm registry.

```sh
zig fmt --check build.zig build.zig.zon src examples tests
zig build test -Doptimize=ReleaseSafe --summary all
npm ci --prefix tests --ignore-scripts --no-audit --no-fund
zig build parity
```

Expect `Matched and rechecked 56 workspace cases`. The
[reference test](tests/parity.mjs) uses the original Node service layer.
It compares joins, existence, metadata and file bytes or error categories
against the Zig program. For every path, it also compares the serialized
file URL, decoded path and a sibling README reference inside a workspace
whose name contains a space, hash and percent sign. It rereads the same
inputs after the comparison.
The last cases exercise the [replay workspace check](https://github.com/smithersai/t3code/blob/68a900d014bcfb396f1e3be52084a524387f4524/apps/server/src/orchestration-v2/testkit/ProviderReplayFixtures.ts#L155-L165)
with both filenames present, absent and removed again. No provider or
replay engine runs in this test.

## Upgrades and cleanup

This is the first candidate. There is no prior supported release or
stored state to migrate. Pin reviewed revisions, rerun the examples
and compare real calls before adoption. Revert the dependency pin to
roll back. To clean up, remove the disposable `inspect_workspace` project
and the clone, or delete `.zig-cache`, `zig-out` and `tests/node_modules`
inside the clone.

[Changelog](CHANGELOG.md) · [MIT license](LICENSE)
