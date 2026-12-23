import 'dart:typed_data';

import 'package:oqs/oqs.dart';
import 'package:test/test.dart';

import 'test_setup.dart';

void main() {
  setUpAll(initTestLibOQS);
  tearDownAll(() {
    LibOQS.cleanup();
  });
  KEM? createFirstSupported(List<String> candidates) {
    for (final algorithm in candidates) {
      if (KEM.isSupported(algorithm)) {
        return KEM.create(algorithm);
      }
    }
    return null;
  }

  KEM? createDeterministicKem() {
    final preferred = ['ML-KEM-768', 'ML-KEM-512', 'ML-KEM-1024'];
    final kem = createFirstSupported(preferred);
    if (kem != null && kem.supportsDeterministicGeneration) {
      return kem;
    }
    kem?.dispose();

    for (final algorithm in LibOQS.getSupportedKEMAlgorithms()) {
      final candidate = KEM.create(algorithm)!;
      if (candidate.supportsDeterministicGeneration) {
        return candidate;
      }
      candidate.dispose();
    }

    return null;
  }

  group('KEM Deterministic Key Generation', () {
    test('reports deterministic support metadata correctly', () {
      final kem = createFirstSupported(['ML-KEM-768', 'ML-KEM-512']);
      if (kem == null) {
        markTestSkipped('Neither ML-KEM-768 nor ML-KEM-512 is enabled');
        return;
      }

      if (kem.supportsDeterministicGeneration) {
        expect(kem.seedLength, isNotNull);
        expect(kem.seedLength!, greaterThan(0));
      } else {
        expect(kem.seedLength == null || kem.seedLength == 0, isTrue);
      }

      kem.dispose();
    });

    test('same seed produces identical keys', () {
      final kem = createDeterministicKem();
      if (kem == null) {
        markTestSkipped('No KEM supporting deterministic keygen is enabled');
        return;
      }

      final seed = Uint8List.fromList(
        List.generate(kem.seedLength!, (i) => i % 256),
      );
      final keyPair1 = kem.generateKeyPairDerand(seed);
      final keyPair2 = kem.generateKeyPairDerand(seed);

      expect(keyPair1.publicKey, equals(keyPair2.publicKey));
      expect(keyPair1.secretKey, equals(keyPair2.secretKey));

      keyPair1.dispose();
      keyPair2.dispose();
      kem.dispose();
    });

    test('different seeds produce different keys', () {
      final kem = createDeterministicKem();
      if (kem == null) {
        markTestSkipped('No KEM supporting deterministic keygen is enabled');
        return;
      }

      final seed1 = Uint8List.fromList(
        List.generate(kem.seedLength!, (i) => i % 256),
      );
      final seed2 = Uint8List.fromList(
        List.generate(kem.seedLength!, (i) => (i + 17) % 256),
      );

      final keyPair1 = kem.generateKeyPairDerand(seed1);
      final keyPair2 = kem.generateKeyPairDerand(seed2);

      expect(keyPair1.publicKey, isNot(equals(keyPair2.publicKey)));
      expect(keyPair1.secretKey, isNot(equals(keyPair2.secretKey)));

      keyPair1.dispose();
      keyPair2.dispose();
      kem.dispose();
    });

    test('invalid seed length throws', () {
      final kem = createDeterministicKem();
      if (kem == null) {
        markTestSkipped('No KEM supporting deterministic keygen is enabled');
        return;
      }

      expect(
        () => kem.generateKeyPairDerand(Uint8List(1)),
        throwsA(isA<LibOQSException>()),
      );

      kem.dispose();
    });

    test('deterministic keys are valid for encapsulation/decapsulation', () {
      final kem = createDeterministicKem();
      if (kem == null) {
        markTestSkipped('No KEM supporting deterministic keygen is enabled');
        return;
      }

      final seed = Uint8List.fromList(
        List.generate(kem.seedLength!, (i) => (i * 7 + 13) % 256),
      );
      final keyPair = kem.generateKeyPairDerand(seed);

      final encapsulated = kem.encapsulate(keyPair.publicKey);
      final decapsulated = kem.decapsulate(
        encapsulated.ciphertext,
        keyPair.secretKey,
      );

      expect(decapsulated, equals(encapsulated.sharedSecret));
      decapsulated.fillRange(0, decapsulated.length, 0);
      encapsulated.dispose();
      keyPair.dispose();
      kem.dispose();
    });
  });

  group('KEM Deterministic Encapsulation', () {
    KEM? createDeterministicEncapsKem() {
      final preferred = ['ML-KEM-768', 'ML-KEM-512', 'ML-KEM-1024'];
      final kem = createFirstSupported(preferred);
      if (kem != null && kem.supportsDeterministicEncapsulation) {
        return kem;
      }
      kem?.dispose();

      for (final algorithm in LibOQS.getSupportedKEMAlgorithms()) {
        final candidate = KEM.create(algorithm)!;
        if (candidate.supportsDeterministicEncapsulation) {
          return candidate;
        }
        candidate.dispose();
      }
      return null;
    }

    test('reports deterministic encapsulation metadata correctly', () {
      final kem = createFirstSupported(['ML-KEM-768', 'ML-KEM-512']);
      if (kem == null) {
        markTestSkipped('Neither ML-KEM-768 nor ML-KEM-512 is enabled');
        return;
      }

      if (kem.supportsDeterministicEncapsulation) {
        expect(kem.encapsSeedLength, isNotNull);
        expect(kem.encapsSeedLength!, greaterThan(0));
      } else {
        expect(
          kem.encapsSeedLength == null || kem.encapsSeedLength == 0,
          isTrue,
        );
      }
      kem.dispose();
    });

    test(
      'same seed produces identical ciphertext and shared secret and decapsulates',
      () {
        final kem = createDeterministicEncapsKem();
        if (kem == null) {
          markTestSkipped('No KEM supporting deterministic encaps is enabled');
          return;
        }

        final keyPair = kem.generateKeyPair();
        final seed1 = Uint8List.fromList(
          List.generate(kem.encapsSeedLength!, (i) => (i * 3 + 5) % 256),
        );
        final seed2 = Uint8List.fromList(
          List.generate(kem.encapsSeedLength!, (i) => (i * 3 + 19) % 256),
        );

        final enc1 = kem.encapsulateDerand(keyPair.publicKey, seed1);
        final enc2 = kem.encapsulateDerand(keyPair.publicKey, seed1);
        final enc3 = kem.encapsulateDerand(keyPair.publicKey, seed2);

        expect(LibOQS.secureCompare(enc1.ciphertext, enc2.ciphertext), isTrue);
        expect(
          LibOQS.secureCompare(enc1.sharedSecret, enc2.sharedSecret),
          isTrue,
        );
        expect(LibOQS.secureCompare(enc1.ciphertext, enc3.ciphertext), isFalse);
        expect(
          LibOQS.secureCompare(enc1.sharedSecret, enc3.sharedSecret),
          isFalse,
        );

        final decapsulated = kem.decapsulate(
          enc1.ciphertext,
          keyPair.secretKey,
        );
        expect(LibOQS.secureCompare(decapsulated, enc1.sharedSecret), isTrue);

        enc1.dispose();
        enc2.dispose();
        enc3.dispose();
        keyPair.dispose();
        kem.dispose();
      },
    );

    test('invalid public key or seed length throws LibOQSException', () {
      final kem = createDeterministicEncapsKem();
      if (kem == null) {
        markTestSkipped('No KEM supporting deterministic encaps is enabled');
        return;
      }

      final keyPair = kem.generateKeyPair();
      final validSeed = Uint8List(kem.encapsSeedLength!);

      expect(
        () => kem.encapsulateDerand(
          Uint8List(kem.publicKeyLength - 1),
          validSeed,
        ),
        throwsA(isA<LibOQSException>()),
      );
      expect(
        () => kem.encapsulateDerand(keyPair.publicKey, Uint8List(1)),
        throwsA(isA<LibOQSException>()),
      );

      keyPair.dispose();
      kem.dispose();
    });
  });
}
