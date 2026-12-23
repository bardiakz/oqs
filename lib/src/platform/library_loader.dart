import 'dart:ffi';
import 'dart:io';

/// Exception thrown when the liboqs library cannot be loaded.
class LibraryLoadException implements Exception {
  final String message;
  final dynamic cause;

  const LibraryLoadException(this.message, [this.cause]);

  @override
  String toString() {
    if (cause != null) {
      return 'LibraryLoadException: $message\nCaused by: $cause';
    }
    return 'LibraryLoadException: $message';
  }
}

/// Configuration class for platform-specific library paths.
class LibraryPaths {
  final String? windows;
  final String? linuxX64;
  final String? linuxArm64;
  final String? macOS;

  /// Optional iOS library path.
  ///
  /// Note: [ConfiguredPathsStrategy] always uses `DynamicLibrary.process()` on
  /// iOS (for statically linked/embedded XCFrameworks) and ignores this field.
  /// Pass an `explicitPath` to [LibOQSLoader.loadLibrary] if you need to open a
  /// dynamic binary on iOS.
  final String? iOS;
  final String? androidArm64;
  final String? androidArm32;
  final String? androidX64;
  final String? androidX86;

  const LibraryPaths({
    this.windows,
    // 'linux' accepted for backward compatibility, maps to linuxX64
    String? linux,
    String? linuxX64,
    this.linuxArm64,
    this.macOS,
    this.iOS,
    this.androidArm64,
    this.androidArm32,
    this.androidX64,
    this.androidX86,
  }) : linuxX64 = linuxX64 ?? linux;

  /// Get the path for the current platform and architecture.
  ///
  /// On Linux ABIs without a dedicated field (`linuxArm`, `linuxRiscv32`,
  /// `linuxRiscv64`), and on `linuxArm64` when [linuxArm64] is `null`, this
  /// falls back to [linuxX64] for backward compatibility. Prefer setting
  /// architecture-specific paths (or using [LibraryPaths.fromReleaseArchive])
  /// on multi-arch deployments.
  String? get currentPlatformPath {
    final abi = Abi.current();
    switch (abi) {
      case Abi.windowsX64:
      case Abi.windowsArm64:
      case Abi.windowsIA32:
        return windows;
      case Abi.linuxArm64:
        return linuxArm64 ?? linuxX64;
      case Abi.linuxX64:
      case Abi.linuxArm:
      case Abi.linuxRiscv32:
      case Abi.linuxRiscv64:
        return linuxX64;
      case Abi.macosArm64:
      case Abi.macosX64:
        return macOS;
      case Abi.iosArm64:
      case Abi.iosX64:
        return iOS;
      case Abi.androidArm64:
        return androidArm64;
      case Abi.androidArm:
        return androidArm32;
      case Abi.androidX64:
        return androidX64;
      case Abi.androidIA32:
        return androidX86;
      default:
        if (Platform.isWindows) return windows;
        if (Platform.isLinux) return linuxX64;
        if (Platform.isMacOS) return macOS;
        if (Platform.isIOS) return iOS;
        if (Platform.isAndroid) {
          return androidArm64 ?? androidArm32 ?? androidX64 ?? androidX86;
        }
        return null;
    }
  }

  /// Deprecated: this assumed an arch-separated combined-archive layout
  /// (`lib/x86_64/`, `lib/aarch64/`) that liboqs-binaries never actually
  /// produced, and it can't disambiguate Android ABIs since it points all
  /// four at the same path. Kept only for source compatibility.
  ///
  /// Use [LibraryPaths.fromReleaseArchive] instead, which matches the
  /// combined archive layout shipped from liboqs-binaries v2.0.0 onward
  /// (`linux/x86_64/`, `android/<abi>/`, `ios/`, etc.).
  @Deprecated(
    'Use LibraryPaths.fromReleaseArchive() instead — this does not match '
    'the current liboqs-binaries combined archive layout. '
    'Will be removed in a future major version.',
  )
  factory LibraryPaths.fromBinaryRoot(String binaryRoot) {
    return LibraryPaths(
      windows: '$binaryRoot/bin/oqs.dll',
      linuxX64: '$binaryRoot/lib/x86_64/liboqs.so',
      linuxArm64: '$binaryRoot/lib/aarch64/liboqs.so',
      macOS: '$binaryRoot/lib/liboqs.dylib',
      iOS: null, // iOS uses DynamicLibrary.process() via XCFramework
      androidArm64: '$binaryRoot/lib/liboqs.so',
      androidArm32: '$binaryRoot/lib/liboqs.so',
      androidX64: '$binaryRoot/lib/liboqs.so',
      androidX86: '$binaryRoot/lib/liboqs.so',
    );
  }

