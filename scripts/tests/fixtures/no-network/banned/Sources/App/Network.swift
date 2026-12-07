import Foundation
@preconcurrency import WebKit
import Network

let session = URLSession.shared
let request = URLRequest(url: URL(string: "https://example.com")!)
let legacy = NSURLConnection.self
let connection = NWConnection(host: "example.com", port: 443, using: .tcp)
let listener = try? NWListener(using: .tcp)
let cfSocket: CFSocket? = nil
let cfStream = CFStreamCreatePairWithSocketToHost
let cfNetwork = "CFNetwork"
let descriptor = socket(AF_INET, SOCK_STREAM, 0)
let result = connect (descriptor, nil, 0)
let lookup = getaddrinfo(nil, nil, nil, nil)
