import 'package:oqs/src/bindings/liboqs_bindings.dart';
import 'package:oqs/src/oqs_base.dart';

/// CPU hardware acceleration extensions detectable by `liboqs`.
///
/// Maps to `OQS_CPU_EXT` from `liboqs 0.16.0` (excluding internal sentinel
/// values `OQS_CPU_EXT_INIT` and `OQS_CPU_EXT_COUNT`).
enum OQSCPUExtension {
  adx(OQS_CPU_EXT.OQS_CPU_EXT_ADX),
  aes(OQS_CPU_EXT.OQS_CPU_EXT_AES),
  avx(OQS_CPU_EXT.OQS_CPU_EXT_AVX),
  avx2(OQS_CPU_EXT.OQS_CPU_EXT_AVX2),
  avx512(OQS_CPU_EXT.OQS_CPU_EXT_AVX512),
  bmi1(OQS_CPU_EXT.OQS_CPU_EXT_BMI1),
  bmi2(OQS_CPU_EXT.OQS_CPU_EXT_BMI2),
  pclmulqdq(OQS_CPU_EXT.OQS_CPU_EXT_PCLMULQDQ),
  vpclmulqdq(OQS_CPU_EXT.OQS_CPU_EXT_VPCLMULQDQ),
  popcnt(OQS_CPU_EXT.OQS_CPU_EXT_POPCNT),
  sse(OQS_CPU_EXT.OQS_CPU_EXT_SSE),
  sse2(OQS_CPU_EXT.OQS_CPU_EXT_SSE2),
  sse3(OQS_CPU_EXT.OQS_CPU_EXT_SSE3),
  armAes(OQS_CPU_EXT.OQS_CPU_EXT_ARM_AES),
  armSha2(OQS_CPU_EXT.OQS_CPU_EXT_ARM_SHA2),
  armSha3(OQS_CPU_EXT.OQS_CPU_EXT_ARM_SHA3),
  armNeon(OQS_CPU_EXT.OQS_CPU_EXT_ARM_NEON);

  final OQS_CPU_EXT _native;

  const OQSCPUExtension(this._native);
}

/// Internal helper for querying `liboqs` runtime CPU extension support.
class OQSCPU {
  /// Returns `true` if the current CPU and loaded `liboqs` build report
  /// support for [extension].
  ///
  /// Ensures [LibOQSBase.init] has been called so `liboqs` CPU feature flags
  /// are populated before querying.
  static bool hasExtension(OQSCPUExtension extension) {
    LibOQSBase.init();
    return LibOQSBase.bindings.OQS_CPU_has_extension(extension._native) == 1;
  }

  /// Returns all [OQSCPUExtension] flags reported as supported on this host.
  static List<OQSCPUExtension> getSupportedExtensions() {
    LibOQSBase.init();
    return [
      for (final ext in OQSCPUExtension.values)
        if (LibOQSBase.bindings.OQS_CPU_has_extension(ext._native) == 1) ext,
    ];
  }
}
