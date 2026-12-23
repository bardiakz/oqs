import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:oqs/src/bindings/liboqs_bindings.dart';
import 'package:oqs/src/oqs_base.dart';

final Finalizer<Pointer<OQS_KEM>> _kemFinalizer = Finalizer(
  (ptr) => LibOQSBase.bindings.OQS_KEM_free(ptr),
);

/// Key Encapsulation Mechanism (KEM) implementation
class KEM {
  late final Pointer<OQS_KEM> _kemPtr;
  final String algorithmName;

  bool _disposed = false;

  KEM._(this._kemPtr, this.algorithmName) {
    _kemFinalizer.attach(this, _kemPtr, detach: this);
  }

  void _checkDisposed() {
    if (_disposed) {
      throw StateError('KEM instance has been disposed');
    }
  }

  String get algorithmVersion {
    _checkDisposed();
    final versionPtr = _kemPtr.ref.alg_version;
    if (versionPtr == nullptr) return '';
    return versionPtr.cast<Utf8>().toDartString();
  }

  int get claimedNistLevel {
    _checkDisposed();
    return _kemPtr.ref.claimed_nist_level;
  }

  bool get isIndCcaSecure {
    _checkDisposed();
    return _kemPtr.ref.ind_cca;
  }

  /// Prints supported KEM algorithms enabled in the loaded `liboqs` build.
  static void printSupportedKemAlgorithms() {
    print('Supported KEMs:');
    for (final kemName in getSupportedKemAlgorithms()) {
      print('- $kemName');
    }
  }

  /// Returns the list of enabled KEM algorithm names reported by `liboqs`.
  static List<String> getSupportedKemAlgorithms() {
    LibOQSBase.init();
    final kemCount = LibOQSBase.bindings.OQS_KEM_alg_count();
    final List<String> supportedKems = [];

    for (int i = 0; i < kemCount; i++) {
      final kemNamePtr = LibOQSBase.bindings.OQS_KEM_alg_identifier(i);
      if (kemNamePtr != nullptr) {
        final kemName = kemNamePtr.cast<Utf8>().toDartString();
        final isEnabled = LibOQSBase.bindings.OQS_KEM_alg_is_enabled(
          kemNamePtr,
        );
        if (isEnabled == 1) {
          supportedKems.add(kemName);
        }
      }
    }
    return supportedKems;
  }

  /// Create a new KEM instance with the specified algorithm.
  ///
  /// Throws [LibOQSException] if the algorithm is not supported or enabled.
  /// Note: The return type remains nullable (`KEM?`) in `5.x` for backward
  /// compatibility, though this method never returns `null` (planned to become
  /// non-nullable `KEM` in `6.0.0`).
  static KEM? create(String algorithmName) {
    LibOQSUtils.validateAlgorithmName(algorithmName);
    LibOQSBase.init(); // Auto-initialize

    final namePtr = algorithmName.toNativeUtf8();
    try {
      final kemPtr = LibOQSBase.bindings.OQS_KEM_new(namePtr.cast());
      if (kemPtr == nullptr) {
        throw LibOQSException(
          'Failed to create KEM instance. Algorithm may not be supported or enabled.',
          null,
          algorithmName,
        );
      }
      return KEM._(kemPtr.cast<OQS_KEM>(), algorithmName);
    } finally {
      LibOQSUtils.freePointer(namePtr);
    }
  }

  /// Check if a KEM algorithm is supported
  static bool isSupported(String algorithmName) {
    LibOQSUtils.validateAlgorithmName(algorithmName);
    LibOQSBase.init();

    final namePtr = algorithmName.toNativeUtf8();
    try {
      return LibOQSBase.bindings.OQS_KEM_alg_is_enabled(namePtr.cast()) == 1;
    } finally {
      calloc.free(namePtr);
    }
  }

  /// Get hard coded list of supported KEM algorithms
  @Deprecated('Use getSupportedKemAlgorithms() directly')
  static List<String> getSupportedKemAlgorithmsHardCodedList() {
    return getSupportedKemAlgorithms();
  }

  /// Get the public key length for this KEM
  int get publicKeyLength {
    _checkDisposed();
    return _kemPtr.ref.length_public_key;
  }

  /// Get the secret key length for this KEM
  int get secretKeyLength {
    _checkDisposed();
    return _kemPtr.ref.length_secret_key;
  }

  /// Get the ciphertext length for this KEM
  int get ciphertextLength {
    _checkDisposed();
    return _kemPtr.ref.length_ciphertext;
  }

  /// Get the shared secret length for this KEM
  int get sharedSecretLength {
    _checkDisposed();
    return _kemPtr.ref.length_shared_secret;
  }

