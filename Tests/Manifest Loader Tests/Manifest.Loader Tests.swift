import File_System
import JSON
import Manifest_Loader
import Path
import Process
import Testing

#if canImport(Darwin)
    import Darwin
#endif

@Suite
struct `Manifest.Loader Tests` {

    struct Count: RawRepresentable, JSON.Coded, Equatable {
        let rawValue: Int
    }

    static let manifest = "import JSON\nstruct Count: RawRepresentable, JSON.Coded { let rawValue: Int }\nlet manifest = Count(rawValue: 42)\n"

    func withRoot(output: String? = nil, _ body: (String) throws -> Void) throws {
        let root = try File.Path.Temporary.unique(prefix: "manifest-loader-")
        let build = root.string + "/.swift-manifest/Lint.swift"
        try File.Directory(File.Path(build)).create.recursive()
        defer {
            do throws(File.System.Delete.Error) { try File.Directory(root).delete.recursive() } catch { Issue.record(error) }
        }
        try File(File.Path(root.string + "/Lint.swift")).write.atomic(Self.manifest)
        if let output {
            try File(File.Path(build + "/.output.json")).write.atomic(output)
        }
        try body(root.string)
    }

    func load(
        _ root: String,
        named filename: File.Path.Component = File.Path.Component(unchecked: "Lint.swift"),
        dependencies: [Manifest.Dependency] = [],
        toolchain: String = "/usr/bin/true"
    ) throws(Manifest.Loader.Error) -> Count {
        try Manifest.Loader.load(
            Count.self,
            from: root,
            named: filename,
            binding: "manifest",
            dependencies: dependencies,
            toolchain: toolchain
        )
    }

    func text(_ path: String) throws -> String {
        try String(decoding: File(File.Path(path)).read.bytes(), as: UTF8.self)
    }

    @Test
    func `a toolchain that does not exist is refused`() throws {
        try withRoot(output: "42") { root in
            let error = #expect(throws: Manifest.Loader.Error.self) { try load(root, toolchain: root + "/none") }
            switch error {
            case .driverProcess?, .driverNonZeroStatus?: break
            default: Issue.record("expected a failure of the driver, got \(String(describing: error))")
            }
        }
    }

    @Test
    func `a manifest that does not exist is refused`() throws {
        try withRoot(output: "42") { root in
            let missing = try File.Path(root + "/None.swift").string
            let error = #expect(throws: Manifest.Loader.Error.self) { try load(root, named: File.Path.Component(unchecked: "None.swift")) }
            guard case .outputCaptureFailed(let reason)? = error else {
                Issue.record("expected outputCaptureFailed, got \(String(describing: error))")
                return
            }
            #expect(reason.hasPrefix("read \(missing): "))
        }
    }

