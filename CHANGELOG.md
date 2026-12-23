## [5.1.0] - 2026-12-23

### Added
- Exported `SignatureKeyPair` from `package:oqs/oqs.dart` (matching `KEMKeyPair` and `KEMEncapsulationResult`).
- Exposed `LibOQS.expectedLibOQSVersionPrefix`, `LibOQS.isInitialized`, and `LibOQS.cleanupThread()` on the public `LibOQS` facade.
- Added `.github/workflows/ci.yml` running format checks, `dart analyze`, `dart pub publish --dry-run`, pure-Dart security guard tests, and SHA-256-verified `liboqs 0.17.0` native tests.
- Expanded test coverage in `test/liboqs_test.dart`, `test/safety_validation_test.dart`, and `test/security_guards_test.dart` (version prefix check, `dispose()` idempotency, oversized signature fast-fail, `algorithmName` propagation, `strictMode` with `customPaths`/`releaseArchiveRoot`, `toHexStrings()`, and `secureNativeCompare()` edge cases).

### Security
- `LibOQS.init()` now fails closed (throws `LibOQSException`) when `LibOQSLoader.strictMode` is `true` and the loaded native `liboqs` version does not match `0.17.x` (`expectedLibOQSVersionPrefix`), instead of only logging a warning to `stderr`.
- Static algorithm discovery methods (`KEM.getSupportedKemAlgorithms()`, `KEM.isSupported()`, `Signature.getSupportedSignatureAlgorithms()`, `Signature.isSupported()`) now invoke `LibOQSBase.init()` so runtime initialization and version checks always run before native calls.
- Updated `.github/workflows/release.yml` to pass step outputs through `env:` instead of inline `${{ ... }}` interpolation in `run:`.

### Fixed
- `LibOQSBase.lib` now delegates to `LibOQSLoader.loadLibrary()` while not initialized (before `LibOQS.init()` or after `LibOQS.cleanup()`), so `LibOQSLoader.clearCache()` and reassigning `LibOQSLoader.customPaths` properly reset cached handles and bindings.
- Replaced isolate-keyed `_threadInitialized` map (`Isolate.current.hashCode`) with isolate-local `_currentThreadInitialized` boolean and corrected concurrency/lifecycle documentation on `LibOQSBase`.
- Preserved original `LibOQSException` instances and stack traces in `LibOQSBase.init()`, `LibOQSBase.getVersion()`, and `LibOQSUtils`, and attached `algorithmName` to `LibOQSException` instances thrown by `KEM` and `Signature` operations.
- Isolated `default non-strict mode preserves fallback strategy chain` in `test/security_guards_test.dart` inside a temporary empty directory so local `bin/` libraries do not cause false failures.
- Routed internal cleanup/free warnings in `LibOQSBase` and `LibOQSUtils` to `stderr` instead of `stdout`.
- Replaced `return;`/`continue;` silent passes with `markTestSkipped()` in `test/kem_deterministic_test.dart` and `test/safety_validation_test.dart`.

### Changed
- Optimized `toHexStrings()` on `KEMKeyPair`, `KEMEncapsulationResult`, and `SignatureKeyPair` using a lookup table and a temporary byte buffer wiped in `finally` instead of per-byte `String` allocations.
- Removed redundant zero-fill after `calloc` in `LibOQSUtils.allocateBytes()` and replaced the Dart chunked copy loop in `LibOQSUtils.pointerToUint8List()` with `setAll`.
- Cleaned up duplicate `dart:ffi` imports in `kem.dart` and `signature.dart`, reused `printSupported*` from `getSupported*`, deduplicated test helper functions from `test/test_setup.dart`, and converted Javadoc comments in `random.dart` to Dart doc style.
- Documented `LibOQSLoader.strictMode = true` as recommended for production (planned default in `6.0.0`), `KEM.create()`'s planned non-nullable `KEM` return type in `6.0.0`, `LibraryPaths` Linux ABI fallback behavior, and iOS `DynamicLibrary.process()` behavior.
- Fixed `README.md` typo (unclosed parenthesis), replaced `LibOQSBase.init()` reference with `LibOQS.init()`, removed duplicate entries in `.pubignore`, updated `example/oqs_example.dart` (`linuxX64:` and deterministic bit-flip corruption), and added `main()` to `example/random_generation_example.dart`.