  /// Creates a LibraryPaths from an extracted liboqs-binaries combined
  /// "all-platforms" archive (v2.0.0+ layout), where every platform/arch
  /// has its own subfolder:
  /// ```
  /// root/
  ///   linux/x86_64/liboqs.so
  ///   linux/aarch64/liboqs.so
  ///   macos/x86_64/liboqs.dylib
  ///   macos/arm64/liboqs.dylib
  ///   windows/x86_64/oqs.dll
  ///   android/arm64-v8a/liboqs.so
  ///   android/armeabi-v7a/liboqs.so
  ///   android/x86_64/liboqs.so
  ///   android/x86/liboqs.so
  ///   ios/liboqs.xcframework/...
  /// ```
  ///
  /// On Android/iOS this only tells the loader where the file *would* be;
  /// you must still copy the Android `.so` into `jniLibs/<abi>/` and embed
  /// the iOS `.xcframework` in Xcode. See the liboqs-binaries README.
  factory LibraryPaths.fromReleaseArchive(String root) {
    // macOS is architecture-specific per download but a Dart process only
    // runs as one architecture at a time; match the running arch via Abi.current().
    final macArch = Abi.current() == Abi.macosX64 ? 'x86_64' : 'arm64';
    return LibraryPaths(
      windows: '$root/windows/x86_64/oqs.dll',
      linuxX64: '$root/linux/x86_64/liboqs.so',
      linuxArm64: '$root/linux/aarch64/liboqs.so',
      macOS: '$root/macos/$macArch/liboqs.dylib',
      iOS: null, // DynamicLibrary.process() — must be embedded via Xcode
      androidArm64: '$root/android/arm64-v8a/liboqs.so',
      androidArm32: '$root/android/armeabi-v7a/liboqs.so',
      androidX64: '$root/android/x86_64/liboqs.so',
      androidX86: '$root/android/x86/liboqs.so',
    );
  }

  /// Creates a LibraryPaths from separately extracted platform archives.
  factory LibraryPaths.fromExtractedArchives({
    String? windowsRoot,
    String? linuxX64Root,
    String? linuxArm64Root,
    String? macOSRoot,
    String? androidArm64Root,
    String? androidArm32Root,
    String? androidX64Root,
    String? androidX86Root,
  }) {
    return LibraryPaths(
      windows: windowsRoot != null ? '$windowsRoot/bin/oqs.dll' : null,
      linuxX64: linuxX64Root != null ? '$linuxX64Root/lib/liboqs.so' : null,
      linuxArm64: linuxArm64Root != null
          ? '$linuxArm64Root/lib/liboqs.so'
          : null,
      macOS: macOSRoot != null ? '$macOSRoot/lib/liboqs.dylib' : null,
      androidArm64: androidArm64Root != null
          ? '$androidArm64Root/lib/liboqs.so'
          : null,
      androidArm32: androidArm32Root != null
          ? '$androidArm32Root/lib/liboqs.so'
          : null,
      androidX64: androidX64Root != null
          ? '$androidX64Root/lib/liboqs.so'
          : null,
      androidX86: androidX86Root != null
          ? '$androidX86Root/lib/liboqs.so'
          : null,
    );
  }
}

/// Abstract base class for different library loading strategies.
abstract class LibraryLoadStrategy {
  DynamicLibrary? tryLoad();
  String get description;
}

/// Strategy that loads library from an explicitly provided path.
class ExplicitPathStrategy extends LibraryLoadStrategy {
  final String path;
  ExplicitPathStrategy(this.path);

  @override
  DynamicLibrary? tryLoad() {
    try {
      return DynamicLibrary.open(path);
    } catch (e) {
      return null;
    }
  }

  @override
  String get description => 'Explicit path: $path';
}

/// Strategy that loads library from LibraryPaths configuration.
class ConfiguredPathsStrategy extends LibraryLoadStrategy {
  final LibraryPaths paths;
  ConfiguredPathsStrategy(this.paths);

  @override
  DynamicLibrary? tryLoad() {
    if (Platform.isIOS) return DynamicLibrary.process();

    final path = paths.currentPlatformPath;
    if (path == null) return null;

    try {
      return DynamicLibrary.open(path);
    } catch (e) {
      return null;
    }
  }

