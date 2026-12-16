import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:vyro/core/utils/friendly_error.dart';

void main() {
  test('a dropped connection never shows the URL or the exception class', () {
    final message = friendlyError(
      http.ClientException(
        'Connection closed while receiving data',
        Uri.parse(
          'https://release-assets.githubusercontent.com/x.apk?sig=SECRET',
        ),
      ),
    );
    expect(message, networkErrorMessage);
  });

  test('every network failure maps to the same short message', () {
    for (final error in <Object>[
      const SocketException('Failed host lookup: example.com'),
      TimeoutException('x'),
      const HandshakeException('bad'),
      Exception('ClientException with SocketException: Connection reset'),
    ]) {
      expect(friendlyError(error), networkErrorMessage, reason: '$error');
    }
  });

  test('messages already written for people are kept', () {
    expect(
      friendlyError(Exception('No se encontró "X" en YouTube para descargar.')),
      'No se encontró "X" en YouTube para descargar.',
    );
    expect(
      friendlyError(StateError('El archivo descargado está vacío.')),
      'El archivo descargado está vacío.',
    );
    expect(
      friendlyError(const HttpException('Error al descargar (HTTP 404)')),
      'Error al descargar (HTTP 404)',
    );
  });

  test('technical text falls back to a plain sentence', () {
    for (final error in <Object>[
      FormatException('Unexpected character at https://a.b/c'),
      Exception('No se pudo leer: PlatformException(code, stack, null, null)'),
      ArgumentError('x' * 400),
    ]) {
      expect(
        friendlyError(error, fallback: 'Falló'),
        'Falló',
        reason: '$error',
      );
    }
  });

  test('a full disk is named as such', () {
    expect(
      friendlyError(
        const FileSystemException(
          'writeFrom failed',
          '/x',
          OSError('No space left on device', 28),
        ),
      ),
      'No hay espacio suficiente en el dispositivo.',
    );
  });
}