## [5.0.0] - 2026-12-11

### Breaking
- Aligned with `liboqs 0.17.0`. Native binaries must be upgraded to `0.17.x` to match (`LibOQSBase.expectedLibOQSVersionPrefix` updated from `'0.16.'` to `'0.17.'`).
- **Classic McEliece disabled by default & deprecated upstream:** `OQS_ENABLE_KEM_CLASSIC_MCELIECE` now defaults to `OFF` in `liboqs 0.17.0` (and is scheduled for removal in `0.18.0`).
- **MQOM v2 replaced by MQOM v3:** `mqom2_*` identifiers are removed and replaced by incompatible NIST round 3 `mqom3_*` parameter sets.
- **UOV, MAYO, and SNOVA updated to NIST round 3:** SNOVA identifiers changed (e.g. `SNOVA_I_K`, `SNOVA_III_K`, `SNOVA_V_K`), and keys/signatures from `0.16.0` for UOV (`OV-Ip`, `OV-III`, `OV-V`; `OV-Is` is unchanged), MAYO, and SNOVA are not interoperable.
- **libjade Kyber implementations removed upstream:** `Kyber512` and `Kyber768` remain available via `pq-crystals` with unchanged outputs.

### Changed
- Regenerated `lib/src/bindings/liboqs_bindings.dart` against `liboqs 0.17.0` headers (adding `ML-DSA-*-extmu`, `SQIsign`, `SDitH3`, `QRUOV`, `FAEST`, `mqom3_*`, updated `SNOVA_*`, `OQS_AES192_*` ops, and `const` updates to `OQS_SIG_STFL_SECRET_KEY_lock`/`unlock`).
- Updated `LibOQSBase.expectedLibOQSVersionPrefix` to `'0.17.'`, `OQSCPUExtension` documentation, and `README.md`.

### Added
- Capability-based tests in `test/safety_validation_test.dart` covering `ML-DSA-*-extmu` External-μ signing/verification and NIST round 3 signature families (`SQIsign`, `SDitH3`, `QRUOV`, `FAEST`, `mqom3`, `SNOVA`) when enabled.

## [4.4.0] - 2026-12-03

### Added
- `Signature.isSufCmaSecure` getter exposing `OQS_SIG.suf_cma` (strong unforgeability under chosen message attacks).
- Deterministic KEM encapsulation support via `KEM.encapsSeedLength`, `KEM.supportsDeterministicEncapsulation`, and `KEM.encapsulateDerand(Uint8List publicKey, Uint8List seed)` wrapping `OQS_KEM_encaps_derand` with secure cleansing of native seed and shared-secret buffers.
- Runtime CPU hardware acceleration diagnostics via the `OQSCPUExtension` enum (exported from `package:oqs/oqs.dart`), `LibOQS.hasCPUExtension(OQSCPUExtension)`, and `LibOQS.getSupportedCPUExtensions()` wrapping `OQS_CPU_has_extension`.
- Unit tests covering deterministic KEM encapsulation, `isSufCmaSecure`, and CPU extension diagnostics in `test/kem_deterministic_test.dart`, `test/liboqs_test.dart`, and `test/security_guards_test.dart`.

## [4.3.0] - 2026-11-24

### Added
- Opt-in fail-closed library loading via `LibOQSLoader.strictMode` and the optional `strict` parameter on `LibOQSLoader.loadLibrary()`. When enabled, explicitly configured paths fail closed instead of falling back to `LIBOQS_PATH` or CWD-relative directories, and unconfigured loads only check OS system locations.
- Non-fatal runtime version check in `LibOQSBase.init()` that writes a warning to `stderr` when the loaded native `liboqs` version does not match the `0.16.x` series.
- Pure-Dart security guard unit tests in `test/security_guards_test.dart`.

### Security
- `OQSRandom.generateBytes()` now cleanses its native entropy buffer with `LibOQSUtils.freeSecure()` instead of `LibOQSUtils.freePointer()`.
- `Signature.sign()` now validates `0 <= actualLength <= maxSignatureLength` before copying native signature bytes to Dart memory.
- `Signature.verify()` now fast-returns `false` when `signature.length > maxSignatureLength` prior to native allocation.
- `LibOQSUtils.freeSecure()` now rejects negative `length` values with `ArgumentError` (while still freeing non-null pointers) and skips cleansing when `length == 0`.
- `OQSRandom.switchAlgorithm()` now validates algorithm names via `LibOQSUtils.validateAlgorithmName()`.

