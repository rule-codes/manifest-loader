internal import Environment
public import File_System
internal import ISO_9899_String
public import JSON
public import Manifest
internal import Process

extension Manifest {

    public enum Loader: Swift.Sendable {}
}

extension Manifest.Loader {

    public static func load<Output: JSON.Coded>(
        _ output: Output.Type,
        configuration: Manifest.Configuration
    ) throws(Self.Error) -> Output {

        let evalRoot =
            configuration.root
            + "/.swift-manifest/" + configuration.filename.string
        let outputPath = try _path(evalRoot + "/.output.json")
        let manifestSourcePath = try _path(configuration.root + "/" + configuration.filename.string)

        try _materialize(
            evalRoot: evalRoot,
            outputPath: outputPath,
            manifestSourcePath: manifestSourcePath,
            configuration: configuration
        )

        try _runDriver(evalRoot: evalRoot, outputPath: outputPath, configuration: configuration)

        let captured: Swift.String = try _readCapturedOutput(at: outputPath)

        do throws(JSON.Error) {
            return try Output.coder.parse(captured)
        } catch {
            throw .decoding(error)
        }
    }

    public static func load<Output: JSON.Coded>(
        _ output: Output.Type,
        from root: Swift.String,
        named filename: File.Path.Component,
        binding: Swift.String,
        dependencies: [Manifest.Dependency],
        toolchain: Swift.String? = nil
    ) throws(Self.Error) -> Output {
        try load(
            output,
            configuration: Manifest.Configuration(
                root: root,
                filename: filename,
                binding: binding,
                dependencies: dependencies,
                toolchain: toolchain
            )
        )
    }
}

extension Manifest.Loader {
    @usableFromInline
    internal static func _materialize(
        evalRoot: Swift.String,
        outputPath: File.Path,
        manifestSourcePath: File.Path,
        configuration: Manifest.Configuration
    ) throws(Self.Error) {
        let driverDir = evalRoot + "/Sources/Driver"

        try _createDirectoryRecursive(at: try _path(driverDir))

        let packageSwift = _renderPackageSwift(
            evalRoot: evalRoot,
            configuration: configuration
        )
        try _writeAtomic(packageSwift, to: try _path(evalRoot + "/Package.swift"))

        let driverSwift = _renderDriverMain(
            binding: configuration.binding,
            imports: configuration.dependencies.flatMap(\.imports)
        )
        try _writeAtomic(driverSwift, to: try _path(driverDir + "/Driver.swift"))

        let manifestBytes: Swift.String = try _readEntireFile(at: manifestSourcePath)
        try _writeAtomic(manifestBytes, to: try _path(driverDir + "/" + configuration.filename.string))
    }

    @usableFromInline
    internal static func _path(_ text: Swift.String) throws(Self.Error) -> File.Path {
        do throws(Path.Error) {
            return try File.Path(text)
        } catch {
            throw .projectMaterialization(reason: "invalid path \(text): \(error)")
        }
    }

    @usableFromInline
    internal static func _createDirectoryRecursive(
        at path: File.Path
    )
        throws(Self.Error)
    {
        do throws(File.System.Create.Directory.Error) {
            try File.Directory(path).create.recursive()
        } catch {
            throw .projectMaterialization(reason: "create directory \(path.string): \(error)")
        }
    }

    @usableFromInline
    internal static func _writeAtomic(
        _ contents: Swift.String,
        to path: File.Path
    ) throws(Self.Error) {
        do throws(File.System.Write.Atomic.Error) {
            try File(path).write.atomic(contents)
        } catch {
            throw .projectMaterialization(reason: "write \(path.string): \(error)")
        }
    }

    @usableFromInline
    internal static func _readEntireFile(
        at path: File.Path
    )
        throws(Self.Error) -> Swift.String
    {
        let bytes: [Byte]
        do throws(Either<File.System.Read.Full.Error, Never>) {
            bytes = try File(path).read.full { (span: Swift.Span<Byte>) -> [Byte] in
                var array: [Byte] = []
                array.reserveCapacity(span.count)
                for i in (0..<span.count) {
                    array.append(span[i])
                }
                return array
            }
        } catch {
            throw .outputCaptureFailed(reason: "read \(path.string): \(error.value)")
        }
        return Swift.String(decoding: bytes, as: UTF8.self)
    }

