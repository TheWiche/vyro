import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Shown for every failure caused by the connection.
const String networkErrorMessage =
    'Se cortó la conexión. Revisa tu internet y vuelve a intentarlo.';

const String _diskFullMessage = 'No hay espacio suficiente en el dispositivo.';

const List<String> _networkMarkers = [
  'clientexception',
  'socketexception',
  'handshakeexception',
  'timeoutexception',
  'failed host lookup',
  'connection closed',
  'connection reset',
  'connection refused',
  'connection abort',
  'software caused connection',
  'network is unreachable',
  'timed out',
];

/// Whether [error] comes from the connection (and so is worth retrying).
bool isNetworkError(Object error) {
  if (error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is TlsException ||
      error is http.ClientException) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return _networkMarkers.any(text.contains);
}

/// [error] as one sentence a person can act on: never a URL, a stack or an
/// exception class. Messages the app itself wrote are kept as they are.
String friendlyError(
  Object error, {
  String fallback = 'No se pudo completar. Vuelve a intentarlo.',
}) {
  if (isNetworkError(error)) return networkErrorMessage;
  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    final text = '${error.message} ${error.osError?.message ?? ''}'
        .toLowerCase();
    final full =
        code == 28 ||
        code == 112 ||
        code == 39 ||
        text.contains('no space') ||
        text.contains('disk full');
    return full ? _diskFullMessage : fallback;
  }
  final String raw;
  if (error is HttpException) {
    raw = error.message;
  } else if (error is StateError) {
    raw = error.message;
  } else if (error is String) {
    raw = error;
  } else if (error is Exception) {
    raw = error.toString().replaceFirst('Exception: ', '');
  } else {
    return fallback;
  }
  final message = raw.trim();
  final technical =
      message.isEmpty ||
      message.length > 180 ||
      message.contains('\n') ||
      message.contains('://') ||
      message.contains('Exception') ||
      message.contains('Error:');
  return technical ? fallback : message;
}
