import 'package:flutter/material.dart';

/// One row of the permissions primer.
class OnboardingPermissionRow {
  final IconData icon;
  final String title;
  final String body;
  const OnboardingPermissionRow(this.icon, this.title, this.body);
}

/// What the permissions page explains and what "Continuar" asks for.
/// Built from the form factor so we only request what is relevant.
class OnboardingPermissionPlan {
  final bool notifications;
  final bool storage;
  final bool microphone;

  const OnboardingPermissionPlan({
    this.notifications = false,
    this.storage = false,
    this.microphone = false,
  });

  /// Android phone: all three. Android TV: storage only (no notification
  /// shade, no microphone recognition). Windows / others: nothing to ask.
  factory OnboardingPermissionPlan.forDevice({
    required bool isAndroid,
    required bool isTv,
  }) {
    if (!isAndroid) return const OnboardingPermissionPlan();
    if (isTv) return const OnboardingPermissionPlan(storage: true);
    return const OnboardingPermissionPlan(
      notifications: true,
      storage: true,
      microphone: true,
    );
  }

  bool get isEmpty => !notifications && !storage && !microphone;

  List<OnboardingPermissionRow> get rows => [
    if (storage)
      const OnboardingPermissionRow(
        Icons.folder_open_rounded,
        'Almacenamiento',
        'Para leer la música de tu dispositivo.',
      ),
    if (notifications)
      const OnboardingPermissionRow(
        Icons.notifications_none_rounded,
        'Notificaciones',
        'Para controlar la reproducción desde la barra.',
      ),
    if (microphone)
      const OnboardingPermissionRow(
        Icons.mic_none_rounded,
        'Micrófono',
        'Solo cuando usas el reconocimiento de música.',
      ),
  ];
}

/// Static copy of one welcome page.
class OnboardingPageData {
  final IconData icon;
  final String title;
  final String body;
  final List<OnboardingPermissionRow> points;

  const OnboardingPageData({
    required this.icon,
    required this.title,
    required this.body,
    this.points = const [],
  });
}

/// The three welcome pages. TV copy never mentions links or downloads: the TV
/// only plays music.
List<OnboardingPageData> onboardingPages({
  required bool isTv,
  required OnboardingPermissionPlan permissions,
}) {
  final first = isTv
      ? const OnboardingPageData(
          icon: Icons.graphic_eq_rounded,
          title: 'Bienvenido a VYRO',
          body: 'VYRO reproduce tu música. Elige una canción y escucha.',
        )
      : const OnboardingPageData(
          icon: Icons.graphic_eq_rounded,
          title: 'Bienvenido a VYRO',
          body: 'VYRO reproduce y guarda tu música. Escucha primero, '
              'el resto viene después.',
        );

  final second = isTv
      ? const OnboardingPageData(
          icon: Icons.library_music_outlined,
          title: 'Tu música, en pantalla grande',
          body: 'Reproduce lo que ya está en tu biblioteca.',
          points: [
            OnboardingPermissionRow(
              Icons.library_music_outlined,
              'Biblioteca',
              'Usa el mando para elegir y reproducir.',
            ),
            OnboardingPermissionRow(
              Icons.phone_android_rounded,
              'Desde tu teléfono',
              'La música sincronizada desde tu teléfono aparece aquí.',
            ),
          ],
        )
      : const OnboardingPageData(
          icon: Icons.add_link_rounded,
          title: 'Trae tu música',
          body: 'Hay dos formas de llenar tu biblioteca.',
          points: [
            OnboardingPermissionRow(
              Icons.link_rounded,
              'Pega o comparte un enlace',
              'VYRO lo abre y lo guarda para escucharlo sin conexión.',
            ),
            OnboardingPermissionRow(
              Icons.offline_pin_outlined,
              'Abre Offline',
              'Ahí está la música que ya tienes en este dispositivo.',
            ),
          ],
        );

  final third = permissions.isEmpty
      ? const OnboardingPageData(
          icon: Icons.verified_user_outlined,
          title: 'Todo listo',
          body: 'VYRO no necesita permisos especiales en este equipo.',
        )
      : OnboardingPageData(
          icon: Icons.verified_user_outlined,
          title: 'Permisos',
          body: 'Te pediremos solo lo necesario. Si dices que no, '
              'VYRO sigue abierto y puedes cambiarlo después.',
          points: permissions.rows,
        );

  return [first, second, third];
}