    @usableFromInline
    internal static func _readCapturedOutput(
        at path: File.Path
    )
        throws(Self.Error) -> Swift.String
    {
        try _readEntireFile(at: path)
    }
}

extension Manifest.Loader {
    @usableFromInline
    internal static func _renderPackageSwift(
        evalRoot: Swift.String,
        configuration: Manifest.Configuration
    ) -> Swift.String {
        var lines: [Swift.String] = [
            "// swift-tools-version: 6.4",
            "// AUTO-GENERATED by swift-manifest. DO NOT EDIT.",
            "import PackageDescription",
            "",
            "let package = Package(",
            "    name: \"swift-manifest-driver\",",
            "    platforms: [",
            "        .macOS(.v27),",
            "        .iOS(.v27),",
            "        .tvOS(.v27),",
            "        .watchOS(.v27),",
            "        .visionOS(.v27)",
            "    ],",
            "    dependencies: [",
        ]

        for dep in configuration.dependencies {
            lines.append("        .package(path: \"\(dep.path)\"),")
        }

        lines.append(contentsOf: [
            "    ],",
            "    targets: [",
            "        .executableTarget(",
            "            name: \"Driver\",",
            "            dependencies: [",
        ])

        for dep in configuration.dependencies {
            lines.append(
                "                .product(name: \"\(dep.product.underlying)\", package: \"\(dep.name)\"),"
            )
        }

        lines.append(contentsOf: [
            "            ]",
            "        )",
            "    ],",
            "    swiftLanguageModes: [.v6]",
            ")",
            "",
        ])

        return lines.joined(separator: "\n")
    }

    @usableFromInline
    internal static func _renderDriverMain(
        binding: Swift.String,
        imports: [Swift.String]
    ) -> Swift.String {
        var lines: [Swift.String] = [
            "// AUTO-GENERATED by swift-manifest. DO NOT EDIT.",
            "import JSON",
            "import File_System",
        ]
        for module in imports {
            lines.append("import \(module)")
        }
        lines.append(contentsOf: [
            "",
            "@main",
            "enum __SwiftManifestDriver {",
            "    static func main() throws {",
            "        let outputPath = CommandLine.arguments[1]",
            "        let path = try File.Path(outputPath)",
            "        try File(path).write.atomic(text(\(binding)))",
            "    }",
            "",
            "    static func text<Value: JSON.Coded>(_ value: Value) throws(JSON.Error) -> Swift.String {",
            "        var bytes: [UInt8] = []",
            "        try Value.coder.serialize(value, into: &bytes)",
            "        return Swift.String(decoding: bytes, as: UTF8.self)",
            "    }",
            "}",
            "",
        ])
        return lines.joined(separator: "\n")
    }
}

extension Manifest.Loader {
    @usableFromInline
    internal static func _runDriver(
        evalRoot: Swift.String,
        outputPath: File.Path,
        configuration: Manifest.Configuration
    ) throws(Self.Error) {
        let executable: Swift.String
        let prefixArguments: [Swift.String]
        if let toolchain = configuration.toolchain {
            executable = toolchain
            prefixArguments = []
        } else {
            executable = "/usr/bin/env"
            prefixArguments = ["swift"]
        }

        let arguments: [Swift.String] =
            prefixArguments + [
                "run",
                "--package-path", evalRoot,
                "Driver",
                outputPath.string,
            ]

        let status: Process.Status
        do throws(Process.Error) {
            status = try Process.Spawn.run(
                Process.Spawn.Configuration(
                    executable: executable,
                    arguments: arguments
                )
            ).status
        } catch {
            throw .driverProcess(error)
        }

        guard status == .exited(code: 0) else {
            throw .driverNonZeroStatus(status)
        }
    }
}
