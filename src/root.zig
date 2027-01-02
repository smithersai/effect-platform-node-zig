//! Synchronous command and file services backed by effect-platform-node-shared.
//! Reuse the shared service keys so plans cross package boundaries unchanged.
const shared = @import("platform_shared");
pub const effect = shared.effect;
pub const node_path = shared.node_path;
pub const node_url = shared.node_url;
pub const FileUrl = shared.FileUrl;
pub const UrlFailure = shared.UrlFailure;
pub const NodeRuntime = shared.NodeRuntime;
pub const NodePath = shared.NodePath;
pub const NodeFileSystem = shared.NodeFileSystem;
pub const Path = shared.Path;
pub const FileSystem = shared.FileSystem;
pub const Read = shared.Read;
pub const Metadata = shared.Metadata;
pub const Info = shared.Info;
pub const StatMode = shared.StatMode;
pub const StatRuntime = shared.StatRuntime;
pub const modifiedAtMs = shared.modifiedAtMs;
pub const modifiedAtMsFor = shared.modifiedAtMsFor;
pub const Failure = shared.Failure;

/// Only file reads and lexical paths. There is no process, terminal
/// or stream provider and no Layer construction or resource acquisition.
pub const NodeServices = struct {
    pub const FilesAndPaths = struct {
        files: FileSystem.Service,
        paths: Path.Service = NodePath.layer,

        /// Bind just this plan. Its own inner bindings take precedence.
        /// Both services and all plan inputs must outlive every evaluation.
        pub fn provide(self: FilesAndPaths, plan: anytype) @TypeOf(plan
            .provideService(Path, self.paths)
            .provideService(FileSystem, self.files)) {
            return plan.provideService(Path, self.paths).provideService(FileSystem, self.files);
        }
    };

    /// Borrow the caller's provider, using the host path dialect.
    pub fn filesAndPaths(files: FileSystem.Service) FilesAndPaths {
        return .{ .files = files };
    }
};

test {
    _ = @import("tests.zig");
}
