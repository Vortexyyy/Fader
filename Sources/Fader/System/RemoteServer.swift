import AppKit
import CoreImage.CIFilterBuiltins
import Foundation
import Network

/// Lightweight local Wi-Fi HTTP server so you can control Fader from your iPhone on the same network.
@MainActor
final class RemoteServer {
    private var listener: NWListener?
    private weak var engine: AudioEngine?
    let port: UInt16 = 47821
    private(set) var isRunning = false

    var localURLString: String {
        "http://\(Self.localIPAddress() ?? "localhost"):\(port)"
    }

    func start(engine: AudioEngine) {
        guard !isRunning else { return }
        self.engine = engine
        do {
            let params = NWParameters.tcp
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection: connection)
            }
            listener.start(queue: .global(qos: .utility))
            self.listener = listener
            self.isRunning = true
        } catch {
            self.isRunning = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    private nonisolated func handle(connection: NWConnection) {
        connection.start(queue: .global(qos: .utility))
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let data, let request = String(data: data, encoding: .utf8),
                  let firstLine = request.components(separatedBy: "\r\n").first else {
                connection.cancel()
                return
            }
            let parts = firstLine.components(separatedBy: " ")
            let path = parts.count >= 2 ? parts[1] : "/"

            Task { @MainActor in
                let response = self?.route(path: path) ?? Self.httpResponse(body: "Not Found", contentType: "text/plain", status: "404 Not Found")
                connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
    }

    private func route(path: String) -> String {
        guard let engine else {
            return Self.httpResponse(body: "{}", contentType: "application/json")
        }

        if path == "/api/state" {
            let appsJSON = engine.apps.map { app in
                "{\"id\":\"\(Self.escape(app.id))\",\"name\":\"\(Self.escape(app.name))\",\"volume\":\(Int(round(app.volume * 100))),\"muted\":\(app.isMuted)}"
            }.joined(separator: ",")
            let json = "{\"master\":\(Int(round(engine.masterVolume * 100))),\"apps\":[\(appsJSON)]}"
            return Self.httpResponse(body: json, contentType: "application/json")
        }

        if path.hasPrefix("/api/master?vol="),
           let valStr = path.components(separatedBy: "=").last,
           let pct = Float(valStr) {
            engine.setMasterVolume(pct / 100.0)
            return Self.httpResponse(body: "{\"ok\":true}", contentType: "application/json")
        }

        if path.hasPrefix("/api/app?"),
           let comps = URLComponents(string: "http://localhost" + path) {
            let q = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            if let id = q["id"], let volStr = q["vol"], let pct = Float(volStr) {
                engine.setVolume(for: id, volume: pct / 100.0)
            } else if let id = q["id"], q["mute"] == "1" {
                engine.toggleMute(for: id)
            }
            return Self.httpResponse(body: "{\"ok\":true}", contentType: "application/json")
        }

        if path == "/api/playpause", let np = engine.nowPlaying {
            NowPlayingBridge.togglePlayPause(appName: np.appName)
            return Self.httpResponse(body: "{\"ok\":true}", contentType: "application/json")
        }

        if path == "/api/next", let np = engine.nowPlaying {
            NowPlayingBridge.nextTrack(appName: np.appName)
            return Self.httpResponse(body: "{\"ok\":true}", contentType: "application/json")
        }

        return Self.httpResponse(body: Self.mobileHTML, contentType: "text/html; charset=utf-8")
    }

    static func generateQRCode(from string: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 6, y: 6))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: 140, height: 140))
    }

    private static func escape(_ str: String) -> String {
        str.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func httpResponse(body: String, contentType: String, status: String = "200 OK") -> String {
        "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
    }

    private static func localIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            let addr = ptr.pointee.ifa_addr.pointee
            if (flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK)) == (IFF_UP | IFF_RUNNING),
               addr.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(ptr.pointee.ifa_addr, socklen_t(addr.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let bytes = hostname.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                    address = String(decoding: bytes, as: UTF8.self)
                    break
                }
            }
        }
        return address
    }

    private static let mobileHTML = """
    <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Fader Remote</title><style>
    body{font-family:-apple-system,sans-serif;background:#0d0d10;color:#fff;margin:0;padding:20px}
    h2{font-size:18px;margin:0 0 14px;display:flex;justify-content:space-between;align-items:center}
    .card{background:#18181f;border:1px solid #2a2a36;border-radius:14px;padding:14px;margin-bottom:12px}
    .row{display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;font-size:14px;font-weight:600}
    input[type=range]{width:100%;accent-color:#0a84ff;height:28px}
    button{background:#262632;color:#fff;border:0;border-radius:8px;padding:6px 10px;font-size:12px}
    </style></head><body><h2>Fader Remote</h2><div id="root">Loading...</div><script>
    async function load(){
      const r=await fetch('/api/state');const d=await r.json();
      let h=`<div class="card"><div class="row"><span>Master</span><span>${d.master}%</span></div>
      <input type="range" min="0" max="100" value="${d.master}" oninput="fetch('/api/master?vol='+this.value)"></div>`;
      for(const a of d.apps){
        h+=`<div class="card"><div class="row"><span>${a.name}</span><button onclick="fetch('/api/app?id='+encodeURIComponent('${a.id}')+'&mute=1').then(load)">${a.muted?'Unmute':'Mute'}</button></div>
        <input type="range" min="0" max="150" value="${a.volume}" oninput="fetch('/api/app?id='+encodeURIComponent('${a.id}')+'&vol='+this.value)"></div>`;
      }
      document.getElementById('root').innerHTML=h;
    }
    load();setInterval(load,2500);
    </script></body></html>
    """
}
