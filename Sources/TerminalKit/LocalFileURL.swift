import Foundation

public enum LocalFileURL {
    public static func path(_ url: URL) -> String? {
        guard url.isFileURL,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.user == nil, components.password == nil, components.port == nil,
            components.query == nil, components.fragment == nil,
            ["", "localhost"].contains(components.host?.lowercased() ?? ""),
            url.path.hasPrefix("/"),
            !url.path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else {
            return nil
        }
        return url.path
    }
}
