# Third-party notices and dependency inventory

| Material | Origin and license | Use |
| --- | --- | --- |
| Engine revision 1 public schemas and conformance fixtures | Resut Engine `6d1c2ea` schemas and model CLI responses, with `b25f8f7` event replays and `bb9fe9f` fixture examples, MIT. Its copyright and full license text match [LICENSE](LICENSE). [File inventory and hashes](tests/fixtures/engine/v1/SOURCE.md). | The 21 schemas are bundled with Studio’s core. Tests use 21 labelled fixture files and two sanitized event replays. |
| Swift, Foundation, AppKit, SwiftUI, CryptoKit, Darwin and other system libraries | Apple SDK and macOS system components, subject to their own terms. | Build and runtime platform. XCTest and XCUIAutomation are test-only. |
| Resut Engine and model files | User-supplied Engine and model assets, each under its own terms. [Engine license and model inventory](https://github.com/brampf/resut-engine/blob/6d1c2ea/README.md#license). | The app runs the CLI as a separate process. This tree bundles no Engine executable, model weights, tensor runtime, Swift packages or Git submodules. |
| Checkout action | [actions/checkout](https://github.com/actions/checkout/blob/d23441a48e516b6c34aea4fa41551a30e30af803/LICENSE), MIT, pinned in CI. | Hosted CI only. |
| Validation screenshots and mock PNG | Studio validation captures and generated outputs in `docs/validation/`, and an inline 1×1 PNG test fixture in `macOS/MockCLI/main.swift`. | Documentation and tests. The app has no bundled icon or image assets. |

The historical signed-release fixtures and screenshot provenance are covered
in the [qualification record](docs/validation/S6-qualification.md#source-and-history-audit).
