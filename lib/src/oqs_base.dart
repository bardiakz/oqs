import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'package:oqs/src/bindings/liboqs_bindings.dart';
import 'package:oqs/src/platform/library_loader.dart';

/// Isolate-local facade for managing the loaded `liboqs` library and FFI bindings.
///
/// Dart static fields are per-isolate, while `liboqs` maintains process-global
/// C state inside `OQS_init()` and `OQS_destroy()`. Do not call [init] and
/// [cleanup] concurrently across isolates, and dispose all `KEM` and
/// `Signature` instances before calling [cleanup].
class LibOQSBase {
  static DynamicLibrary? _lib;
  static LibOQSBindings? _bindings;
  static bool _initialized = false;
  static bool _currentThreadInitialized = false;

  /// Get the library instance with validation.
  ///
  /// Before [init] completes (or after [cleanup]), this delegates to
  /// [LibOQSLoader.loadLibrary] so that calling [LibOQSLoader.clearCache] or
  /// reassigning [LibOQSLoader.customPaths] takes effect and resets cached
  /// [_bindings]. Once initialized, the active library handle is pinned until
  /// [cleanup] is called.
  static DynamicLibrary get lib {
    if (!_initialized || _lib == null) {
      try {
        final loaded = LibOQSLoader.loadLibrary(useCache: true);
        if (!identical(loaded, _lib)) {
          _lib = loaded;
          _bindings = null;
        }
      } catch (e) {
        throw LibOQSException('Failed to load LibOQS library: $e');
      }
    }
    return _lib!;
  }

  /// Get the liboqs bindings instance with validation.
  static LibOQSBindings get bindings {
    final currentLib = lib;
    if (_bindings == null) {
      try {
        _bindings = LibOQSBindings(currentLib);
      } catch (e) {
        throw LibOQSException('Failed to create LibOQS bindings: $e');
      }
    }
    return _bindings!;
  }

  /// Expected native liboqs minor version series for these FFI bindings.
  static const String expectedLibOQSVersionPrefix = '0.17.';

  /// Safe initialization with comprehensive error handling
  static void init() {
    if (_initialized) return;

    try {
      // Validate library is loaded
      final testPtr = bindings.OQS_version();
      if (testPtr == nullptr) {
        throw LibOQSException('LibOQS library appears to be invalid');
      }

      final version = testPtr.cast<Utf8>().toDartString();
      if (!version.startsWith(expectedLibOQSVersionPrefix)) {
        if (LibOQSLoader.strictMode) {
          throw LibOQSException(
            'Incompatible liboqs version "$version": this package targets '
            'liboqs ${expectedLibOQSVersionPrefix}x (strictMode is enabled).',
          );
        }
        if (version.isNotEmpty) {
          stderr.writeln(
            '[oqs] Warning: Loaded liboqs $version, but this package targets '
            'liboqs ${expectedLibOQSVersionPrefix}x. Struct layouts or enabled '
            'algorithms may differ.',
          );
        }
      }

      // Initialize the library
      bindings.OQS_init();
      _initialized = true;
      _currentThreadInitialized = true;
    } on LibOQSException {
      _initialized = false;
      rethrow;
    } catch (e) {
      _initialized = false;
      throw LibOQSException('Failed to initialize LibOQS: $e');
    }
  }

  /// Safe cleanup with error handling
  static void cleanup() {
    if (!_initialized) return;

    try {
      // Clean up current thread first
      cleanupThread();

      // Then destroy the library
      bindings.OQS_destroy();
    } catch (e) {
      stderr.writeln('[oqs] Warning: Error during LibOQS cleanup: $e');
    } finally {
      _initialized = false;
      _currentThreadInitialized = false;
    }
  }

  /// Clean up thread-specific resources for the current isolate
  static void cleanupThread() {
    if (_currentThreadInitialized) {
      try {
        bindings.OQS_thread_stop();
      } catch (e) {
        stderr.writeln('[oqs] Warning: Error during thread cleanup: $e');
      } finally {
        _currentThreadInitialized = false;
      }
    }
  }

