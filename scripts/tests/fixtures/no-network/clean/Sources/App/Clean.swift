import Foundation

// Prose such as "connect a socket to the shell" is not a networking call.
/// Opens a local file URL; URL and FileManager are not networking APIs.
func readLocalFile(_ url: URL) throws -> Data {
    try Data(contentsOf: url)
}

func disconnectObserver() {}
