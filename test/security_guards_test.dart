import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:oqs/oqs.dart';
import 'package:test/test.dart';

void main() {
  group('LibOQSLoader Strict Mode', () {
    tearDown(() {
      LibOQSLoader.strictMode = false;
      LibOQSLoader.customPaths = null;
      LibOQSLoader.clearCache();
    });

    test('strict: true with explicitPath fails closed without fallbacks', () {
      expect(
        () => LibOQSLoader.loadLibrary(
          explicitPath: '/nonexistent/liboqs_missing.so',
          useCache: false,
          strict: true,
        ),
        throwsA(
          isA<LibraryLoadException>()
              .having(
                (e) => e.message,
                'message',
                contains('Explicit path: /nonexistent/liboqs_missing.so'),
              )
              .having(
                (e) => e.message,
                'message',
                isNot(contains('Package-relative paths')),
              )
              .having(
                (e) => e.message,
                'message',
                isNot(contains('Environment variable')),
              )
              .having(
                (e) => e.message,
                'message',
                isNot(contains('System library locations')),
              ),
        ),
      );
    });

    test('strictMode without explicit paths only tries system locations', () {
      LibOQSLoader.strictMode = true;
      try {
        LibOQSLoader.loadLibrary(useCache: false);
        // If a system liboqs is installed on this host, loading succeeds cleanly.
      } on LibraryLoadException catch (e) {
        expect(e.message, contains('System library locations'));
        expect(e.message, isNot(contains('Package-relative paths')));
        expect(e.message, isNot(contains('Environment variable')));
        expect(
          e.message,
          isNot(contains('Legacy default platform-specific locations')),
        );
      }
    });

    test('strictMode with customPaths fails closed without fallbacks', () {
      LibOQSLoader.strictMode = true;
      LibOQSLoader.customPaths = const LibraryPaths(
        windows: '/nonexistent/custom_oqs.dll',
        linuxX64: '/nonexistent/custom_liboqs.so',
        linuxArm64: '/nonexistent/custom_liboqs_arm64.so',
        macOS: '/nonexistent/custom_liboqs.dylib',
      );
      expect(
        () => LibOQSLoader.loadLibrary(useCache: false),
        throwsA(
          isA<LibraryLoadException>()
              .having(
                (e) => e.message,
                'message',
                contains('Configured paths for current platform'),
              )
              .having(
                (e) => e.message,
                'message',
                isNot(contains('Package-relative paths')),
              )
              .having(
                (e) => e.message,
                'message',
                isNot(contains('Environment variable')),
              ),
        ),
      );
    });

    test(
      'strict: true with releaseArchiveRoot fails closed without fallbacks',
      () {
        expect(
          () => LibOQSLoader.loadLibrary(
            releaseArchiveRoot: '/nonexistent/liboqs-archive',
            useCache: false,
            strict: true,
          ),
          throwsA(
            isA<LibraryLoadException>()
                .having(
                  (e) => e.message,
                  'message',
                  contains('/nonexistent/liboqs-archive'),
                )
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains('Package-relative paths')),
                )
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains('Environment variable')),
                ),
          ),
        );
      },
    );

    test('default non-strict mode preserves fallback strategy chain', () {
      final originalDir = Directory.current;
      final tempDir = Directory.systemTemp.createTempSync('oqs_loader_test_');
      try {
        // Isolate from any local bin/ libraries in the repository root.
        Directory.current = tempDir;
        try {
          LibOQSLoader.loadLibrary(
            explicitPath: '/nonexistent/liboqs_missing.so',
            envVarName: 'OQS_NONEXISTENT_TEST_ENV_VAR',
            useCache: false,
          );
          // If a system liboqs is installed on this host, loading succeeds.
        } on LibraryLoadException catch (e) {
          expect(e.message, contains('Environment variable'));
          expect(e.message, contains('Package-relative paths'));
          expect(e.message, contains('System library locations'));
          expect(
            e.message,
            contains('Legacy default platform-specific locations'),
          );
        }
      } finally {
        Directory.current = originalDir;
        tempDir.deleteSync(recursive: true);
      }
    });
  });

  group('Memory & Input Validation Guards (No Native Binary Required)', () {
    test('LibOQSUtils.freeSecure rejects negative length safely', () {
      final ptr = calloc<Uint8>(4);
      expect(
        () => LibOQSUtils.freeSecure(ptr, -1),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => LibOQSUtils.freeSecure(null, -5),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('LibOQSUtils.freeSecure handles zero length safely', () {
      final ptr = calloc<Uint8>(1);
      expect(() => LibOQSUtils.freeSecure(ptr, 0), returnsNormally);
    });

    test('OQSRandom.generateInt rejects 64-bit signed range overflow', () {
      expect(
        () => OQSRandom.generateInt(-9223372036854775808, 9223372036854775800),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => OQSRandom.generateInt(-9223372036854775808, 9223372036854775807),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => OQSRandom.generateInt(0, 1 << 56),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('OQSRandom.switchAlgorithm rejects invalid algorithm names', () {
      expect(
        () => OQSRandom.switchAlgorithm(''),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => OQSRandom.switchAlgorithm('system\u0000evil'),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => OQSRandom.switchAlgorithm('../liboqs'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'OQSCPUExtension exposes hardware flags without internal sentinels',
      () {
        expect(OQSCPUExtension.values.length, equals(17));
        expect(OQSCPUExtension.values, contains(OQSCPUExtension.avx2));
        expect(OQSCPUExtension.values, contains(OQSCPUExtension.armNeon));
      },
    );

    test('LibOQS exposes version prefix and initial lifecycle state', () {
      expect(LibOQS.expectedLibOQSVersionPrefix, equals('0.17.'));
      expect(LibOQS.isInitialized, isFalse);
    });

    test('toHexStrings formats bytes cleanly including leading zeros', () {
      final bytes = Uint8List.fromList([0x00, 0x0a, 0x7f, 0xff]);
      final empty = Uint8List(0);

      final kemKp = KEMKeyPair(publicKey: bytes, secretKey: empty);
      expect(
        kemKp.toHexStrings(),
        equals({'publicKey': '000a7fff', 'secretKey': ''}),
      );

      final encRes = KEMEncapsulationResult(
        ciphertext: bytes,
        sharedSecret: empty,
      );
      expect(
        encRes.toHexStrings(),
        equals({'ciphertext': '000a7fff', 'sharedSecret': ''}),
      );

      final sigKp = SignatureKeyPair(publicKey: bytes, secretKey: empty);
      expect(
        sigKp.toHexStrings(),
        equals({'publicKey': '000a7fff', 'secretKey': ''}),
      );
    });
  });
}
