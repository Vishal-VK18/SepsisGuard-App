# Desktop integration, version 1

Use authenticated Firebase subscriptions for authorized remote staff. See FIREBASE_SETUP.md for paths and permissions. For local sharing, the patient chooses Connections → Desktop. The following proposed network protocol is independent of cloud availability.

## Local pairing

The QR object must have v=1, type=sg-pair, host, integer port and code. A manual entry accepts the same host, port and pairing secret. Generate a unique high-entropy pairing secret with at least 128 bits of randomness encoded as 22–128 base64url characters without padding. The QR only fills fields. Confirm the address with the patient. Hosts must resolve to a private IPv4 address. No public or loopback targets, userinfo, paths or proxies. Connect to wss://HOST:PORT/sg/v1. The certificate chain must be trusted by the phone and match HOST. Never disable certificate checks.

1. Phone sends JSON with v=1, type=hello, nonce=P (fresh UUID).
2. Desktop sends v=1, type=proof, nonce=D (fresh UUID), mac=standard Base64 of HMAC-SHA256 over the UTF-8 text desktop/P/D. Substitute nonce values, keeping slashes. The key is the UTF-8 text of code.
3. Phone verifies proof before saving the endpoint and secret in secure storage. It sends v=1, type=proof and mac calculated for phone/P/D. Verify before accepting records. Limit inbound control messages to 1024 bytes. Pairing timeout is ten seconds.
4. The patient must independently enable sharing. New records are queued for the paired endpoint even if disconnected. Each v=1, type=record contains record with id, patient UID, device serial, session UUID, received and saved times, original available fields, optional event and delivery metadata. See BLE_PROTOCOL.md. A change of session denotes a new stream. Technical interruption and monitoring-end records carry technical. Treat disconnected as unknown after timeout. The transport uses WebSocket Ping/Pong every 20 seconds.
5. Persist by patient and record.id atomically. Return v=1, type=ack, id=record.id only after persistence, including on duplicate replay. The phone marks exactly one matching outstanding record with local ACK time. A 15-second timeout disconnects without clearing the row. Reconnect to replay. Turning off sharing pauses delivery. Forget is blocked while undelivered records remain so they cannot be sent to another desktop.

This protocol does not supply a hospital management interface. An operator must provision the receiving service, DNS or local IP, trusted certificate, private key, secret, endpoint access control and retention policy. Use only isolated fictional data during receiver testing.

## Development receiver

For isolated fixtures only, set SG_PAIR_CODE in the development environment to the same provisioned secret. Run `dart run tool/receiver.dart PRIVATE_IPV4 PORT CERT_CHAIN_PEM PRIVATE_KEY_PEM ISOLATED_DIRECTORY`. Use a chain trusted on the phone with a subject alternative name for the paired hostname or IP. Keep keys and data outside the repository. The receiver handles one connection at a time, authenticates both ends and stores encrypted boxes before acknowledging. It closes after 90 seconds without an application message. Use the reconnect control to resume. This is a test harness, with no management interface.
