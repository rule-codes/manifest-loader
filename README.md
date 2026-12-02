# manifest-loader

Use this package when a tool takes its configuration from a Swift source file, such as a `Lint.swift` at a package root, and needs to compile that file and get its value back. Start from `Manifest.Loader.load(_:configuration:)`. To fold a manifest with the manifests it inherits from, use manifest-resolver; to run a manifest as a program, use manifest-executable; to describe a manifest's location and dependencies, use manifest.

## Laws

- `Manifest.Loader.load(_:configuration:)` writes a SwiftPM package to `.swift-manifest/<filename>` under the root, copies the manifest into an executable target beside a generated entry point, and builds and runs it with `swift run`. Every load runs this subprocess. The generated files are left in place.
- The entry point imports `JSON` and `File_System`, writes the binding's `jsonString()` to a file, and the loader decodes `Output` from that JSON. The dependencies must therefore provide those two modules as well as whatever the manifest imports. Every dependency is a local path package.
- With `toolchain` set, that path is run as the `swift` executable. Otherwise `swift` is found through `/usr/bin/env`. A non-zero exit fails the load.
