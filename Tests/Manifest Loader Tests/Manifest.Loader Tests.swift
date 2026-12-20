import File_System
import JSON
import Path
import Testing

@testable import Manifest_Loader

#if canImport(Darwin)
    import Darwin
#endif

enum `Manifest Tests` {}

extension `Manifest Tests` {
    @Suite struct Test {
        @Suite(.serialized) struct Integration {}
    }
}

extension `Manifest Tests`.Test.Integration {

    struct Count: RawRepresentable, JSON.Coded, Equatable {
        let rawValue: Int
    }

    #if !os(Windows)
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

            let fixtureRoot = "/tmp/swift-manifest-e2e-\(Swift.UInt64.random(in: .min ... .max))"
            try Manifest.Loader._createDirectoryRecursive(at: Manifest.Loader._path(fixtureRoot))

            try Manifest.Loader._writeAtomic(
                "import JSON\nstruct Count: RawRepresentable, JSON.Coded { let rawValue: Int }\nlet manifest = Count(rawValue: 42)\n",
                to: Manifest.Loader._path(fixtureRoot + "/Lint.swift")
            )

            let result = try Manifest.Loader.load(
                Count.self,
                from: fixtureRoot,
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
    #endif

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
}
