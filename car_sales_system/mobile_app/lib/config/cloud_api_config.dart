/// Base URL for the 7VoidLabs cloud APIs used by the control app.
///
/// Override per build with `--dart-define=CLOUD_API_URL=https://...` when a
/// client runs their own portal.
class CloudApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'CLOUD_API_URL',
    defaultValue: 'https://theye.7void.uk',
  );
}
