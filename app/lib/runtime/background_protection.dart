/// Native preferences and actual grants are deliberately separate.
class BackgroundProtection {
  const BackgroundProtection({
    required this.supported,
    this.audioEnabled = false,
    this.locationEnabled = false,
    this.audioActive = false,
    this.locationActive = false,
    this.locationAuthorization,
    this.error,
  });

  static BackgroundProtection? fromMap(Map<Object?, Object?>? map) => map == null
      ? null
      : BackgroundProtection(
          supported: map['supported'] == true,
          audioEnabled: map['audioEnabled'] == true,
          locationEnabled: map['locationEnabled'] == true,
          audioActive: map['audioActive'] == true,
          locationActive: map['locationActive'] == true,
          locationAuthorization: map['locationAuthorization'] as String?,
          error: map['error'] as String?,
        );

  final bool supported;
  final bool audioEnabled;
  final bool locationEnabled;
  final bool audioActive;
  final bool locationActive;
  final String? locationAuthorization;
  final String? error;

  bool get hasError => error != null && error!.isNotEmpty;
}
