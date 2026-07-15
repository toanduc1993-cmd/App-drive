import 'package:local_auth/local_auth.dart';

enum BiometricResult { success, failed, unavailable }

abstract interface class BiometricAuthenticator {
  Future<bool> isDeviceSupported();
  Future<bool> canCheckBiometrics();
  Future<bool> hasEnrolledBiometrics();
  Future<bool> authenticate(String localizedReason);
}

class LocalAuthAdapter implements BiometricAuthenticator {
  LocalAuthAdapter([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  @override
  Future<bool> isDeviceSupported() => _auth.isDeviceSupported();
  @override
  Future<bool> canCheckBiometrics() => _auth.canCheckBiometrics;
  @override
  Future<bool> hasEnrolledBiometrics() async {
    final enrolled = await _auth.getAvailableBiometrics();
    return enrolled.isNotEmpty;
  }

  @override
  Future<bool> authenticate(String localizedReason) {
    return _auth.authenticate(
      localizedReason: localizedReason,
      biometricOnly: true,
      persistAcrossBackgrounding: true,
    );
  }
}

/// Mở khoá phiên bằng sinh trắc học (FaceID/vân tay) — ACC-05.
class BiometricService {
  BiometricService([BiometricAuthenticator? authenticator])
      : _authenticator = authenticator ?? LocalAuthAdapter();
  final BiometricAuthenticator _authenticator;

  Future<bool> isAvailable() async {
    try {
      if (!await _authenticator.isDeviceSupported()) return false;
      if (!await _authenticator.canCheckBiometrics()) return false;
      return _authenticator.hasEnrolledBiometrics();
    } on LocalAuthException {
      return false;
    }
  }

  Future<BiometricResult> authenticate({String reason = 'Xác thực để mở khoá BTNET Member'}) async {
    try {
      final ok = await _authenticator.authenticate(reason);
      return ok ? BiometricResult.success : BiometricResult.failed;
    } on LocalAuthException catch (e) {
      return _isUnavailable(e.code) ? BiometricResult.unavailable : BiometricResult.failed;
    }
  }

  bool _isUnavailable(LocalAuthExceptionCode code) {
    return switch (code) {
      LocalAuthExceptionCode.noCredentialsSet ||
      LocalAuthExceptionCode.noBiometricsEnrolled ||
      LocalAuthExceptionCode.noBiometricHardware ||
      LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable =>
        true,
      _ => false,
    };
  }
}