### Fixed
- `OQSRandom.generateInt()` now rejects signed 64-bit integer wraparound (`max - min <= 0`) and accurately reports the `< 2^56` range limit.
- `KEM.algorithmVersion` and `Signature.algorithmVersion` now guard against `nullptr` before reading native strings.

### Changed
- Updated examples (`oqs_example.dart`, `key_encapsulation_example.dart`, `deterministic_key_generation_example.dart`) to use constant-time `LibOQS.secureCompare()`.
- Documented Dart `String` immutability security caveats on `toStrings()` and `toHexStrings()` for key pairs and encapsulation results.

## [4.2.0] - 2026-10-24

### Added
- Context-aware signatures: `Signature.sign` and `Signature.verify` now accept an optional `context` parameter (`Uint8List?`) delegating to `OQS_SIG_sign_with_ctx_str` and `OQS_SIG_verify_with_ctx_str` for domain separation (e.g. ML-DSA, SLH-DSA).
- Added `Signature.supportsContextString` getter.
- Constant-time comparison: added `LibOQS.secureCompare` and `LibOQSUtils.secureCompare` (in-Dart constant-time byte comparison) and `LibOQSUtils.secureNativeCompare` (`OQS_MEM_secure_bcmp` binding) to prevent timing side-channels when checking secrets.
- Exported `LibOQSUtils` from `package:oqs/oqs.dart`.

### Changed
- Replaced `uname` subprocess calls and string heuristics in `LibraryPaths` and `BinaryReleaseStrategy` with `dart:ffi`'s `Abi.current()`, improving reliability in minimal containers and sandboxed environments.

## [4.1.1] - 2026-09-12

### Fixed
- `Signature.sign`/`verify` now accept zero-length messages (and empty
  signatures return `false` instead of throwing). liboqs has always supported
  empty messages; the Dart wrapper was incorrectly rejecting them in
  `LibOQSUtils.uint8ListToPointer`.
- `OQSRandom.generateInt` no longer hangs forever for ranges ≥ 2^63
  (`1 << 64` wraps to 0 in Dart, making the rejection cap 0). Such ranges
  now throw `ArgumentError`. Normal ranges are unaffected.

### Changed
- readme update
- Removed unused internal `SafeSignature` class (never exported or referenced).
- `LibraryPaths.fromReleaseArchive` no longer spawns `uname` on non-macOS
  platforms.

## [4.1.0] - 2026-08-08

### Added
- `LibraryPaths.fromReleaseArchive()` and `ReleaseArchiveStrategy` for
  loading from a liboqs-binaries v2.0.0+ combined archive (per-platform,
  per-architecture subfolders: `linux/x86_64/`, `android/<abi>/`, etc.).
- `releaseArchiveRoot` parameter on `LibOQSLoader.loadLibrary()`.

### Deprecated
- `LibraryPaths.fromBinaryRoot()`, `BinaryReleaseStrategy`, and the
  `binaryRoot` parameter on `loadLibrary()`. These assumed a combined
  archive layout that liboqs-binaries never actually produced. No behavior
  change — use `fromReleaseArchive()` / `releaseArchiveRoot` instead.
## 4.0.0

### Breaking
- Aligned with `liboqs 0.16.0`. Native binaries must be upgraded to `0.16.x`
  to match.
- **FrodoKEM naming change**: `FrodoKEM-640-AES`, `FrodoKEM-976-AES`,
  `FrodoKEM-1344-AES` (and `-SHAKE` variants) now refer to the new **salted**
  FrodoKEM, suitable for keypairs reused across many encapsulations. The
  previous ephemeral (one-shot) behavior is now under `eFrodoKEM-640-AES`,
  `eFrodoKEM-976-AES`, `eFrodoKEM-1344-AES`, etc. Code that hardcoded the old
  names will keep running but silently get different security properties —
  check which variant your usage actually needs.
- **SPHINCS+ removed upstream.** `getSupportedSignatureAlgorithms()` will no
  longer list it; `Signature.create()`/`isSupported()` will report it
  unavailable. Migrate to ML-DSA or Falcon.