  /// Get the seed length required for deterministic key generation
  int? get seedLength {
    _checkDisposed();
    final length = _kemPtr.ref.length_keypair_seed;
    return length > 0 ? length : null;
  }

  /// Check if this KEM supports deterministic key generation
  bool get supportsDeterministicGeneration {
    _checkDisposed();
    return _kemPtr.ref.keypair_derand != nullptr && seedLength != null;
  }

  /// Get the seed length required for deterministic encapsulation
  int? get encapsSeedLength {
    _checkDisposed();
    final length = _kemPtr.ref.length_encaps_seed;
    return length > 0 ? length : null;
  }

  /// Check if this KEM supports deterministic encapsulation
  bool get supportsDeterministicEncapsulation {
    _checkDisposed();
    return _kemPtr.ref.encaps_derand != nullptr && encapsSeedLength != null;
  }

  /// Generate a key pair deterministically from a seed
  ///
  /// The [seed] must be exactly [seedLength] bytes long. Returns a [KEMKeyPair]
  /// containing the generated public and secret keys. Throws [LibOQSException]
  /// if the algorithm doesn't support deterministic generation or if the seed
  /// length is invalid.
  KEMKeyPair generateKeyPairDerand(Uint8List seed) {
    _checkDisposed();

    if (!supportsDeterministicGeneration) {
      throw LibOQSException(
        'Algorithm $algorithmName does not support deterministic key generation',
        null,
        algorithmName,
      );
    }

    final requiredSeedLength = seedLength;
    if (requiredSeedLength == null) {
      throw LibOQSException(
        'Cannot determine required seed length for $algorithmName',
        null,
        algorithmName,
      );
    }

    if (seed.length != requiredSeedLength) {
      throw LibOQSException(
        'Invalid seed length: expected $requiredSeedLength, got ${seed.length}',
        null,
        algorithmName,
      );
    }

    Pointer<Uint8>? publicKey;
    Pointer<Uint8>? secretKey;
    Pointer<Uint8>? seedPtr;

    try {
      publicKey = LibOQSUtils.allocateBytes(publicKeyLength);
      secretKey = LibOQSUtils.allocateBytes(secretKeyLength);
      seedPtr = LibOQSUtils.uint8ListToPointer(seed);

      final status = LibOQSBase.bindings.OQS_KEM_keypair_derand(
        _kemPtr,
        publicKey,
        secretKey,
        seedPtr,
      );
      if (status != OQS_STATUS.OQS_SUCCESS) {
        throw LibOQSException(
          'Failed to generate deterministic key pair',
          status.value,
          algorithmName,
        );
      }

      return KEMKeyPair(
        publicKey: LibOQSUtils.pointerToUint8List(publicKey, publicKeyLength),
        secretKey: LibOQSUtils.pointerToUint8List(secretKey, secretKeyLength),
      );
    } finally {
      LibOQSUtils.freePointer(publicKey);
      LibOQSUtils.freeSecure(secretKey, secretKeyLength);
      LibOQSUtils.freeSecure(seedPtr, seed.length);
    }
  }

  /// Generate a key pair
  KEMKeyPair generateKeyPair() {
    _checkDisposed();
    Pointer<Uint8>? publicKey;
    Pointer<Uint8>? secretKey;

    try {
      publicKey = LibOQSUtils.allocateBytes(publicKeyLength);
      secretKey = LibOQSUtils.allocateBytes(secretKeyLength);

      final status = LibOQSBase.bindings.OQS_KEM_keypair(
        _kemPtr,
        publicKey,
        secretKey,
      );
      if (status != OQS_STATUS.OQS_SUCCESS) {
        throw LibOQSException(
          'Failed to generate key pair',
          status.value,
          algorithmName,
        );
      }

      return KEMKeyPair(
        publicKey: LibOQSUtils.pointerToUint8List(publicKey, publicKeyLength),
        secretKey: LibOQSUtils.pointerToUint8List(secretKey, secretKeyLength),
      );
    } finally {
      LibOQSUtils.freePointer(publicKey);
      LibOQSUtils.freeSecure(secretKey, secretKeyLength);
    }
  }