  @override
  String get description => 'Configured paths for current platform';
}

/// Strategy that loads library from environment variable.
class EnvironmentVariableStrategy extends LibraryLoadStrategy {
  final String envVarName;
  EnvironmentVariableStrategy([this.envVarName = 'LIBOQS_PATH']);

  @override
  DynamicLibrary? tryLoad() {
    final envPath = Platform.environment[envVarName];
    if (envPath == null || envPath.isEmpty) return null;
    try {
      return DynamicLibrary.open(envPath);
    } catch (e) {
      return null;
    }
  }

  @override
  String get description => 'Environment variable: $envVarName';
}

/// Strategy that loads library from package-relative paths.
class PackageRelativeStrategy extends LibraryLoadStrategy {
  @override
  DynamicLibrary? tryLoad() {
    if (Platform.isIOS) return DynamicLibrary.process();

    final path = _getPackageLibraryPath();
    if (path == null) return null;
    try {
      return DynamicLibrary.open(path);
    } catch (e) {
      return null;
    }
  }

  String? _getPackageLibraryPath() {
    final currentDir = Directory.current.path;
    final fileName = _getLibraryFileName();

    final possiblePaths = [
      '$currentDir/bin/$fileName',
      '$currentDir/lib/$fileName',
      '$currentDir/lib/native/$fileName',
      '$currentDir/native/$fileName',
      '$currentDir/blobs/$fileName',
      if (Platform.isAndroid) ...[
        '$currentDir/lib/arm64-v8a/$fileName',
        '$currentDir/lib/armeabi-v7a/$fileName',
        '$currentDir/lib/x86_64/$fileName',
        '$currentDir/lib/x86/$fileName',
      ],
    ];

    for (final path in possiblePaths) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  @override
  String get description => 'Package-relative paths';
}

/// Strategy that loads library from platform system locations.
class SystemLocationStrategy extends LibraryLoadStrategy {
  @override
  DynamicLibrary? tryLoad() {
    try {
      if (Platform.isIOS) return DynamicLibrary.process();
      return DynamicLibrary.open(_getLibraryFileName());
    } catch (e) {
      return null;
    }
  }

  @override
  String get description => 'System library locations';
}

/// Deprecated: assumed a combined-archive layout liboqs-binaries never
/// actually produced. Use [ReleaseArchiveStrategy] with a v2.0.0+ combined
/// archive(from github.com/bardiakz/liboqs-binaries) instead. Kept for source compatibility.
@Deprecated(
  'Use ReleaseArchiveStrategy with a v2.0.0+ combined archive instead(check github.com/bardiakz/liboqs-binaries) — this does not match the current '
  'liboqs-binaries combined archive layout. '
  'Will be removed in future versions.',
)
class BinaryReleaseStrategy extends LibraryLoadStrategy {
  final String binaryRoot;
  BinaryReleaseStrategy(this.binaryRoot);

  @override
  DynamicLibrary? tryLoad() {
    try {
      if (Platform.isIOS) return DynamicLibrary.process();

      String path;
      if (Platform.isWindows) {
        path = '$binaryRoot/bin/oqs.dll';
      } else if (Platform.isLinux) {
        final isArm64 = Abi.current() == Abi.linuxArm64;
        path = isArm64
            ? '$binaryRoot/lib/aarch64/liboqs.so'
            : '$binaryRoot/lib/x86_64/liboqs.so';
      } else if (Platform.isAndroid) {
        path = '$binaryRoot/lib/liboqs.so';
      } else if (Platform.isMacOS) {
        path = '$binaryRoot/lib/liboqs.dylib';
      } else {
        return null;
      }

      if (File(path).existsSync()) return DynamicLibrary.open(path);
      return null;
    } catch (e) {
      return null;
    }
  }

  @override
  String get description => 'Binary release structure at: $binaryRoot';
}

/// Strategy that loads a library from an extracted liboqs-binaries v2.0.0+ (check github.com/bardiakz/liboqs-binaries)
/// combined "all-platforms" archive. See [LibraryPaths.fromReleaseArchive]
/// for the expected layout.
class ReleaseArchiveStrategy extends LibraryLoadStrategy {
  final String root;
  ReleaseArchiveStrategy(this.root);

  late final LibraryPaths _paths = LibraryPaths.fromReleaseArchive(root);

  @override
  DynamicLibrary? tryLoad() {
    if (Platform.isIOS) return DynamicLibrary.process();

    final path = _paths.currentPlatformPath;
    if (path == null) return null;
    try {
      if (File(path).existsSync()) return DynamicLibrary.open(path);
      return null;
    } catch (e) {
      return null;
    }
  }

