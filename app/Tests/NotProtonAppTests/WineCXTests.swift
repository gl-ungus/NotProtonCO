import Foundation
import Testing

@testable import NotProtonApp

@Suite("Wine built from CodeWeavers' source")
struct WineCXTests {

    private let fm = FileManager.default

    private func scratch() throws -> URL {
        let folder = fm.temporaryDirectory.appending(path: "winecx-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func write(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    // What winecx/build.sh leaves behind, with `mark` standing in for one build of it.
    @discardableResult
    private func makeApp(in folder: URL, mark: String = "one", name: String = "WineCX") throws -> URL {
        let app = folder.appending(path: "\(name).app")
        let root = SupportPaths.crossOverRoot(inBundle: app)
        try write("loader \(mark)", to: root.appending(path: "lib/wine/x86_64-unix/wine"))
        try write("ntdll 64 \(mark)", to: root.appending(path: "lib/wine/x86_64-windows/ntdll.dll"))
        try write("ntdll 32 \(mark)", to: root.appending(path: "lib/wine/i386-windows/ntdll.dll"))
        func sha(_ path: String) throws -> String {
            try #require(Digest.sha256IfPresent(root.appending(path: path)))
        }
        let manifest = WineCX.Manifest(
            build: WineCX.id,
            loader: try sha("lib/wine/x86_64-unix/wine"),
            ntdll: [
                "x86_64-windows": try sha("lib/wine/x86_64-windows/ntdll.dll"),
                "i386-windows": try sha("lib/wine/i386-windows/ntdll.dll"),
            ]
        )
        let target = root.appending(path: WineCX.manifestPath)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(manifest).write(to: target)
        let plist = ["CFBundleShortVersionString": "26.3"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        return app
    }

    @Test("A build is supported, needs no license, and offers one Rosetta tool")
    func buildIsSupported() throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let install = CrossOverSource.inspect(bundle: try makeApp(in: folder))

        #expect(install.isUsable)
        #expect(install.isOpenSource)
        #expect(CrossOverLicense.check(crossOverRoot: install.crossOverRoot).licensed)
        guard case .supported(let build) = install.support else { return }
        #expect(build.id == WineCX.id)
        #expect(build.tools.map(\.flavor) == [.rosetta])
        #expect(build.displayVersion == SupportedRunners.displayVersion(forID: WineCX.id))
        #expect(CrossOverSource.scanFinds(install.bundle))
    }

    @Test("A tree that came out of CrossOver still needs a license", arguments: WineCX.proprietaryPaths)
    func proprietaryTreeIsRefused(path: String) throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let app = try makeApp(in: folder, name: "CrossOver")
        let root = SupportPaths.crossOverRoot(inBundle: app)
        try fm.createDirectory(at: root.appending(path: path), withIntermediateDirectories: true)

        #expect(WineCX.build(inRoot: root) == nil)
        #expect(!CrossOverSource.inspect(bundle: app).isUsable)
        #expect(!CrossOverLicense.check(crossOverRoot: root).licensed)
    }

    @Test("A loader or manifest that does not match is refused")
    func mismatchIsRefused() throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let root = SupportPaths.crossOverRoot(inBundle: try makeApp(in: folder))
        let loader = root.appending(path: "lib/wine/x86_64-unix/wine")

        try write("something else", to: loader)
        #expect(WineCX.build(inRoot: root) == nil)
        try write("loader one", to: loader)
        #expect(WineCX.build(inRoot: root) != nil)
        try write("{}", to: root.appending(path: WineCX.manifestPath))
        #expect(WineCX.build(inRoot: root) == nil)
        try fm.removeItem(at: root.appending(path: WineCX.manifestPath))
        #expect(WineCX.build(inRoot: root) == nil)
    }

    @Test("It is chosen ahead of CrossOver, and its tool is listed first")
    func isPreferred() throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let ours = CrossOverSource.inspect(bundle: try makeApp(in: folder))
        let theirs = CrossOverInstall(
            bundle: URL(filePath: "/Applications/CrossOver Preview.app"), releaseVersion: "20261211",
            support: .supported(SupportedRunners.all[0]))
        #expect([theirs, ours].sorted(by: CrossOverSource.preferred).first?.id == ours.id)

