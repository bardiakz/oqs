import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:oqs/src/bindings/liboqs_bindings.dart';
import 'package:oqs/src/oqs_base.dart';

final Finalizer<Pointer<OQS_SIG>> _sigFinalizer = Finalizer(
  (ptr) => LibOQSBase.bindings.OQS_SIG_free(ptr),
);

/// Digital Signature implementation
class Signature {
  late final Pointer<OQS_SIG> _sigPtr;
  final String algorithmName;

  bool _disposed = false;

  Signature._(this._sigPtr, this.algorithmName) {
    _sigFinalizer.attach(this, _sigPtr, detach: this);
  }
  void _checkDisposed() {
    if (_disposed) {
      throw StateError('Signature instance has been disposed');
    }
  }

  String get algorithmVersion {
    _checkDisposed();
    final versionPtr = _sigPtr.ref.alg_version;
    if (versionPtr == nullptr) return '';
    return versionPtr.cast<Utf8>().toDartString();
  }

  int get claimedNistLevel {
    _checkDisposed();
    return _sigPtr.ref.claimed_nist_level;
  }

  bool get isEufCmaSecure {
    _checkDisposed();
    return _sigPtr.ref.euf_cma;
  }

  /// Whether this signature algorithm offers SUF-CMA (strong unforgeability
  /// under chosen message attacks) security.
  bool get isSufCmaSecure {
    _checkDisposed();
    return _sigPtr.ref.suf_cma;
  }

  /// Whether this signature algorithm supports signing with a context string.
  bool get supportsContextString {
    _checkDisposed();
    return _sigPtr.ref.sig_with_ctx_support;
  }

  /// Prints supported signature algorithms enabled in the loaded `liboqs` build.
  static void printSupportedSignatureAlgorithms() {
    print('\nSupported Signatures:');
    for (final sigName in getSupportedSignatureAlgorithms()) {
      print('- $sigName');
    }
  }

  /// Returns the list of enabled signature algorithm names reported by `liboqs`.
  static List<String> getSupportedSignatureAlgorithms() {
    LibOQSBase.init();
    final sigCount = LibOQSBase.bindings.OQS_SIG_alg_count();
    final List<String> supportedSigs = [];

    for (int i = 0; i < sigCount; i++) {
      final sigNamePtr = LibOQSBase.bindings.OQS_SIG_alg_identifier(i);
      if (sigNamePtr != nullptr) {
        final sigName = sigNamePtr.cast<Utf8>().toDartString();
        final isEnabled = LibOQSBase.bindings.OQS_SIG_alg_is_enabled(
          sigNamePtr,
        );
        if (isEnabled == 1) {
          supportedSigs.add(sigName);
        }
      }
    }

    return supportedSigs;
  }

  /// Create a new Signature instance with the specified algorithm
  static Signature create(String algorithmName) {
    LibOQSUtils.validateAlgorithmName(algorithmName);
    LibOQSBase.init(); // Ensure LibOQS is initialized

    final namePtr = algorithmName.toNativeUtf8();
    try {
      final sigPtr = LibOQSBase.bindings.OQS_SIG_new(namePtr.cast());
      if (sigPtr == nullptr) {
        throw LibOQSException(
          'Failed to create Signature instance. Algorithm may not be supported or enabled.',
          null,
          algorithmName,
        );
      }
      return Signature._(sigPtr.cast<OQS_SIG>(), algorithmName);
    } finally {
      LibOQSUtils.freePointer(namePtr);
    }
  }

  /// Check if a signature algorithm is supported
  static bool isSupported(String algorithmName) {
    LibOQSUtils.validateAlgorithmName(algorithmName);
    LibOQSBase.init();

    final namePtr = algorithmName.toNativeUtf8();
    try {
      return LibOQSBase.bindings.OQS_SIG_alg_is_enabled(namePtr.cast()) == 1;
    } finally {
      calloc.free(namePtr);
    }
  }

  /// Get hard coded list of supported signature algorithms
  @Deprecated('Use getSupportedSignatureAlgorithms() directly')
  static List<String> getSupportedSignatureAlgorithmsHardCodedList() {
    return getSupportedSignatureAlgorithms();
  }

  /// Get the public key length for this signature algorithm
  int get publicKeyLength {
    _checkDisposed();
    return _sigPtr.ref.length_public_key;
  }

  /// Get the secret key length for this signature algorithm
  int get secretKeyLength {
    _checkDisposed();
    return _sigPtr.ref.length_secret_key;
  }

  /// Get the maximum signature length for this algorithm
  int get maxSignatureLength {
    _checkDisposed();
    return _sigPtr.ref.length_signature;
  }

