Exception mapFriendlyYoutubeException(Object e) {
  if (e is Exception) {
    final msg = e.toString();
    if (msg.contains('Error de red:') ||
        msg.contains('restricciones de edad') ||
        msg.contains('no está disponible') ||
        msg.contains('ha limitado las solicitudes') ||
        msg.contains('YouTube bloqueó') ||
        msg.contains('expiró')) {
      return e;
    }
  }
  final str = e.toString().toLowerCase();
  if (str.contains('failed host lookup') ||
      str.contains('socket') ||
      str.contains('network') ||
      str.contains('errno = 7') ||
      str.contains('connection refused') ||
      str.contains('handshake failed') ||
      str.contains('timed out')) {
    return Exception('Error de red: Comprueba tus datos móviles o Wi-Fi');
  }
  if (str.contains('unplayable') ||
      str.contains('age') ||
      str.contains('restricted') ||
      str.contains('login_required') ||
      str.contains('sign in') ||
      str.contains('transientfailure') ||
      str.contains('bot')) {
    return Exception(
      'El video tiene restricciones de edad o está bloqueado por YouTube',
    );
  }
  return Exception('No se pudo obtener la información del enlace: $e');
}