        guard case .supported(let build) = ours.support else { return }
        let tools = SupportedRunners.tools(for: [SupportedRunners.all[0], build])
        #expect(tools.map(\.name) == [WineCX.toolName] + SupportedRunners.all[0].tools.map(\.name))
    }

    @Test("Rebuilding it replaces the copy, and setting up the same build again does not")
    func rebuildReplacesTheCopy() throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let runners = folder.appending(path: "runners")
        let root = SupportPaths.clonedRoot(forBuild: WineCX.id, runners: runners)
        let kept = root.appending(path: "kept")

        let app = try makeApp(in: folder)
        let first = try RunnerInstaller.clone(from: CrossOverSource.inspect(bundle: app), runners: runners)
        #expect(RunnerStore.installedBuilds(in: runners) == [first])
        try write("", to: kept)
        _ = try RunnerInstaller.clone(from: CrossOverSource.inspect(bundle: app), runners: runners)
        #expect(fm.fileExists(atPath: kept.path(percentEncoded: false)))

        try makeApp(in: folder, mark: "two")
        let second = try RunnerInstaller.clone(from: CrossOverSource.inspect(bundle: app), runners: runners)
        #expect(first != second)
        #expect(RunnerStore.installedBuilds(in: runners) == [second])
        #expect(!fm.fileExists(atPath: kept.path(percentEncoded: false)))
    }

    @Test("A rebuild since the app last looked is still copied")
    func rebuildAfterInspectionIsCopied() throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let runners = folder.appending(path: "runners")
        let app = try makeApp(in: folder)
        let seen = CrossOverSource.inspect(bundle: app)
        _ = try RunnerInstaller.clone(from: seen, runners: runners)

        try makeApp(in: folder, mark: "two")
        let copied = try RunnerInstaller.clone(from: seen, replacingExisting: true, runners: runners)
        #expect(copied == WineCX.build(inRoot: seen.crossOverRoot))
        #expect(RunnerStore.installedBuilds(in: runners) == [copied])
    }

    @Test("A copy whose loader changed reads as damaged")
    func changedCopyIsDamaged() throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let runners = folder.appending(path: "runners")
        _ = try RunnerInstaller.clone(from: CrossOverSource.inspect(bundle: try makeApp(in: folder)), runners: runners)
        #expect(RunnerStore.damagedClones(in: runners).isEmpty)

        let root = SupportPaths.clonedRoot(forBuild: WineCX.id, runners: runners)
        try write("changed", to: root.appending(path: "lib/wine/x86_64-unix/wine"))
        #expect(RunnerStore.damagedClones(in: runners) == [WineCX.id])
        #expect(RunnerStore.installedBuilds(in: runners).isEmpty)
        #expect(RunnerStore.orphanedClones(in: runners).isEmpty)
    }

    @Test("Its ntdll is staged as built, and one that changed is not")
    func stagesNtdllAsBuilt() throws {
        let folder = try scratch()
        defer { try? fm.removeItem(at: folder) }
        let bridge = folder.appending(path: "bridge")
        let root = SupportPaths.crossOverRoot(inBundle: try makeApp(in: folder))
        let build = try #require(WineCX.build(inRoot: root))

        #expect(try Set(NtdllPatcher.stage(build: build, runnerRoot: root, bridge: bridge)) == [.x86_64Windows, .i386Windows])
        #expect(try NtdllPatcher.stage(build: build, runnerRoot: root, bridge: bridge).isEmpty)
        for (arch, hash) in build.patchedNtdll {
            #expect(Digest.sha256IfPresent(NtdllPatcher.stagedCopy(of: arch, build: build.id, in: bridge)) == hash)
        }

        try write("changed", to: root.appending(path: "lib/wine/i386-windows/ntdll.dll"))
        #expect(throws: StepFailure.self) {
            try NtdllPatcher.stage(build: build, runnerRoot: root, bridge: bridge)
        }
    }
}
