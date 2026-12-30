import Foundation
import Network

/// Sends one command to QEMU's control socket (QMP) on 127.0.0.1.
enum QMPClient {
    enum Command: String {
        /// Presses the virtual power button, so Android can shut down by itself.
        case powerButton = "system_powerdown"
        /// Stops the device at once, like pulling the plug.
        case quit = "quit"
        case reset = "system_reset"
    }

    static func send(_ command: Command, port: UInt16 = EnginePorts.qmp) {
        let queue = DispatchQueue(label: "app.droidos.qmp")
        let conn = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        conn.stateUpdateHandler = { state in
            if case .ready = state {
                let payload = "{\"execute\":\"qmp_capabilities\"}\r\n{\"execute\":\"\(command.rawValue)\"}\r\n"
                // Read the greeting first, then send both commands.
                conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { _, _, _, _ in
                    conn.send(content: Data(payload.utf8), completion: .contentProcessed { _ in
                        queue.asyncAfter(deadline: .now() + 2) { conn.cancel() }
                    })
                }
            }
        }
        conn.start(queue: queue)
    }
}