  /// Get version with comprehensive error handling
  static String getVersion() {
    init(); // Auto-initialize if needed

    try {
      final versionPtr = bindings.OQS_version();
      if (versionPtr == nullptr) {
        throw LibOQSException('Failed to get LibOQS version pointer');
      }

      // Validate the pointer before dereferencing
      final version = versionPtr.cast<Utf8>().toDartString();
      if (version.isEmpty) {
        throw LibOQSException('LibOQS version string is empty');
      }

      return version;
    } on LibOQSException {
      rethrow;
    } catch (e) {
      throw LibOQSException('Error getting LibOQS version: $e');
    }
  }

  /// Check if library is properly initialized
  static bool get isInitialized => _initialized;
}

/// Enhanced exception class with more context
class LibOQSException implements Exception {
  final String message;
  final int? errorCode;
  final String? algorithmName;
  final StackTrace? stackTrace;

  LibOQSException(this.message, [this.errorCode, this.algorithmName])
    : stackTrace = StackTrace.current;

  @override
  String toString() {
    final parts = <String>['LibOQSException'];
    if (errorCode != null) parts.add('(code: $errorCode)');
    if (algorithmName != null) parts.add('[alg: $algorithmName]');
    parts.add(': $message');
    return parts.join('');
  }
}

/// Memory-safe utility class with extensive validation
class LibOQSUtils {
  /// Maximum allowed allocation size (100MB)
  static const int _maxAllocationSize = 100 * 1024 * 1024;

  /// Convert Uint8List to pointer with safety checks
  ///
  /// Empty data is allowed (e.g. zero-length messages for `Signature.sign`
  /// and `Signature.verify`, which liboqs supports); a 1-byte buffer is
  /// allocated so callers never receive a null pointer.
  static Pointer<Uint8> uint8ListToPointer(Uint8List data) {
    if (data.length > _maxAllocationSize) {
      throw LibOQSException(
        'Data too large: ${data.length} bytes (max: $_maxAllocationSize)',
      );
    }

    Pointer<Uint8>? ptr;
    try {
      // Allocate at least 1 byte so the pointer is never null; liboqs
      // functions that take a zero length never read from it.
      ptr = calloc<Uint8>(data.isEmpty ? 1 : data.length);
      if (ptr == nullptr) {
        throw LibOQSException('Failed to allocate ${data.length} bytes');
      }

      // Validate the pointer before using it
      if (data.isNotEmpty) {
        final nativeData = ptr.asTypedList(data.length);
        nativeData.setAll(0, data);
      }

      return ptr;
    } on LibOQSException {
      if (ptr != null && ptr != nullptr) {
        try {
          calloc.free(ptr);
        } catch (_) {}
      }
      rethrow;
    } catch (e) {
      if (ptr != null && ptr != nullptr) {
        try {
          calloc.free(ptr);
        } catch (_) {}
      }
      throw LibOQSException('Error converting Uint8List to pointer: $e');
    }
  }

  /// Convert pointer to Uint8List with extensive validation
  static Uint8List pointerToUint8List(Pointer<Uint8> ptr, int length) {
    if (ptr == nullptr) {
      throw LibOQSException('Cannot convert null pointer to Uint8List');
    }

    if (length <= 0) {
      return Uint8List(0);
    }

    if (length > _maxAllocationSize) {
      throw LibOQSException(
        'Length too large: $length bytes (max: $_maxAllocationSize)',
      );
    }

    try {
      // Create new list and copy data safely
      final data = Uint8List(length);
      final sourceData = ptr.asTypedList(length);
      data.setAll(0, sourceData);

      return data;
    } on LibOQSException {
      rethrow;
    } catch (e) {
      throw LibOQSException(
        'Error copying data from pointer (length: $length): $e',
      );
    }
  }

