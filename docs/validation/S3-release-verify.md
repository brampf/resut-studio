# S3 Engine release verification

2026-12-15. Xcode 27.2 (27B52), native macOS arm64, offline CPU tier.
Engine inputs are pinned at `9cebce0`. The app and test targets use the
same Studio checkout and build products.

| Tier | Result |
| --- | --- |
| Release contract | All 26 signed cases matched their labelled outcomes, including the independent signature expectations. All six release schema rows matched their labels. |
| CPU unit and mock CLI | Direct XCTest ran the complete 38-test bundle. 37 passed and the opt-in GPU journey skipped. Discovery used authored recorded responses, including pagination and hostile asset URL fields. |
| Build | Debug app and test bundle compiled. Release app built successfully and contains both release schemas. The app bundle excludes the test cases and fixture PEM files. |
| Provenance | All 81 SHA-256 entries in the Engine source record matched, including the 45 added S3 files. |

Run the full suite using the [README test command](../../README.md#build-and-test).
In this sandbox, Xcode's nested subprocess sandbox blocked macro loading.
The following invocation uses Xcode's in-process macro loader. Compilation
succeeded, then `xcodebuild test` exited 65 because its test runner could
not connect to `com.apple.testmanagerd.control`. The direct XCTest invocation
ran the same complete test bundle. No project build setting or system
configuration was changed for this workaround.

```sh
mkdir -p build/tmp
export TMPDIR="$PWD/build/tmp"
studio_xcode="$(xcode-select -p)"
studio_sdk_plugins="$studio_xcode/Platforms/MacOSX.platform/Developer/usr/lib/swift/host"
studio_toolchain_plugins="$studio_xcode/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host"
studio_flags="\$(inherited) -Xfrontend -in-process-plugin-server-path -Xfrontend $studio_sdk_plugins/libSwiftInProcPluginServer.dylib -Xfrontend -plugin-path -Xfrontend $studio_sdk_plugins/plugins -Xfrontend -plugin-path -Xfrontend $studio_toolchain_plugins/plugins"

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  "OTHER_SWIFT_FLAGS=$studio_flags" test

xcrun xctest 'build/DerivedData/Build/Products/Debug/ResutStudioCoreTests.xctest'

xcodebuild -project 'macOS/Resut Studio.xcodeproj' -scheme 'Resut Studio' \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  "OTHER_SWIFT_FLAGS=$studio_flags" -configuration Release build

(
  cd tests/fixtures/engine/v1
  awk '/^`{3}text$/ { block=1; next } /^`{3}$/ { block=0 } block { print }' SOURCE.md |
    shasum -c
)
```

The independent review still needs the ordinary `xcodebuild test` runner
on the candidate. Production trust and live delivery are G10 work.
Installation, extraction, activation and the in-app installer experience
are S4 work.