  @override
  String get description => 'liboqs-binaries v2.0.0+ release archive at: $root';
}

/// Legacy strategy for backward compatibility with old project structures.
class DefaultLocationStrategy extends LibraryLoadStrategy {
  @override
  DynamicLibrary? tryLoad() {
    try {
      if (Platform.isAndroid) return _tryAndroidPaths();
      if (Platform.isIOS) return DynamicLibrary.process();
      return DynamicLibrary.open(_getDefaultLibraryPath());
    } catch (e) {
      return null;
    }
  }

  DynamicLibrary? _tryAndroidPaths() {
    final currentDir = Directory.current.path;
    final paths = [
      '$currentDir/bin/android/arm64-v8a/liboqs.so',
      '$currentDir/bin/android/armeabi-v7a/liboqs.so',
      '$currentDir/bin/android/x86_64/liboqs.so',
      '$currentDir/bin/android/x86/liboqs.so',
    ];
    for (final path in paths) {
      try {
        if (File(path).existsSync()) return DynamicLibrary.open(path);
      } catch (e) {
        continue;
      }
    }
    try {
      return DynamicLibrary.open('liboqs.so');
    } catch (e) {
      return null;
    }
  }

  String _getDefaultLibraryPath() {
    final currentDir = Directory.current.path;
    if (Platform.isWindows) return '$currentDir/bin/windows/oqs.dll';
    if (Platform.isLinux) return '$currentDir/bin/linux/liboqs.so';
    if (Platform.isMacOS) return '$currentDir/bin/macos/liboqs.dylib';
    throw UnsupportedError(
      'Platform ${Platform.operatingSystem} is not supported',
    );
  }

  @override
  String get description => 'Legacy default platform-specific locations';
}

/// Returns the library filename for the current platform.
String _getLibraryFileName() {
  if (Platform.isWindows) return 'oqs.dll';
  if (Platform.isLinux || Platform.isAndroid) return 'liboqs.so';
  if (Platform.isMacOS) return 'liboqs.dylib';
  if (Platform.isIOS) return 'liboqs.a';
  throw UnsupportedError(
    'Platform ${Platform.operatingSystem} is not supported',
  );
}

/// Main class for loading the liboqs library with multiple fallback strategies.
class LibOQSLoader {
  static DynamicLibrary? _cachedLibrary;
  static LibraryPaths? _customPaths;

  /// When `true`:
  /// - [loadLibrary] fails closed on explicitly configured paths instead of
  ///   falling back to `LIBOQS_PATH` or CWD-relative search paths, and omits
  ///   CWD-relative / environment-variable strategies when no explicit path is
  ///   configured (loading only from trusted OS system locations).
  /// - `LibOQS.init()` fails closed (throws `LibOQSException`) when the loaded
  ///   native `liboqs` version does not match the targeted minor series
  ///   (`LibOQS.expectedLibOQSVersionPrefix`), rather than only logging a
  ///   warning to `stderr`.
  ///
  /// Recommended for production deployments. Defaults to `false` in `5.x` to
  /// preserve backward compatibility (planned to default to `true` in `6.0.0`).
  static bool strictMode = false;

  /// Deprecated: use [customPaths] instead.
  @Deprecated(
    'Use LibOQSLoader.customPaths instead for better platform support',
  )
  static String? customPath;

  /// Configure platform-specific library paths.
  ///
  /// Calling this clears the cached library so the new configuration takes
  /// effect before `LibOQS.init()` (or after `LibOQS.cleanup()`). It does not
  /// replace a currently initialized `liboqs` instance.
  ///
  /// Example:
  /// ```dart
  /// LibOQSLoader.customPaths = LibraryPaths(
  ///   windows: 'C:/libs/oqs.dll',
  ///   linux: '/usr/local/lib/liboqs.so',       // x86_64
  ///   linuxArm64: '/usr/local/lib/liboqs.so',  // aarch64
  ///   macOS: '/usr/local/lib/liboqs.dylib',
  /// );
  /// ```
  static set customPaths(LibraryPaths? paths) {
    _customPaths = paths;
    clearCache();
  }

  static LibraryPaths? get customPaths => _customPaths;

