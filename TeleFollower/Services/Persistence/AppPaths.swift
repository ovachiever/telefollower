import Foundation

enum AppPaths {
    static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let url = base.appendingPathComponent("TeleFollower", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var cacheDirectory: URL {
        let url = applicationSupport.appendingPathComponent("PreprocessCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var libraryFile: URL {
        applicationSupport.appendingPathComponent("ScriptLibrary.json")
    }

    static var settingsFile: URL {
        applicationSupport.appendingPathComponent("Settings.json")
    }

    static var credentialsFile: URL {
        applicationSupport.appendingPathComponent("Credentials.json")
    }
}