### Changed
- Regenerated `liboqs_bindings.dart` against `liboqs 0.16.0` headers.
- Bumped `ffi` to `^2.2.0`.
- Updated README

### Notes
- No changes to the Dart-facing API surface (`KEM`, `Signature`, `OQSRandom`,
  `LibOQSLoader`) — algorithm and struct handling remain runtime-discovered,
  so existing calling code is unaffected apart from the FrodoKEM/SPHINCS+
  algorithm-name changes above.

## 3.3.1

### Security
- Applied public algorithm-name validation consistently in `KEM.create()`, `KEM.isSupported()`, `Signature.create()`, and `Signature.isSupported()`.

## 3.3.0

### Added
- `LibOQSUtils.freeSecure()` for cryptographic memory cleansing using `OQS_MEM_cleanse`.
- Added `dispose()` methods to `KEMKeyPair`, `SignatureKeyPair`, and `KEMEncapsulationResult` for best-effort clearing of secret data in the Dart heap.
- New `Heap Hygiene` test suite in `safety_validation_test.dart`.

### Fixed
- Fixed critical security issue: Private keys and shared secrets are now securely zeroed in native memory before being freed.
- Fixed potential memory leaks by using `try-finally` blocks for all native pointer allocations.
- Optimized `LibOQSUtils.pointerToUint8List()` by using `setRange()` instead of `sublist()`, reducing redundant memory copies.
- Fixed type errors and improved null-safety in `Signature` and `KEM` implementations.
- Fixed logic error in `deterministic_key_generation_example.dart` where public keys were printed as a tuple instead of being compared.

### Changed
- Updated all examples to demonstrate secure resource management and `try-finally` patterns.

### Security
- Integrated recommendation to use `OQS_MEM_cleanse` for bypassing compiler optimizations when clearing sensitive material.
- Enforced heap symmetry for native memory operations to prevent potential heap corruption on Windows.

## 3.2.1

### Changed
- Enabled `package:lints/recommended.yaml` in `analysis_options.yaml`.

### Fixed
- Fixed minor lint issues in `lib/src/random.dart` regarding curly braces in flow control.

## 3.2.0

### Fixed
- `OQSRandom.generateInt` now uses rejection sampling to eliminate modulo bias.
  Previously, values in the lower portion of the range were slightly more likely
  when the byte range did not evenly divide `max - min`.
- `OQSRandomExtensions.generateDouble` no longer risks signed 64-bit integer
  overflow when assembling random bytes. The value is now built from two unsigned
  32-bit halves before conversion, ensuring a correct uniform distribution in [0, 1).
- `Signature.sign` now frees the `signatureLength` pointer correctly without an
  unnecessary cast.

### Changed
- `KEM.getSupportedKemAlgorithmsHardCodedList()` is deprecated. Use
  `KEM.getSupportedKemAlgorithms()` directly.
- `Signature.getSupportedSignatureAlgorithmsHardCodedList()` is deprecated. Use
  `Signature.getSupportedSignatureAlgorithms()` directly.
- Commented distro-specific GCC include paths from `ffigen` `compiler-opts` in
  `pubspec.yaml`. Contributors on Fedora/RHEL who regenerate bindings may need
  to add their local GCC path (e.g. `-I/usr/lib/gcc/x86_64-redhat-linux/15/include`)
  to a local `pubspec_overrides.yaml` or pass it directly to `dart run ffigen`.

## 3.1.0

### Added
- Linux ARM64 (aarch64) architecture support with automatic detection
- `linuxX64` and `linuxArm64` fields in `LibraryPaths` for explicit Linux architecture configuration
- Architecture-separated binary layout support for combined all-platforms archives
- Android ABI-specific subdirectories in combined archive structure (`android/<abi>/liboqs.so`)

### Changed
- `LibraryPaths.fromBinaryRoot()` now expects architecture-separated layout:
  - `lib/x86_64/liboqs.so` for Linux x86_64
  - `lib/aarch64/liboqs.so` for Linux ARM64
  - `android/<abi>/liboqs.so` for Android binaries
- `BinaryReleaseStrategy` automatically detects Linux architecture via `uname -m`
- Combined binary archives no longer overwrite multi-architecture libraries

