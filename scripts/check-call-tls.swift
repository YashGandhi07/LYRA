// Checks the call transport's TLS settings on this Mac over loopback, without the app or a network:
//   1. the right pairing key connects and negotiates TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256 (0xCCAC)
//   2. a wrong key is refused during the handshake
//   3. a client offering only plain PSK (no forward secrecy) is dropped before any data is exchanged
// Mirrors CallTLS in LYRA/Calls/CallLink.swift. Run: swift scripts/check-call-tls.swift
import CryptoKit
import Foundation
import Network

func parameters(_ secret: String, suite: UInt16) -> NWParameters {
    let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(secret.utf8)),
                                     salt: Data("LYRA call pairing v1".utf8), info: Data("tls-psk".utf8), outputByteCount: 32)
    let tls = NWProtocolTLS.Options()
    let k = key.withUnsafeBytes { DispatchData(bytes: $0) }
    let id = Data("lyra-check".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
    sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, k as __DispatchData, id as __DispatchData)
    sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions, tls_ciphersuite_t(rawValue: suite)!)
    sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
    let tcp = NWProtocolTCP.Options(); tcp.connectionTimeout = 3
    return NWParameters(tls: tls, tcp: tcp)
}

let queue = DispatchQueue(label: "check")
let listener = try! NWListener(using: parameters("PAIRED", suite: 0xCCAC), on: .any)
func negotiatedSuite(_ c: NWConnection) -> UInt16 {
    (c.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata)
        .map { sec_protocol_metadata_get_negotiated_tls_ciphersuite($0.securityProtocolMetadata).rawValue } ?? 0
}
// Like LYRA's CallLink: after the handshake, anything but the forward-secret suite is dropped before data flows.
listener.newConnectionHandler = { c in
    c.stateUpdateHandler = { s in
        guard case .ready = s else { return }
        guard negotiatedSuite(c) == 0xCCAC else { c.cancel(); return }
        c.receive(minimumIncompleteLength: 1, maximumLength: 64) { d, _, _, _ in if let d { c.send(content: d, completion: .idempotent) } }
    }
    c.start(queue: queue)
}
let up = DispatchSemaphore(value: 0)
listener.stateUpdateHandler = { if case .ready = $0 { up.signal() } }
listener.start(queue: queue)
up.wait()

func attempt(_ secret: String, suite: UInt16) -> (ok: Bool, detail: String) {
    let done = DispatchSemaphore(value: 0)
    var result = (false, "timed out")
    let c = NWConnection(host: "127.0.0.1", port: listener.port!, using: parameters(secret, suite: suite))
    c.stateUpdateHandler = { s in
        switch s {
        case .ready:
            let negotiated = negotiatedSuite(c)
            c.send(content: Data("ping".utf8), completion: .idempotent)
            c.receive(minimumIncompleteLength: 1, maximumLength: 64) { d, _, _, _ in
                let echoed = d == Data("ping".utf8)
                result = (echoed, String(format: "handshake suite 0x%04X, %@", negotiated, echoed ? "data exchanged" : "dropped before any data"))
                done.signal()
            }
        case .failed(let e), .waiting(let e): result = (false, "refused: \(e)"); done.signal()
        default: break
        }
    }
    c.start(queue: queue)
    _ = done.wait(timeout: .now() + 5)
    c.cancel()
    return result
}

var passed = true
func check(_ name: String, _ r: (ok: Bool, detail: String), expectConnect: Bool) {
    let good = r.ok == expectConnect
    passed = passed && good
    print("\(good ? "PASS" : "FAIL")  \(name): \(r.detail)")
}
check("paired key", attempt("PAIRED", suite: 0xCCAC), expectConnect: true)
check("wrong key", attempt("STRANGER", suite: 0xCCAC), expectConnect: false)
check("plain PSK downgrade", attempt("PAIRED", suite: 0x00A8), expectConnect: false)
exit(passed ? 0 : 1)