  /// Encapsulate a shared secret using the public key
  KEMEncapsulationResult encapsulate(Uint8List publicKey) {
    _checkDisposed();
    if (publicKey.length != publicKeyLength) {
      throw LibOQSException(
        'Invalid public key length: expected $publicKeyLength, got ${publicKey.length}',
        null,
        algorithmName,
      );
    }

    Pointer<Uint8>? ciphertext;
    Pointer<Uint8>? sharedSecret;
    Pointer<Uint8>? publicKeyPtr;

    try {
      ciphertext = LibOQSUtils.allocateBytes(ciphertextLength);
      sharedSecret = LibOQSUtils.allocateBytes(sharedSecretLength);
      publicKeyPtr = LibOQSUtils.uint8ListToPointer(publicKey);

      final status = LibOQSBase.bindings.OQS_KEM_encaps(
        _kemPtr,
        ciphertext,
        sharedSecret,
        publicKeyPtr,
      );
      if (status != OQS_STATUS.OQS_SUCCESS) {
        throw LibOQSException(
          'Failed to encapsulate',
          status.value,
          algorithmName,
        );
      }

      return KEMEncapsulationResult(
        ciphertext: LibOQSUtils.pointerToUint8List(
          ciphertext,
          ciphertextLength,
        ),
        sharedSecret: LibOQSUtils.pointerToUint8List(
          sharedSecret,
          sharedSecretLength,
        ),
      );
    } finally {
      LibOQSUtils.freePointer(ciphertext);
      LibOQSUtils.freeSecure(sharedSecret, sharedSecretLength);
      LibOQSUtils.freePointer(publicKeyPtr);
    }
  }

  /// Encapsulate a shared secret deterministically using [publicKey] and [seed].
  ///
  /// The [seed] must be exactly [encapsSeedLength] bytes long. Throws
  /// [LibOQSException] if the algorithm does not support deterministic
  /// encapsulation or if [publicKey] or [seed] lengths are invalid.
  ///
  /// **Security warning:** Intended for NIST Known Answer Tests (KATs),
  /// reproducible testing, or protocols that supply fresh high-entropy seeds.
  /// Reusing a [seed] with the same [publicKey] produces the exact same
  /// ciphertext and shared secret.
  KEMEncapsulationResult encapsulateDerand(
    Uint8List publicKey,
    Uint8List seed,
  ) {
    _checkDisposed();

    if (!supportsDeterministicEncapsulation) {
      throw LibOQSException(
        'Algorithm $algorithmName does not support deterministic encapsulation',
        null,
        algorithmName,
      );
    }

    final requiredSeedLength = encapsSeedLength;
    if (requiredSeedLength == null) {
      throw LibOQSException(
        'Cannot determine required encapsulation seed length for $algorithmName',
        null,
        algorithmName,
      );
    }

    if (publicKey.length != publicKeyLength) {
      throw LibOQSException(
        'Invalid public key length: expected $publicKeyLength, got ${publicKey.length}',
        null,
        algorithmName,
      );
    }

    if (seed.length != requiredSeedLength) {
      throw LibOQSException(
        'Invalid seed length: expected $requiredSeedLength, got ${seed.length}',
        null,
        algorithmName,
      );
    }

    Pointer<Uint8>? ciphertext;
    Pointer<Uint8>? sharedSecret;
    Pointer<Uint8>? publicKeyPtr;
    Pointer<Uint8>? seedPtr;

    try {
      ciphertext = LibOQSUtils.allocateBytes(ciphertextLength);
      sharedSecret = LibOQSUtils.allocateBytes(sharedSecretLength);
      publicKeyPtr = LibOQSUtils.uint8ListToPointer(publicKey);
      seedPtr = LibOQSUtils.uint8ListToPointer(seed);

      final status = LibOQSBase.bindings.OQS_KEM_encaps_derand(
        _kemPtr,
        ciphertext,
        sharedSecret,
        publicKeyPtr,
        seedPtr,
      );
      if (status != OQS_STATUS.OQS_SUCCESS) {
        throw LibOQSException(
          'Failed to deterministically encapsulate',
          status.value,
          algorithmName,
        );
      }

      return KEMEncapsulationResult(
        ciphertext: LibOQSUtils.pointerToUint8List(
          ciphertext,
          ciphertextLength,
        ),
        sharedSecret: LibOQSUtils.pointerToUint8List(
          sharedSecret,
          sharedSecretLength,
        ),
      );
    } finally {
      LibOQSUtils.freePointer(ciphertext);
      LibOQSUtils.freeSecure(sharedSecret, sharedSecretLength);
      LibOQSUtils.freePointer(publicKeyPtr);
      LibOQSUtils.freeSecure(seedPtr, seed.length);
    }
  }

