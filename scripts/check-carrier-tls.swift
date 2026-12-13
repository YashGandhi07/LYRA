#!/usr/bin/env swift
// Handshake-only check of a SIP carrier's TLS with the same Network.framework settings LYRA uses: system
// certificate trust for the host name, TLS 1.2 minimum. Sends nothing after the handshake; needs no account.
// Usage: swift scripts/check-carrier-tls.swift toronto1.voip.ms
import Foundation
import Network
let host = CommandLine.arguments[1]
let tls = NWProtocolTLS.Options()
sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
let c = NWConnection(host: .init(host), port: 5061, using: NWParameters(tls: tls, tcp: .init()))
let done = DispatchSemaphore(value: 0)
c.stateUpdateHandler = { s in
    switch s {
    case .ready:
        if let m = c.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata {
            let suite = sec_protocol_metadata_get_negotiated_tls_ciphersuite(m.securityProtocolMetadata)
            let v = sec_protocol_metadata_get_negotiated_tls_protocol_version(m.securityProtocolMetadata)
            print("certificate trusted; suite 0x" + String(suite.rawValue, radix: 16), v.rawValue == 0x0304 ? "TLS 1.3" : "TLS 1.2")
        }
        c.cancel(); done.signal()
    case .failed(let e), .waiting(let e): print("failed:", e); c.cancel(); done.signal()
    default: break
    }
}
c.start(queue: .global())
_ = done.wait(timeout: .now() + 15)
