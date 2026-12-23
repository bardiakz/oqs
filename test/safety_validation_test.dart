import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:oqs/oqs.dart';
import 'package:test/test.dart';

import 'test_setup.dart';

void main() {
  setUpAll(initTestLibOQS);

  tearDownAll(() {
    LibOQS.cleanup();
  });

  group('Algorithm Validation', () {
    test('invalid algorithm names are rejected before native calls', () {
      expect(() => KEM.create('ML-KEM-768\u0000anything'), throwsArgumentError);
      expect(() => KEM.isSupported('../liboqs'), throwsArgumentError);
      expect(
        () => Signature.create('ML-DSA-65\u0000anything'),
        throwsArgumentError,
      );
      expect(() => Signature.isSupported('../liboqs'), throwsArgumentError);
    });

    test('unsupported KEM create throws LibOQSException', () {
      expect(
        () => KEM.create('NOT-A-REAL-KEM'),
        throwsA(isA<LibOQSException>()),
      );
    });

    test('unsupported Signature create throws LibOQSException', () {
      expect(
        () => Signature.create('NOT-A-REAL-SIG'),
        throwsA(isA<LibOQSException>()),
      );
    });
  });

  group('KEM Safety Checks', () {
    test('operations throw after dispose', () {
      final algorithm = pickKEMAlgorithm(LibOQS.getSupportedKEMAlgorithms());
      final kem = KEM.create(algorithm)!;
      kem.dispose();
      // dispose() must be idempotent.
      expect(() => kem.dispose(), returnsNormally);

      expect(() => kem.generateKeyPair(), throwsA(isA<StateError>()));
      expect(() => kem.publicKeyLength, throwsA(isA<StateError>()));
    });

    test(
      'invalid key material lengths throw LibOQSException with algorithm',
      () {
        final algorithm = pickKEMAlgorithm(LibOQS.getSupportedKEMAlgorithms());
        final kem = KEM.create(algorithm)!;
        final keyPair = kem.generateKeyPair();

        expect(
          () => kem.encapsulate(Uint8List(kem.publicKeyLength - 1)),
          throwsA(
            isA<LibOQSException>().having(
              (e) => e.algorithmName,
              'algorithmName',
              equals(algorithm),
            ),
          ),
        );
        expect(
          () => kem.decapsulate(
            Uint8List(kem.ciphertextLength - 1),
            keyPair.secretKey,
          ),
          throwsA(isA<LibOQSException>()),
        );
        expect(
          () => kem.decapsulate(
            Uint8List(kem.ciphertextLength),
            Uint8List(kem.secretKeyLength - 1),
          ),
          throwsA(isA<LibOQSException>()),
        );

        keyPair.dispose();
        kem.dispose();
      },
    );
  });

  group('Signature Safety Checks', () {
    test('operations throw after dispose', () {
      final algorithm = pickSignatureAlgorithm(
        LibOQS.getSupportedSignatureAlgorithms(),
      );
      final sig = Signature.create(algorithm);
      sig.dispose();
      // dispose() must be idempotent.
      expect(() => sig.dispose(), returnsNormally);

      expect(() => sig.generateKeyPair(), throwsA(isA<StateError>()));
      expect(() => sig.publicKeyLength, throwsA(isA<StateError>()));
    });

    test('invalid key lengths throw LibOQSException with algorithm', () {
      final algorithm = pickSignatureAlgorithm(
        LibOQS.getSupportedSignatureAlgorithms(),
      );
      final sig = Signature.create(algorithm);
      final keyPair = sig.generateKeyPair();
      final msg = Uint8List.fromList('validation'.codeUnits);

      expect(
        () => sig.sign(msg, Uint8List(sig.secretKeyLength - 1)),
        throwsA(
          isA<LibOQSException>().having(
            (e) => e.algorithmName,
            'algorithmName',
            equals(algorithm),
          ),
        ),
      );
      final signature = sig.sign(msg, keyPair.secretKey);
      expect(
        () => sig.verify(msg, signature, Uint8List(sig.publicKeyLength - 1)),
        throwsA(
          isA<LibOQSException>().having(
            (e) => e.algorithmName,
            'algorithmName',
            equals(algorithm),
          ),
        ),
      );

      keyPair.dispose();
      sig.dispose();
    });

    test('oversized signature verify returns false without throwing', () {
      final algorithm = pickSignatureAlgorithm(
        LibOQS.getSupportedSignatureAlgorithms(),
      );
      final sig = Signature.create(algorithm);
      final keyPair = sig.generateKeyPair();
      final msg = Uint8List.fromList('oversized'.codeUnits);

      expect(
        sig.verify(
          msg,
          Uint8List(sig.maxSignatureLength + 1),
          keyPair.publicKey,
        ),
        isFalse,
      );

      keyPair.dispose();
      sig.dispose();
    });

    test('verification fails on tampered signature', () {
      final algorithm = pickSignatureAlgorithm(
        LibOQS.getSupportedSignatureAlgorithms(),
      );
      final sig = Signature.create(algorithm);
      final keyPair = sig.generateKeyPair();
      final msg = Uint8List.fromList('hello quantum'.codeUnits);
      final signature = sig.sign(msg, keyPair.secretKey);

      signature[0] ^= 0x01;
      final valid = sig.verify(msg, signature, keyPair.publicKey);
      expect(valid, isFalse);

      sig.dispose();
    });

    test('empty message sign and verify round-trip', () {
      final algorithm = pickSignatureAlgorithm(
        LibOQS.getSupportedSignatureAlgorithms(),
      );
      final sig = Signature.create(algorithm);
      final keyPair = sig.generateKeyPair();

      // liboqs accepts zero-length messages; the wrapper must not throw.
      final signature = sig.sign(Uint8List(0), keyPair.secretKey);
      expect(signature, isNotEmpty);
      expect(sig.verify(Uint8List(0), signature, keyPair.publicKey), isTrue);

      // Tampered signature over an empty message must be rejected.
      signature[0] ^= 0x01;
      expect(sig.verify(Uint8List(0), signature, keyPair.publicKey), isFalse);

      sig.dispose();
    });

    test('empty signature verify returns false instead of throwing', () {
      final algorithm = pickSignatureAlgorithm(
        LibOQS.getSupportedSignatureAlgorithms(),
      );
      final sig = Signature.create(algorithm);
      final keyPair = sig.generateKeyPair();
      final msg = Uint8List.fromList('hello quantum'.codeUnits);

      expect(sig.verify(msg, Uint8List(0), keyPair.publicKey), isFalse);

      sig.dispose();
    });

    test('ML-DSA External-mu signs and verifies 64-byte mu when enabled', () {
      final enabled = LibOQS.getSupportedSignatureAlgorithms();
      final extMuAlg = [
        'ML-DSA-44-extmu',
        'ML-DSA-65-extmu',
        'ML-DSA-87-extmu',
      ].firstWhere(enabled.contains, orElse: () => '');
      if (extMuAlg.isEmpty) {
        markTestSkipped('No ML-DSA-*-extmu variant is enabled');
        return;
      }

      final sig = Signature.create(extMuAlg);
      try {
        final keyPair = sig.generateKeyPair();
        final mu = Uint8List.fromList(List.generate(64, (i) => i));
        final signature = sig.sign(mu, keyPair.secretKey);
        expect(sig.verify(mu, signature, keyPair.publicKey), isTrue);

        final wrongMu = Uint8List.fromList(mu);
        wrongMu[0] ^= 0x01;
        expect(sig.verify(wrongMu, signature, keyPair.publicKey), isFalse);

        expect(
          () => sig.sign(Uint8List(32), keyPair.secretKey),
          throwsA(isA<LibOQSException>()),
        );
        keyPair.dispose();
      } finally {
        sig.dispose();
      }
    });

    test('NIST round 3 signature families round-trip when enabled', () {
      final enabled = LibOQS.getSupportedSignatureAlgorithms();
      const prefixes = [
        'SQIsign-',
        'SDitH3-',
        'QRUOV-',
        'FAEST-',
        'mqom3_',
        'SNOVA_',
      ];
      final msg = Uint8List.fromList('round 3 check'.codeUnits);
      var testedAny = false;
      for (final prefix in prefixes) {
        final alg = enabled.firstWhere(
          (name) => name.startsWith(prefix),
          orElse: () => '',
        );
        if (alg.isEmpty) continue;
        testedAny = true;

        final sig = Signature.create(alg);
        try {
          final keyPair = sig.generateKeyPair();
          final signature = sig.sign(msg, keyPair.secretKey);
          expect(
            sig.verify(msg, signature, keyPair.publicKey),
            isTrue,
            reason: '$alg failed round-trip verification',
          );
          keyPair.dispose();
        } finally {
          sig.dispose();
        }
      }
      if (!testedAny) {
        markTestSkipped('No NIST round 3 signature families are enabled');
      }
    });
  });

  group('Random API Contracts', () {
    test('generateBytes validates bounds and returns requested length', () {
      final bytes = OQSRandom.generateBytes(32);
      expect(bytes.length, equals(32));

      expect(() => OQSRandom.generateBytes(0), throwsArgumentError);
      expect(
        () => OQSRandom.generateBytes(1024 * 1024 + 1),
        throwsArgumentError,
      );
    });

    test('generateSeed validates bounds', () {
      expect(OQSRandom.generateSeed().length, equals(32));
      expect(OQSRandom.generateSeed(16).length, equals(16));
      expect(OQSRandom.generateSeed(64).length, equals(64));

      expect(() => OQSRandom.generateSeed(15), throwsArgumentError);
      expect(() => OQSRandom.generateSeed(65), throwsArgumentError);
    });

    test('generateInt validates range and stays in bounds', () {
      for (int i = 0; i < 50; i++) {
        final n = OQSRandom.generateInt(3, 9);
        expect(n, inInclusiveRange(3, 8));
      }
      expect(() => OQSRandom.generateInt(5, 5), throwsArgumentError);
      expect(() => OQSRandom.generateInt(7, 3), throwsArgumentError);
    });

    test('generateInt rejects ranges that would overflow 64-bit caps', () {
      // Ranges needing 8 bytes made 1 << 64 wrap to 0 and hang forever.
      expect(
        () => OQSRandom.generateInt(0, 9223372036854775807),
        throwsArgumentError,
      );
      expect(() => OQSRandom.generateInt(-1, 0), returnsNormally);
    });

    test('utility extensions return sane values', () {
      final value = OQSRandomExtensions.generateDouble();
      expect(value, inInclusiveRange(0.0, 1.0));

      final list = [1, 2, 3, 4, 5];
      OQSRandomExtensions.shuffleList(list);
      expect(list.toSet(), equals({1, 2, 3, 4, 5}));
    });

    test('switchAlgorithm validates input', () {
      expect(() => OQSRandom.switchAlgorithm(''), throwsArgumentError);
    });
  });

  group('Heap Hygiene', () {
    test('KEMKeyPair dispose zeros out memory', () {
      final kp = KEMKeyPair(
        publicKey: Uint8List.fromList([1, 2, 3]),
        secretKey: Uint8List.fromList([4, 5, 6]),
      );
      kp.dispose();
      expect(kp.publicKey, equals(Uint8List.fromList([0, 0, 0])));
      expect(kp.secretKey, equals(Uint8List.fromList([0, 0, 0])));
    });

    test('SignatureKeyPair dispose zeros out memory', () {
      final kp = SignatureKeyPair(
        publicKey: Uint8List.fromList([1, 2, 3]),
        secretKey: Uint8List.fromList([4, 5, 6]),
      );
      kp.dispose();
      expect(kp.publicKey, equals(Uint8List.fromList([0, 0, 0])));
      expect(kp.secretKey, equals(Uint8List.fromList([0, 0, 0])));
    });

    test('KEMEncapsulationResult dispose zeros out memory', () {
      final res = KEMEncapsulationResult(
        ciphertext: Uint8List.fromList([1, 2, 3]),
        sharedSecret: Uint8List.fromList([4, 5, 6]),
      );
      res.dispose();
      expect(res.ciphertext, equals(Uint8List.fromList([0, 0, 0])));
      expect(res.sharedSecret, equals(Uint8List.fromList([0, 0, 0])));
    });
  });

  group('Constant-Time Comparison (OQS_MEM_secure_bcmp)', () {
    test('LibOQS.secureCompare behaves correctly', () {
      final a = Uint8List.fromList([1, 2, 3, 4, 5]);
      final b = Uint8List.fromList([1, 2, 3, 4, 5]);
      final c = Uint8List.fromList([1, 2, 3, 4, 6]);
      final d = Uint8List.fromList([1, 2, 3, 4]);

      expect(LibOQS.secureCompare(a, a), isTrue);
      expect(LibOQS.secureCompare(a, b), isTrue);
      expect(LibOQS.secureCompare(a, c), isFalse);
      expect(LibOQS.secureCompare(a, d), isFalse);
      expect(LibOQS.secureCompare(Uint8List(0), Uint8List(0)), isTrue);
    });

    test('LibOQSUtils.secureNativeCompare uses OQS_MEM_secure_bcmp', () {
      final p1 = calloc<Uint8>(4);
      final p2 = calloc<Uint8>(4);
      try {
        p1.asTypedList(4).setAll(0, [10, 20, 30, 40]);
        p2.asTypedList(4).setAll(0, [10, 20, 30, 40]);
        expect(
          LibOQSUtils.secureNativeCompare(p1.cast(), p2.cast(), 4),
          isTrue,
        );

        p2.asTypedList(4)[3] = 41;
        expect(
          LibOQSUtils.secureNativeCompare(p1.cast(), p2.cast(), 4),
          isFalse,
        );
        expect(
          LibOQSUtils.secureNativeCompare(p1.cast(), p2.cast(), 0),
          isTrue,
        );
        expect(LibOQSUtils.secureNativeCompare(nullptr, p2.cast(), 4), isFalse);
        expect(
          () => LibOQSUtils.secureNativeCompare(p1.cast(), p2.cast(), -1),
          throwsArgumentError,
        );
      } finally {
        calloc.free(p1);
        calloc.free(p2);
      }
    });
  });

  group('ABI-based Library Loading', () {
    test('LibraryPaths.currentPlatformPath resolves without subprocess', () {
      const paths = LibraryPaths(
        linuxX64: '/test/linux/x64/liboqs.so',
        linuxArm64: '/test/linux/arm64/liboqs.so',
        macOS: '/test/macos/liboqs.dylib',
        windows: '/test/windows/oqs.dll',
      );
      final resolved = paths.currentPlatformPath;
      expect(resolved, isNotNull);
    });

    test('LibraryPaths.fromReleaseArchive maps architectures', () {
      final paths = LibraryPaths.fromReleaseArchive('/fake/root');
      expect(paths.linuxX64, equals('/fake/root/linux/x86_64/liboqs.so'));
      expect(paths.linuxArm64, equals('/fake/root/linux/aarch64/liboqs.so'));
      expect(
        paths.androidArm64,
        equals('/fake/root/android/arm64-v8a/liboqs.so'),
      );
      expect(paths.currentPlatformPath, contains('/fake/root/'));
    });
  });

  group('Context String Signatures (sign_with_ctx_str)', () {
    test(
      'ML-DSA supports context strings and verifies with matching context',
      () {
        final enabled = Signature.getSupportedSignatureAlgorithms();
        final algName = pickSignatureAlgorithm(enabled);
        final sig = Signature.create(algName);

        try {
          if (sig.supportsContextString) {
            final kp = sig.generateKeyPair();
            final message = Uint8List.fromList('test-message'.codeUnits);
            final ctx = Uint8List.fromList('domain-separation-ctx'.codeUnits);
            final otherCtx = Uint8List.fromList('other-domain-ctx'.codeUnits);

            final signature = sig.sign(message, kp.secretKey, context: ctx);
            expect(signature.isNotEmpty, isTrue);

            // Matching context verifies
            expect(
              sig.verify(message, signature, kp.publicKey, context: ctx),
              isTrue,
            );

            // Mismatched context fails
            expect(
              sig.verify(message, signature, kp.publicKey, context: otherCtx),
              isFalse,
            );

            // Null context fails
            expect(sig.verify(message, signature, kp.publicKey), isFalse);
          }
        } finally {
          sig.dispose();
        }
      },
    );

    test(
      'Algorithm without context string support throws on context parameter',
      () {
        final enabled = Signature.getSupportedSignatureAlgorithms();
        final noCtxAlg = enabled.firstWhere((alg) {
          final s = Signature.create(alg);
          final supported = s.supportsContextString;
          s.dispose();
          return !supported;
        }, orElse: () => '');

        if (noCtxAlg.isNotEmpty) {
          final sig = Signature.create(noCtxAlg);
          try {
            final kp = sig.generateKeyPair();
            final message = Uint8List.fromList('test-msg'.codeUnits);
            final ctx = Uint8List.fromList('ctx'.codeUnits);

            expect(
              () => sig.sign(message, kp.secretKey, context: ctx),
              throwsA(isA<LibOQSException>()),
            );
          } finally {
            sig.dispose();
          }
        } else {
          markTestSkipped(
            'All enabled signature algorithms support context strings',
          );
        }
      },
    );
  });
}
