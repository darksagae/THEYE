import 'dart:io';

import 'package:flutter/foundation.dart';

/// Whether `mobile_scanner` has a real implementation on this platform.
///
/// The control app runs on Android, iOS, Linux and Windows. Camera QR scanning
/// only exists on the mobile targets — on desktop the plugin registers nothing
/// and the `MobileScanner` widget throws at runtime, so callers must offer the
/// paste-the-pairing-code path instead.
bool get cameraScanSupported {
  if (kIsWeb) return false;
  return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
}