  /// Allocate memory with safety checks
  static Pointer<Uint8> allocateBytes(int size) {
    if (size <= 0) {
      throw ArgumentError('Size must be positive, got: $size');
    }

    if (size > _maxAllocationSize) {
      throw LibOQSException(
        'Allocation too large: $size bytes (max: $_maxAllocationSize)',
      );
    }

    try {
      final ptr = calloc<Uint8>(size);
      if (ptr == nullptr) {
        throw LibOQSException('Failed to allocate $size bytes - out of memory');
      }

      // calloc returns zero-initialized memory from the OS.
      return ptr;
    } on LibOQSException {
      rethrow;
    } catch (e) {
      throw LibOQSException('Error allocating $size bytes: $e');
    }
  }

  /// Safe pointer deallocation
  static void freePointer(Pointer? ptr) {
    if (ptr == null || ptr == nullptr) return;

    try {
      calloc.free(ptr);
    } catch (e) {
      stderr.writeln('[oqs] Warning: Error freeing pointer: $e');
    }
  }

  /// Wipes sensitive data using liboqs and then frees native memory allocated via calloc.
  ///
  /// This method is preferred over OQS_MEM_secure_free for memory allocated
  /// by Dart's calloc to maintain heap symmetry and prevent corruption on Windows.
  static void freeSecure(Pointer<Uint8>? ptr, int length) {
    if (length < 0) {
      if (ptr != null && ptr != nullptr) {
        try {
          calloc.free(ptr);
        } catch (e) {
          stderr.writeln('[oqs] Warning: Failed to free secure pointer: $e');
        }
      }
      throw ArgumentError.value(length, 'length', 'Must be non-negative');
    }
    if (ptr == null || ptr == nullptr) return;
    try {
      if (length > 0) {
        // 1. Securely zero out the memory using liboqs (bypasses compiler optimization)
        LibOQSBase.bindings.OQS_MEM_cleanse(ptr.cast(), length);
      }
    } catch (_) {
      // Fallback: manual zeroing if cleanse fails or is unbound.
      // Note: Not as reliable as OQS_MEM_cleanse but better than leaving data in RAM.
      if (length > 0) {
        try {
          ptr.asTypedList(length).fillRange(0, length, 0);
        } catch (e) {
          stderr.writeln('[oqs] Warning: Failed to zero memory manually: $e');
        }
      }
    } finally {
      try {
        calloc.free(ptr);
      } catch (e) {
        stderr.writeln('[oqs] Warning: Failed to free secure pointer: $e');
      }
    }
  }

  /// Constant-time comparison of two byte arrays to prevent timing side-channel attacks.
  ///
  /// Returns `true` if [a] and [b] have identical lengths and contents, `false` otherwise.
  static bool secureCompare(Uint8List a, Uint8List b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Constant-time comparison of native memory buffers using liboqs's `OQS_MEM_secure_bcmp`.
  ///
  /// Returns `true` if the first [length] bytes of [a] and [b] match, `false` otherwise.
  static bool secureNativeCompare(
    Pointer<Void> a,
    Pointer<Void> b,
    int length,
  ) {
    if (length < 0) {
      throw ArgumentError.value(length, 'length', 'Must be non-negative');
    }
    if (length == 0) return true;
    if (a == b) return true;
    if (a == nullptr || b == nullptr) return false;
    LibOQSBase.init();
    return LibOQSBase.bindings.OQS_MEM_secure_bcmp(a, b, length) == 0;
  }

  /// Validate algorithm name
  static void validateAlgorithmName(String name) {
    if (name.isEmpty) {
      throw ArgumentError('Algorithm name cannot be empty');
    }

    if (name.length > 256) {
      throw ArgumentError('Algorithm name too long: ${name.length} characters');
    }

    // Check for basic validity
    if (!RegExp(r'^[a-zA-Z0-9\-+_]+$').hasMatch(name)) {
      throw ArgumentError('Algorithm name contains invalid characters: $name');
    }
  }
}
