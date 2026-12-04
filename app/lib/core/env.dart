import 'package:firebase_core/firebase_core.dart';

/// Firebase settings are passed in at build time with --dart-define
/// (the build workflow reads them from GitHub secrets), so no keys are
/// stored in the source code.
class Env {
  static const apiKey = String.fromEnvironment('FB_API_KEY');
  static const appId = String.fromEnvironment('FB_APP_ID');
  static const senderId = String.fromEnvironment('FB_SENDER_ID');
  static const projectId = String.fromEnvironment('FB_PROJECT_ID');
  static const bucket = String.fromEnvironment('FB_BUCKET');
  static const region = String.fromEnvironment('FB_REGION', defaultValue: 'asia-south1');

  static FirebaseOptions get options => const FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
        storageBucket: bucket,
      );

  static bool get configured => apiKey.isNotEmpty && projectId.isNotEmpty;
}
