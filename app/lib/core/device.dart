import 'package:flutter/services.dart';

/// Talks to MainActivity.kt: hardware-backed device key (Android Keystore),
/// device id, phone model, signing-certificate fingerprint and a basic
/// root / emulator check. Screenshots are blocked natively (FLAG_SECURE).
class Device {
  static const _ch = MethodChannel('academy/device');

  static Future<String> id() async => (await _ch.invokeMethod<String>('deviceId')) ?? '';
  static Future<String> model() async => (await _ch.invokeMethod<String>('model')) ?? 'Android';
  static Future<String> publicKey() async => (await _ch.invokeMethod<String>('publicKey')) ?? '';
  static Future<String> sign(String nonce) async =>
      (await _ch.invokeMethod<String>('sign', {'data': nonce})) ?? '';
  static Future<String> certSha256() async => (await _ch.invokeMethod<String>('certSha256')) ?? '';
  static Future<bool> isCompromised() async => (await _ch.invokeMethod<bool>('isCompromised')) ?? false;
}
