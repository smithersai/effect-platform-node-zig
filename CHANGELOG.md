# Changelog

## Unreleased

- Share the new POSIX path helpers and dialect types with the Node adapter.
  Keep any separate imports of `platform_shared` and `node_path` aligned.

## 0.2.0

- Expose the shared file service’s Bun date option and conversion helpers.
  Test the same request with two providers. Node remains the default.

## 0.1.0

- Align the shared Node service with the Effect runtime used by schema decoding. Test the same files through direct and scoped imports.

- Bind a borrowed filesystem and lexical path dialect to a synchronous Effect plan.
- Reuse the shared command runner, service keys, read requests and metadata types.
- Convert absolute local file URLs and resolve nearby modules with the scoped path service.
- Compare workspace checks against the Node 4.2.1 service layer.