### Deprecated
- `linux` parameter in `LibraryPaths` constructor (use `linuxX64` instead; `linux` still works as alias)

### Fixed
- Multi-architecture Linux support (x86_64 and ARM64 no longer overwrite each other)
- Android ABI-specific loading in combined all-platforms archives
- Binary release archive structure to preserve all platform binaries

### Migration Notes
- Old `linux` parameter still works (maps to `linuxX64` automatically)
- Apps using individual platform archives are unaffected
- Apps using combined archive should re-download latest release with fixed structure
- To migrate existing code using `linux`, optionally replace with `linuxX64` for clarity

## 3.0.3

### Fixed
- Reduced pub.dev analyzer noise from generated FFI bindings by adding a `ffigen` preamble that ignores `unused_element` and `unused_field` in `lib/src/bindings/liboqs_bindings.dart`.
- Regenerated bindings so `dart pub publish --dry-run` no longer reports generated-code analyzer warnings.

## 3.0.2

### Changed
- Improved analyzer hygiene for better package quality scoring.
- Added `analysis_options.yaml` and excluded generated FFI bindings from analyzer noise.
- Updated examples to use non-deprecated loader configuration (`LibOQSLoader.customPaths` + `LibraryPaths`).
- Cleaned minor lint issues in examples/tests.

### Fixed
- `dart analyze` now reports no issues in the package source/test/example set.

## 3.0.1

### Changed
- Expanded `README.md` into a practical loading guide for `liboqs` integration.
- Documented exact dynamic library loading strategy precedence used by `LibOQSLoader`.
- Added platform-specific auto-path selection details (including Android ABI and iOS static linking behavior).
- Added cache behavior and debugging workflow for resolving load failures consistently.

## 3.0.0

### Breaking Changes
- Migrated runtime behavior and tests to `liboqs` `0.15.0` bindings.
- Removed reliance on hard-coded algorithm lists for public API discovery paths.
- Updated behavior assumptions for algorithm availability and key/signature sizes; these are now resolved from the loaded `liboqs` build at runtime.

### Changed
- Switched KEM operations to stable top-level `liboqs` calls:
  - `OQS_KEM_keypair_derand`
  - `OQS_KEM_keypair`
  - `OQS_KEM_encaps`
  - `OQS_KEM_decaps`
- Switched signature operations to stable top-level `liboqs` calls:
  - `OQS_SIG_keypair`
  - `OQS_SIG_sign`
  - `OQS_SIG_verify`
- `LibOQS.getSupportedKEMAlgorithms()` and `LibOQS.getSupportedSignatureAlgorithms()` now rely on runtime enumeration from `liboqs`.

### Fixed
- Resolved FFI instability from direct struct function-pointer invocation by using exported function entry points.
- Updated tests to avoid brittle `0.14.x` assumptions (fixed algorithm names/sizes) and use capability-based selection.

### Migration Notes
- Ensure native library version is `liboqs >= 0.15.0`.
- If your app assumes specific algorithm names (e.g. only `Kyber*`/`Dilithium*`), move to runtime checks with:
  - `LibOQS.getSupportedKEMAlgorithms()`
  - `LibOQS.getSupportedSignatureAlgorithms()`
- Avoid hard-coding key/signature lengths; read them from the created `KEM`/`Signature` instance.

## 2.4.0

### Added
- Per-platform library path configuration via `LibraryPaths` class
- `LibraryPaths.fromBinaryRoot()` factory for binary release integration
- `LibraryPaths.fromExtractedArchives()` factory for separate platform archives
- `binaryRoot` parameter to `loadLibrary()` for extracted release directories
- iOS XCFramework support with `DynamicLibrary.process()` static linking
- Android ABI auto-detection from `Platform.version`
- Better error messages showing all attempted loading strategies

### Changed
- Improved library loading with more fallback strategies
- Enhanced `PackageRelativeStrategy` to check binary release structure
- Updated iOS loading to use static linking instead of dynamic library

### Deprecated
- `LibOQSLoader.customPath` - use `LibOQSLoader.customPaths` instead

### Fixed
- iOS library loading (was incorrectly trying to load `.dylib`)
- Android loading efficiency with ABI detection
- Memory safety in pointer operations with chunk-based copying

## 2.2.0

### Added
- Custom library path option via `LibOQSLoader.customPath` for more flexible loading.