    @Test
    func `a root that is no path is refused`() throws {
        #expect(
            throws: Manifest.Loader.Error.projectMaterialization(
                reason: "invalid path a\0b/.swift-manifest/Lint.swift/Sources/Driver: \(Path::Path.Error.containsInteriorNUL)"
            )
        ) {
            try load("a\0b")
        }
    }

    @Test
    func `a file that cannot be written is refused, and the error names it`() throws {
        try withRoot { root in
            let taken = try File.Path(root + "/.swift-manifest/Lint.swift/Package.swift")
            try File.Directory(taken).create.recursive()
            let error = #expect(throws: Manifest.Loader.Error.self) { try load(root) }
            guard case .projectMaterialization(let reason)? = error else {
                Issue.record("expected projectMaterialization, got \(String(describing: error))")
                return
            }
            #expect(reason.hasPrefix("write \(taken.string): "))
        }
    }

    #if !os(Windows)
        @Test
        func `the value is read from what the driver wrote`() throws {
            try withRoot(output: "42") { root in
                let value = try load(root)
                #expect(value == Count(rawValue: 42))
            }
        }

        @Test
        func `a backslash and a quote in a dependency path are escaped`() throws {
            try withRoot(output: "42") { root in
                _ = try load(
                    root,
                    dependencies: [
                        Manifest.Dependency(path: #"C:\packages\"lint""#, name: "lint", product: "Linter", imports: ["Linter"])
                    ]
                )
                let manifest = try text(root + "/.swift-manifest/Lint.swift/Package.swift")
                #expect(manifest.contains(#".package(path: "C:\\packages\\\"lint\""),"#))
            }
        }

        @Test
        func `the traits of a dependency stand in the generated manifest`() throws {
            try withRoot(output: "42") { root in
                _ = try load(
                    root,
                    dependencies: [
                        Manifest.Dependency(path: "/work/lint", name: "lint", product: "Linter", imports: ["Linter"], traits: ["Runner"]),
                        Manifest.Dependency(path: "/work/json", name: "json", product: "JSON", imports: ["JSON"]),
                    ]
                )
                let manifest = try text(root + "/.swift-manifest/Lint.swift/Package.swift")
                #expect(manifest.contains(#".package(path: "/work/lint", traits: ["Runner"]),"#))
                #expect(manifest.contains(#".package(path: "/work/json"),"#))
            }
        }

        @Test
        func `output that is no value of the type is a decoding error`() throws {
            try withRoot(output: #""many""#) { root in
                let error = #expect(throws: Manifest.Loader.Error.self) { try load(root) }
                guard case .decoding? = error else {
                    Issue.record("expected decoding, got \(String(describing: error))")
                    return
                }
            }
        }

        @Test
        func `a driver that writes nothing is refused, and the error names the file`() throws {
            try withRoot { root in
                let error = #expect(throws: Manifest.Loader.Error.self) { try load(root) }
                guard case .outputCaptureFailed(let reason)? = error else {
                    Issue.record("expected outputCaptureFailed, got \(String(describing: error))")
                    return
                }
                #expect(reason.hasPrefix("read \(root)/.swift-manifest/Lint.swift/.output.json: "))
            }
        }

        @Test
        func `a driver that fails is refused with its status, whatever an earlier one wrote`() throws {
            try withRoot(output: "42") { root in
                #expect(throws: Manifest.Loader.Error.driverNonZeroStatus(.exited(code: 1))) {
                    try load(root, toolchain: "/usr/bin/false")
                }
            }
        }

        @Test
        func `a root that can hold no directory is refused, and the error names it`() {
            let error = #expect(throws: Manifest.Loader.Error.self) { try load("/dev/null/manifest") }
            guard case .projectMaterialization(let reason)? = error else {
                Issue.record("expected projectMaterialization, got \(String(describing: error))")
                return
            }
            #expect(reason.hasPrefix("create directory /dev/null/manifest/.swift-manifest/Lint.swift/Sources/Driver: "))
        }

        @Test
        func `the driver's package names each dependency, its product and its imports`() throws {
            try withRoot(output: "42") { root in
                _ = try load(
                    root,
                    dependencies: [
                        Manifest.Dependency(path: "/packages/lint", name: "lint", product: "Lint Rules", imports: ["Lint_Rules", "Lint"])
                    ]
                )
                let build = root + "/.swift-manifest/Lint.swift"
                #expect(
                    try text(build + "/Package.swift") == """
                        // swift-tools-version: 6.4
                        // AUTO-GENERATED by swift-manifest. DO NOT EDIT.
                        import PackageDescription

                        let package = Package(
                            name: "swift-manifest-driver",
                            platforms: [
                                .macOS(.v27),
                                .iOS(.v27),
                                .tvOS(.v27),
                                .watchOS(.v27),
                                .visionOS(.v27)
                            ],
                            dependencies: [
                                .package(path: "/packages/lint"),
                            ],
                            targets: [
                                .executableTarget(
                                    name: "Driver",
                                    dependencies: [
                                        .product(name: "Lint Rules", package: "lint"),
                                    ]
                                )
                            ],
                            swiftLanguageModes: [.v6]
                        )

                        """
                )
                #expect(
                    try text(build + "/Sources/Driver/Driver.swift") == """
                        // AUTO-GENERATED by swift-manifest. DO NOT EDIT.
                        import JSON
                        import File_System
                        import Lint_Rules
                        import Lint

                        @main
                        enum __SwiftManifestDriver {
                            static func main() throws {
                                let outputPath = CommandLine.arguments[1]
                                let path = try File.Path(outputPath)
                                try File(path).write.atomic(text(manifest))
                            }

                            static func text<Value: JSON.Coded>(_ value: Value) throws(JSON.Error) -> Swift.String {
                                var bytes: [UInt8] = []
                                try Value.coder.serialize(value, into: &bytes)
                                return Swift.String(decoding: bytes, as: UTF8.self)
                            }
                        }

                        """
                )
                #expect(try text(build + "/Sources/Driver/Lint.swift") == Self.manifest)
            }
        }

        @Test
        func `driver shim round-trips a coded value through swift run subprocess`() throws {
            let testFilePath: Swift.String = #filePath
            let manifestPackageRoot = Self._directoryAncestor(of: testFilePath, levels: 3)
            let foundationsRoot = Self._directoryAncestor(of: manifestPackageRoot, levels: 1)

            guard
                let jsonPackagePath = Self._firstReadableDirectory(
                    [
                        manifestPackageRoot + "/.build/checkouts/json",
                        foundationsRoot + "/json",
                    ] + Self._checkoutsDirectoriesAboveTestImage().map { $0 + "/json" }
                ),
                let fileSystemPackagePath = Self._firstReadableDirectory(
                    [
                        manifestPackageRoot + "/.build/checkouts/file-system",
                        foundationsRoot + "/file-system",
                    ] + Self._checkoutsDirectoriesAboveTestImage().map { $0 + "/file-system" }
                )
            else {

                Issue.record(
                    """
                    Could not locate the json / file-system checkouts. \
                    Looked under \(manifestPackageRoot)/.build/checkouts and \
                    \(foundationsRoot). Run `swift build` once so SwiftPM resolves \
                    dependencies, or clone the packages as siblings.
                    """
                )
                return
            }

            try withRoot { root in
                let result = try Manifest.Loader.load(
                    Count.self,
                    from: root,
                    named: File.Path.Component(unchecked: "Lint.swift"),
                    binding: "manifest",
                    dependencies: [
                        Manifest.Dependency(
                            path: Path::Path(stringLiteral: jsonPackagePath),
                            name: "json",
                            product: "JSON",
                            imports: []
                        ),
                        Manifest.Dependency(
                            path: Path::Path(stringLiteral: fileSystemPackagePath),
                            name: "file-system",
                            product: "File System",
                            imports: []
                        ),
                    ]
                )

                #expect(result == Count(rawValue: 42))
            }
        }

        private static func _firstReadableDirectory(
            _ candidates: [Swift.String]
        ) -> Swift.String? {
            for candidate in candidates {
                do {
                    let directory = try File.Directory(validating: candidate)
                    _ = try directory.entries()
                    return candidate
                } catch {
                    continue
                }
            }
            return nil
        }

        private static func _testImagePath() -> Swift.String? {
            #if canImport(Darwin)
                var info = unsafe Dl_info()
                guard unsafe dladdr(#dsohandle, &info) != 0, let name = unsafe info.dli_fname else { return nil }
                return unsafe Swift.String(cString: name)
            #else
                guard let executable = CommandLine.arguments.first, executable.hasPrefix("/") else { return nil }
                return executable
            #endif
        }

        private static func _checkoutsDirectoriesAboveTestImage() -> [Swift.String] {
            guard var directory = Self._testImagePath() else { return [] }
            var candidates: [Swift.String] = []
            while let slash = directory.lastIndex(of: "/"), slash != directory.startIndex {
                directory = Swift.String(directory[..<slash])
                candidates.append(directory + "/checkouts")
            }
            return candidates
        }

        private static func _directoryAncestor(
            of path: Swift.String,
            levels: Int
        ) -> Swift.String {
            var current = path
            for _ in 0..<levels {
                guard let lastSlash = current.lastIndex(of: "/") else { return current }
                current = Swift.String(current[..<lastSlash])
            }
            return current
        }
    #endif
}