  /// Loads the liboqs dynamic library using multiple fallback strategies:
  ///
  /// 1. [explicitPath] argument
  /// 2. [customPaths] (`LibraryPaths`)
  /// 3. Deprecated [customPath]
  /// 4. Environment variable (`LIBOQS_PATH` or [envVarName])
  /// 5. [releaseArchiveRoot] — an extracted liboqs-binaries v2.0.0+ combined
  ///    archive (recommended over the deprecated [binaryRoot])
  /// 6. [binaryRoot] — deprecated, kept for source compatibility only
  /// 7. Package-relative paths
  /// 8. System loader default name
  /// 9. Legacy paths (backward compat)
  ///
  /// If [strict] (or [strictMode]) is `true`:
  /// - When any explicit path configuration ([explicitPath], [customPaths],
  ///   [customPath], [releaseArchiveRoot], or [binaryRoot]) is provided, only
  ///   those configured strategies are attempted (failing closed instead of
  ///   falling back to environment variables or CWD-relative directories).
  /// - When no explicit path is configured, only [SystemLocationStrategy] is
  ///   attempted (skipping `LIBOQS_PATH` and CWD-relative directories).
  ///
  /// Throws [LibraryLoadException] if all attempted strategies fail.
  static DynamicLibrary loadLibrary({
    String? explicitPath,
    bool useCache = true,
    String envVarName = 'LIBOQS_PATH',
    String? releaseArchiveRoot,
    @Deprecated(
      'Use releaseArchiveRoot instead — binaryRoot assumes a combined '
      'archive layout liboqs-binaries no longer produces. '
      'Will be removed in a future major version.',
    )
    String? binaryRoot,
    bool? strict,
  }) {
    if (useCache && _cachedLibrary != null) return _cachedLibrary!;

    final isStrict = strict ?? strictMode;
    final configuredStrategies = <LibraryLoadStrategy>[
      if (explicitPath != null) ExplicitPathStrategy(explicitPath),
      if (_customPaths != null) ConfiguredPathsStrategy(_customPaths!),
      // ignore: deprecated_member_use_from_same_package
      if (customPath != null) ExplicitPathStrategy(customPath!),
      if (releaseArchiveRoot != null)
        ReleaseArchiveStrategy(releaseArchiveRoot),
      // ignore: deprecated_member_use_from_same_package
      if (binaryRoot != null) BinaryReleaseStrategy(binaryRoot),
    ];

    final strategies = <LibraryLoadStrategy>[
      if (isStrict) ...[
        if (configuredStrategies.isNotEmpty)
          ...configuredStrategies
        else
          SystemLocationStrategy(),
      ] else ...[
        if (explicitPath != null) ExplicitPathStrategy(explicitPath),
        if (_customPaths != null) ConfiguredPathsStrategy(_customPaths!),
        // ignore: deprecated_member_use_from_same_package
        if (customPath != null) ExplicitPathStrategy(customPath!),
        EnvironmentVariableStrategy(envVarName),
        if (releaseArchiveRoot != null)
          ReleaseArchiveStrategy(releaseArchiveRoot),
        // ignore: deprecated_member_use_from_same_package
        if (binaryRoot != null) BinaryReleaseStrategy(binaryRoot),
        PackageRelativeStrategy(),
        SystemLocationStrategy(),
        DefaultLocationStrategy(),
      ],
    ];

    final attemptedStrategies = <String>[];
    for (final strategy in strategies) {
      attemptedStrategies.add(strategy.description);
      final library = strategy.tryLoad();
      if (library != null) {
        if (useCache) _cachedLibrary = library;
        return library;
      }
    }

    throw LibraryLoadException(
      'Failed to load liboqs library for platform ${Platform.operatingSystem}.\n'
      'Attempted strategies:\n'
      '${attemptedStrategies.map((s) => '  - $s').join('\n')}',
    );
  }

  /// Clears the cached library, forcing a fresh load on next call.
  ///
  /// Also resets `LibOQSBase`'s cached handle and bindings when `LibOQS` is not
  /// currently initialized (before `LibOQS.init()` or after `LibOQS.cleanup()`).
  static void clearCache() => _cachedLibrary = null;

  /// Returns whether a library is currently cached.
  static bool get hasCachedLibrary => _cachedLibrary != null;
}

/// Legacy function for backward compatibility.
@Deprecated('Use LibOQSLoader.loadLibrary() instead')
DynamicLibrary loadLibOQS() => LibOQSLoader.loadLibrary();

/// Legacy function for backward compatibility.
@Deprecated('Use LibOQSLoader.loadLibrary() instead')
DynamicLibrary loadLibOQSWithErrorHandling() => LibOQSLoader.loadLibrary();