  /// Generate a key pair
  SignatureKeyPair generateKeyPair() {
    _checkDisposed();
    Pointer<Uint8>? publicKey;
    Pointer<Uint8>? secretKey;

    try {
      publicKey = LibOQSUtils.allocateBytes(publicKeyLength);
      secretKey = LibOQSUtils.allocateBytes(secretKeyLength);

      final status = LibOQSBase.bindings.OQS_SIG_keypair(
        _sigPtr,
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

      return SignatureKeyPair(
        publicKey: LibOQSUtils.pointerToUint8List(publicKey, publicKeyLength),
        secretKey: LibOQSUtils.pointerToUint8List(secretKey, secretKeyLength),
      );
    } finally {
      LibOQSUtils.freePointer(publicKey);
      LibOQSUtils.freeSecure(secretKey, secretKeyLength);
    }
  }

  /// Sign a message using the secret key.
  ///
  /// If [context] is provided, domain-separated signing via `sign_with_ctx_str`
  /// is performed. Throws [LibOQSException] if the algorithm does not support
  /// context strings.
  Uint8List sign(Uint8List message, Uint8List secretKey, {Uint8List? context}) {
    _checkDisposed();
    if (secretKey.length != secretKeyLength) {
      throw LibOQSException(
        'Invalid secret key length: expected $secretKeyLength, got ${secretKey.length}',
        null,
        algorithmName,
      );
    }
    if (context != null && !supportsContextString) {
      throw LibOQSException(
        'Algorithm $algorithmName does not support signing with a context string',
        null,
        algorithmName,
      );
    }

    Pointer<Uint8>? signature;
    Pointer<Size>? signatureLength;
    Pointer<Uint8>? messagePtr;
    Pointer<Uint8>? secretKeyPtr;
    Pointer<Uint8>? contextPtr;

    try {
      signature = LibOQSUtils.allocateBytes(maxSignatureLength);
      signatureLength = calloc<Size>();
      signatureLength.value = maxSignatureLength;

      messagePtr = LibOQSUtils.uint8ListToPointer(message);
      secretKeyPtr = LibOQSUtils.uint8ListToPointer(secretKey);
      if (context != null) {
        contextPtr = LibOQSUtils.uint8ListToPointer(context);
      }

      final status = context != null
          ? LibOQSBase.bindings.OQS_SIG_sign_with_ctx_str(
              _sigPtr,
              signature,
              signatureLength,
              messagePtr,
              message.length,
              contextPtr!,
              context.length,
              secretKeyPtr,
            )
          : LibOQSBase.bindings.OQS_SIG_sign(
              _sigPtr,
              signature,
              signatureLength,
              messagePtr,
              message.length,
              secretKeyPtr,
            );

      if (status != OQS_STATUS.OQS_SUCCESS) {
        throw LibOQSException(
          'Failed to sign message',
          status.value,
          algorithmName,
        );
      }

      final actualLength = signatureLength.value;
      if (actualLength < 0 || actualLength > maxSignatureLength) {
        throw LibOQSException(
          'Invalid signature length returned by liboqs: '
          '$actualLength (max: $maxSignatureLength)',
          null,
          algorithmName,
        );
      }
      return LibOQSUtils.pointerToUint8List(signature, actualLength);
    } finally {
      LibOQSUtils.freePointer(signature);
      LibOQSUtils.freePointer(signatureLength);
      LibOQSUtils.freePointer(messagePtr);
      LibOQSUtils.freeSecure(secretKeyPtr, secretKey.length);
      if (contextPtr != null) {
        LibOQSUtils.freePointer(contextPtr);
      }
    }
  }

  /// Verify a signature.
  ///
  /// If [context] is provided, domain-separated verification via
  /// `verify_with_ctx_str` is performed. Throws [LibOQSException] if the
  /// algorithm does not support context strings.
  bool verify(
    Uint8List message,
    Uint8List signature,
    Uint8List publicKey, {
    Uint8List? context,
  }) {
    _checkDisposed();
    if (publicKey.length != publicKeyLength) {
      throw LibOQSException(
        'Invalid public key length: expected $publicKeyLength, got ${publicKey.length}',
        null,
        algorithmName,
      );
    }
    if (context != null && !supportsContextString) {
      throw LibOQSException(
        'Algorithm $algorithmName does not support verifying with a context string',
        null,
        algorithmName,
      );
    }
    if (signature.length > maxSignatureLength) {
      return false;
    }

    Pointer<Uint8>? messagePtr;
    Pointer<Uint8>? signaturePtr;
    Pointer<Uint8>? publicKeyPtr;
    Pointer<Uint8>? contextPtr;

    try {
      messagePtr = LibOQSUtils.uint8ListToPointer(message);
      signaturePtr = LibOQSUtils.uint8ListToPointer(signature);
      publicKeyPtr = LibOQSUtils.uint8ListToPointer(publicKey);
      if (context != null) {
        contextPtr = LibOQSUtils.uint8ListToPointer(context);
      }

      final status = context != null
          ? LibOQSBase.bindings.OQS_SIG_verify_with_ctx_str(
              _sigPtr,
              messagePtr,
              message.length,
              signaturePtr,
              signature.length,
              contextPtr!,
              context.length,
              publicKeyPtr,
            )
          : LibOQSBase.bindings.OQS_SIG_verify(
              _sigPtr,
              messagePtr,
              message.length,
              signaturePtr,
              signature.length,
              publicKeyPtr,
            );

      return status == OQS_STATUS.OQS_SUCCESS;
    } finally {
      LibOQSUtils.freePointer(messagePtr);
      LibOQSUtils.freePointer(signaturePtr);
      LibOQSUtils.freePointer(publicKeyPtr);
      if (contextPtr != null) {
        LibOQSUtils.freePointer(contextPtr);
      }
    }
  }

  /// Clean up resources
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      _sigFinalizer.detach(this);
      LibOQSBase.bindings.OQS_SIG_free(_sigPtr);
    }
  }
}

/// Signature key pair
class SignatureKeyPair {
  final Uint8List publicKey;
  final Uint8List secretKey;

  const SignatureKeyPair({required this.publicKey, required this.secretKey});

  /// Wipes the key material from the Dart heap.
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
