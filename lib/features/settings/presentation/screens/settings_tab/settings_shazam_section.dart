import 'package:flutter/material.dart';
import '../../../../../core/services/settings_service.dart';
import '../../../../../core/theme/vyro_colors.dart';
import '../../../../../core/theme/vyro_dimensions.dart';
import '../../../../../core/theme/vyro_typography.dart';
import 'settings_common_widgets.dart';
import 'settings_search_index.dart';

/// Reconocimiento Musical (Shazam) engine + credentials (not shown on TV).
class SettingsShazamSection extends SettingsSectionWidget {
  final ShazamApiProvider provider;
  final String? apiKey;
  final String? proxyUrl;
  final VoidCallback onEditApiKey;
  final VoidCallback onEditProxyUrl;

  const SettingsShazamSection({
    super.key,
    required this.provider,
    required this.apiKey,
    required this.proxyUrl,
    required this.onEditApiKey,
    required this.onEditProxyUrl,
  });

  @override
  bool get hiddenOnTv => true;

  @override
  SettingsSectionData describe(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);
    final settings = SettingsService.instance;
    final hasProxyUrl = proxyUrl != null && proxyUrl!.isNotEmpty;
    final hasKey = apiKey != null && apiKey!.isNotEmpty;
    const keywordsBase =
        'shazam reconocer reconocimiento identificar cancion '
        'musica microfono escuchar api';

    final entries = <SettingsEntry>[];
    if (settings.hasCompileTimeShazamProxy) {
      const title = 'Reconocimiento musical';
      const subtitle = 'Integrado y listo para identificar canciones';
      entries.add(
        SettingsEntry(
          id: 'shazam.builtin',
          title: title,
          subtitle: subtitle,
          keywords: keywordsBase,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: VyroDimensions.space4,
              vertical: 4,
            ),
            leading: SettingsIconBadge(
              icon: Icons.graphic_eq_rounded,
              color: tokens.audio,
            ),
            title: Text(
              title,
              style: VyroTypography.label.copyWith(
                fontSize: 15,
                color: tokens.textPrimary,
              ),
            ),
            subtitle: Text(
              subtitle,
              style: VyroTypography.bodySmall.copyWith(color: tokens.audio),
            ),
          ),
        ),
      );
    } else {
      entries.add(
        SettingsEntry.row(
          id: 'shazam.engine',
          keywords: '$keywordsBase motor proveedor rapidapi proxy backend',
          row: SettingsDropdownRow<ShazamApiProvider>(
            icon: Icons.graphic_eq_rounded,
            iconColor: tokens.primary,
            title: 'Motor ShazamAPI',
            subtitle: provider.subtitle,
            value: provider,
            items: ShazamApiProvider.values
                .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
                .toList(),
            onChanged: (val) async {
              if (val == null) return;
              await SettingsService.instance.setShazamProvider(val);
            },
          ),
        ),
      );
      if (provider == ShazamApiProvider.customProxy) {
        const title = 'URL del Proxy / Backend';
        final subtitle = hasProxyUrl
            ? proxyUrl!
            : 'Toca para configurar tu endpoint seguro';
        entries.add(
          SettingsEntry(
            id: 'shazam.proxy_url',
            title: title,
            subtitle: subtitle,
            keywords: '$keywordsBase proxy backend url servidor endpoint',
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: VyroDimensions.space4,
                vertical: 4,
              ),
              leading: SettingsIconBadge(
                icon: Icons.dns_rounded,
                color: hasProxyUrl ? tokens.audio : tokens.warning,
              ),
              title: Text(
                title,
                style: VyroTypography.label.copyWith(
                  fontSize: 15,
                  color: tokens.textPrimary,
                ),
              ),
              subtitle: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VyroTypography.bodySmall.copyWith(
                  color: hasProxyUrl ? tokens.audio : tokens.warning,
                ),
              ),
              trailing: Icon(
                Icons.edit_outlined,
                size: VyroDimensions.smallIconSize,
                color: tokens.primary,
              ),
              onTap: onEditProxyUrl,
            ),
          ),
        );
      } else {
        const title = 'RapidAPI Key (ShazamAPI)';
        final subtitle = settings.hasCompileTimeShazamKey
            ? 'Configurada en compilación (--dart-define)'
            : hasKey
            ? 'Configurada · ••••${apiKey!.length > 4 ? apiKey!.substring(apiKey!.length - 4) : ''}'
            : 'Sin configurar · Toca para pegar tu clave gratuita';
        entries.add(
          SettingsEntry(
            id: 'shazam.api_key',
            title: title,
            subtitle: subtitle,
            keywords: '$keywordsBase clave key token rapidapi credencial',
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: VyroDimensions.space4,
                vertical: 4,
              ),
              leading: SettingsIconBadge(
                icon: Icons.vpn_key_rounded,
                color: hasKey ? tokens.audio : tokens.warning,
              ),
              title: Text(
                title,
                style: VyroTypography.label.copyWith(
                  fontSize: 15,
                  color: tokens.textPrimary,
                ),
              ),
              subtitle: Text(
                subtitle,
                style: VyroTypography.bodySmall.copyWith(
                  color: hasKey ? tokens.audio : tokens.warning,
                ),
              ),
              trailing: Icon(
                Icons.edit_outlined,
                size: VyroDimensions.smallIconSize,
                color: tokens.primary,
              ),
              onTap: settings.hasCompileTimeShazamKey ? null : onEditApiKey,
            ),
          ),
        );
      }
    }

    return SettingsSectionData(
      id: 'shazam',
      label: 'Reconocimiento Musical (Shazam)',
      entries: entries,
    );
  }
}
