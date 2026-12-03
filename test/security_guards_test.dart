import 'dart:ffi';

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

    test('default non-strict mode preserves fallback strategy chain', () {
      expect(
        () => LibOQSLoader.loadLibrary(
          explicitPath: '/nonexistent/liboqs_missing.so',
          useCache: false,
        ),
        throwsA(
          isA<LibraryLoadException>()
              .having(
                (e) => e.message,
                'message',
                contains('Environment variable'),
              )
              .having(
                (e) => e.message,
                'message',
                contains('Package-relative paths'),
              ),
        ),
      );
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
  });
}
