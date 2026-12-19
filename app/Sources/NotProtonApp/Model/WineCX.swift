// CrossOver's Wine, built from the source CodeWeavers publishes (see winecx/build.sh).
//
// Whoever builds it gets their own binaries, so there are no hashes to pin here. The build
// records them in a manifest instead, and a copy is checked against the one inside it. The
// Steam hook is compiled into its ntdll, so there is nothing to patch either.

import Foundation

enum WineCX {

    static let id = "26.3.0-winecx"
    static let toolName = "notproton-winecx"
    static let appName = "WineCX"
    static let manifestPath = "share/winecx/build.json"

    struct Manifest: Codable, Equatable {
        let build: String
        let loader: String
        let ntdll: [String: String]
    }

    // Parts of CrossOver that aren't open source. A tree with any of them came from CrossOver,
    // whatever its manifest says, and stays subject to the license check.
    static let proprietaryPaths = [
        "share/crossover", "lib/apple_gptk", "lib64/apple_gptk", "lib/apple_crossarchitecture",
    ]

    // What there is to say about the build without a copy of it at hand.
    static let unbuilt = runner(loader: "", ntdll: [:])

    static func build(inRoot root: URL) -> RunnerBuild? {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: root.appending(path: manifestPath)),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.build == id,
              !proprietaryPaths.contains(where: {
                  fm.fileExists(atPath: root.appending(path: $0).path(percentEncoded: false))
              }),
              Digest.sha256IfPresent(Clean.copy(of: CrossOverSource.unixLoader(inRoot: root))) == manifest.loader,
              SupportedRunners.build(loaderSHA256: manifest.loader) == nil
        else { return nil }

        var ntdll: [WineArch: String] = [:]
        for (name, hash) in manifest.ntdll {
            guard let arch = WineArch(rawValue: name) else { return nil }
            ntdll[arch] = hash
        }
        guard !ntdll.isEmpty else { return nil }
        return runner(loader: manifest.loader, ntdll: ntdll)
    }

    private static func runner(loader: String, ntdll: [WineArch: String]) -> RunnerBuild {
        RunnerBuild(
            bundleVersion: id,
            releaseVersion: "26.3",
            flavor: nil,
            loaderSHA256: loader,
            cleanNtdll: ntdll,
            patchedNtdll: ntdll,
            tools: [
                CompatTool(name: toolName, flavor: .rosetta, display: "CrossOver 26.3 - Open Source"),
            ],
            isOpenSource: true
        )
    }
}
