#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import File_System
    import JSON
    import Manifest_Loader
    import Testing

    private struct Count: RawRepresentable, JSON.Coded {
        let rawValue: Int
    }

    extension Allocations {
        static let unwritable = "/dev/null/manifest"
        static let configuration = Manifest.Configuration(
            root: unwritable,
            filename: File.Path.Component(unchecked: "Lint.swift"),
            binding: "manifest",
            dependencies: []
        )

        @Test
        func `Manifest.Loader.load(_:configuration:) refuses a root it cannot create`() {
            // CEILING: the paths of the driver project, the File.Path of rule-codes/file-system and the error text are strings.
            Self.record("Manifest.Loader.load(_:configuration:)", expected: 18) {
                do throws(Manifest.Loader.Error) {
                    Benchmark.consume(try Manifest.Loader.load(Count.self, configuration: Self.configuration))
                } catch {}
            }
        }

        @Test
        func `Manifest.Loader.load(_:from:named:binding:dependencies:toolchain:) refuses a root it cannot create`() {
            // CEILING: as load(_:configuration:).
            Self.record("Manifest.Loader.load(_:from:named:binding:dependencies:toolchain:)", expected: 18) {
                do throws(Manifest.Loader.Error) {
                    Benchmark.consume(
                        try Manifest.Loader.load(
                            Count.self,
                            from: Self.unwritable,
                            named: File.Path.Component(unchecked: "Lint.swift"),
                            binding: "manifest",
                            dependencies: []
                        )
                    )
                } catch {}
            }
        }
    }
#endif