  /// Decapsulate a shared secret using the secret key
  Uint8List decapsulate(Uint8List ciphertext, Uint8List secretKey) {
    _checkDisposed();
    if (ciphertext.length != ciphertextLength) {
      throw LibOQSException(
        'Invalid ciphertext length: expected $ciphertextLength, got ${ciphertext.length}',
        null,
        algorithmName,
      );
    }
    if (secretKey.length != secretKeyLength) {
      throw LibOQSException(
        'Invalid secret key length: expected $secretKeyLength, got ${secretKey.length}',
        null,
        algorithmName,
      );
    }

    Pointer<Uint8>? sharedSecret;
    Pointer<Uint8>? ciphertextPtr;
    Pointer<Uint8>? secretKeyPtr;

    try {
      sharedSecret = LibOQSUtils.allocateBytes(sharedSecretLength);
      ciphertextPtr = LibOQSUtils.uint8ListToPointer(ciphertext);
      secretKeyPtr = LibOQSUtils.uint8ListToPointer(secretKey);

      final status = LibOQSBase.bindings.OQS_KEM_decaps(
        _kemPtr,
        sharedSecret,
        ciphertextPtr,
        secretKeyPtr,
      );
      if (status != OQS_STATUS.OQS_SUCCESS) {
        throw LibOQSException(
          'Failed to decapsulate',
          status.value,
          algorithmName,
        );
      }

      return LibOQSUtils.pointerToUint8List(sharedSecret, sharedSecretLength);
    } finally {
      LibOQSUtils.freeSecure(sharedSecret, sharedSecretLength);
      LibOQSUtils.freePointer(ciphertextPtr);
      LibOQSUtils.freeSecure(secretKeyPtr, secretKey.length);
    }
  }

  /// Clean up resources
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      _kemFinalizer.detach(this);
      LibOQSBase.bindings.OQS_KEM_free(_kemPtr);
    }
  }
}

/// KEM key pair
class KEMKeyPair {
  final Uint8List publicKey;
  final Uint8List secretKey;

  const KEMKeyPair({required this.publicKey, required this.secretKey});

  /// Wipes the key material from the Dart heap.
  /// Note: This does not guarantee security due to GC movement,
  /// but is a best-effort cleanup.
  void dispose() {
    publicKey.fillRange(0, publicKey.length, 0);
    secretKey.fillRange(0, secretKey.length, 0);
  }

  /// Returns all Uint8List properties as base64 encoded strings.
  ///
  /// **Security note:** Dart [String] objects are immutable and cannot be
  /// zeroed by [dispose]. Avoid calling this on secret keys in production
  /// unless serialization is strictly required.
  Map<String, String> toStrings() {
    return {
      'publicKey': base64Encode(publicKey),
      'secretKey': base64Encode(secretKey),
    };
  }

  /// Alternative method that returns properties as hex strings.
  ///
  /// **Security note:** Dart [String] objects are immutable and cannot be
  /// zeroed by [dispose]. Avoid calling this on secret keys in production
  /// unless serialization is strictly required.
  Map<String, String> toHexStrings() {
    return {
      'publicKey': _bytesToHex(publicKey),
      'secretKey': _bytesToHex(secretKey),
    };
  }
}

/// KEM encapsulation result
class KEMEncapsulationResult {
  final Uint8List ciphertext;
  final Uint8List sharedSecret;

  const KEMEncapsulationResult({
    required this.ciphertext,
    required this.sharedSecret,
  });

  /// Wipes the shared secret and ciphertext from the Dart heap.
  void dispose() {
    ciphertext.fillRange(0, ciphertext.length, 0);
    sharedSecret.fillRange(0, sharedSecret.length, 0);
  }

  /// Returns all Uint8List properties as base64 encoded strings.
  ///
  /// **Security note:** Dart [String] objects are immutable and cannot be
  /// zeroed by [dispose]. Avoid calling this on shared secrets in production
  /// unless serialization is strictly required.
  Map<String, String> toStrings() {
    return {
      'ciphertext': base64Encode(ciphertext),
      'sharedSecret': base64Encode(sharedSecret),
    };
  }

  /// Alternative method that returns properties as hex strings.
  ///
  /// **Security note:** Dart [String] objects are immutable and cannot be
  /// zeroed by [dispose]. Avoid calling this on shared secrets in production
  /// unless serialization is strictly required.
  Map<String, String> toHexStrings() {
    return {
      'ciphertext': _bytesToHex(ciphertext),
      'sharedSecret': _bytesToHex(sharedSecret),
    };
  }
}

const _hexCodeUnits = [
  0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, // 0-7
  0x38, 0x39, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, // 8-f
];

String _bytesToHex(Uint8List bytes) {
  final codes = Uint8List(bytes.length * 2);
  try {
    for (var i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      codes[i * 2] = _hexCodeUnits[b >> 4];
      codes[i * 2 + 1] = _hexCodeUnits[b & 0x0f];
    }
    return String.fromCharCodes(codes);
  } finally {
    codes.fillRange(0, codes.length, 0);
  }
}
