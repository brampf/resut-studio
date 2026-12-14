# Untrusted Engine release fixtures

Every archive here is a small synthetic gzip-compressed tar containing text.
The `untrusted-*.pem` files are intentionally public Ed25519 private keys.
Never provision their public keys as release trust anchors. The relabeled pin
fixture tests whether production mode refuses a public fixture key regardless
of the purpose label on the pin.

`cases.json` gives the expected reference verifier result and the expected
OpenSSL signature check separately. A null OpenSSL result denotes a missing
signature. Authentic but incompatible manifests pass the signature check.
The independent verifier then applies policy, size and digest checks.
`now_unix` pins the test clock. For the Rust cases the host is macOS 27.0.0
on arm64. The OpenSSL and CLI checks run together with
`tools/release/check-openssl` on macOS 27 arm64. See the [README](../../../README.md#verify-the-signature-with-openssl).
