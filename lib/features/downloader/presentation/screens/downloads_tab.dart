import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/platform/vyro_device.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_motion.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_download_card.dart';
import '../../data/models/download_task.dart';
import '../bloc/download_bloc.dart';
import '../bloc/download_event.dart';
import '../bloc/download_state.dart';
import '../widgets/vyro_tv_focus_ring.dart';

enum DownloadsFilter { inProgress, failed }

/// 'Cola' pane of the Capture layer: quiet monitor for active & failed downloads.
/// Finished downloads live in Offline.
class DownloadsTab extends StatefulWidget {
  final VoidCallback onPlayAudioInPlayer;
  final VoidCallback? onGoToLibrary;

  const DownloadsTab({
    super.key,
    required this.onPlayAudioInPlayer,
    this.onGoToLibrary,
  });

  @override
  State<DownloadsTab> createState() => _DownloadsTabState();
}

class _DownloadsTabState extends State<DownloadsTab> {
  DownloadsFilter _filter = DownloadsFilter.inProgress;
  bool _showSearch = false;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = VyroThemeTokens.of(context);

    return BlocBuilder<DownloadBloc, DownloadState>(
      builder: (context, state) {
        final inProgress = state.activeTasks;
        final completedCount = state.completedTasks.length;
        final failed = state.tasks
            .where(
              (t) =>
                  t.status == DownloadStatus.failed ||
                  t.status == DownloadStatus.canceled,
            )
            .toList();

        final List<DownloadTask> rawItems = switch (_filter) {
          DownloadsFilter.inProgress => inProgress,
          DownloadsFilter.failed => failed,
        };

        final filteredItems = _query.trim().isEmpty
            ? rawItems
            : rawItems.where((t) {
                final q = _query.toLowerCase();
                return t.title.toLowerCase().contains(q) ||
                    (t.author?.toLowerCase().contains(q) ?? false);
              }).toList();

        return Column(
          children: [
            // Slim toolbar: text toggles + quiet tools
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              child: Row(
                children: [
                  _FilterToggle(
                    label: 'En curso',
                    autofocus: VyroDevice.isTv,
                    count: inProgress.length,
                    active: _filter == DownloadsFilter.inProgress,
                    tokens: tokens,
                    onTap: () =>
                        setState(() => _filter = DownloadsFilter.inProgress),
                  ),
                  const SizedBox(width: 6),
                  _FilterToggle(
                    label: 'Fallidas',
                    count: failed.length,
                    active: _filter == DownloadsFilter.failed,
                    tokens: tokens,
                    onTap: () =>
                        setState(() => _filter = DownloadsFilter.failed),
                  ),
                  const Spacer(),
                  VyroTvFocusRing(
                    radius: 28,
                    child: IconButton(
                      onPressed: () {
                        setState(() {
                          _showSearch = !_showSearch;
                          if (!_showSearch) {
                            _searchController.clear();
                            _query = '';
                          }
                        });
                      },
                      tooltip: 'Buscar',
                      constraints: BoxConstraints(
                        minWidth: vyroTvMinTarget(44),
                        minHeight: vyroTvMinTarget(44),
                      ),
                      icon: Icon(
                        _showSearch
                            ? Icons.search_off_rounded
                            : Icons.search_rounded,
                        color: _showSearch
                            ? tokens.primary
                            : tokens.textSecondary,
                        size: 22,
                      ),
                    ),
                  ),
                  VyroTvFocusRing(
                    radius: 28,
                    child: PopupMenuButton<String>(
                      tooltip: 'Más opciones',
                      constraints: BoxConstraints(
                        minWidth: vyroTvMinTarget(44),
                        minHeight: vyroTvMinTarget(44),
                      ),
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: tokens.textSecondary,
                        size: 22,
                      ),
                      color: tokens.elevated,
                      onSelected: (value) {
                        if (value == 'clear_completed') {
                          context.read<DownloadBloc>().add(
                            const ClearCompletedEvent(),
                          );
                        } else if (value.startsWith('concurrency_')) {
                          final count = int.tryParse(value.split('_').last);
                          if (count != null) {
                            context.read<DownloadBloc>().add(
                              UpdateConcurrencyLimitEvent(count),
                            );
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        for (final count in [1, 2, 3, 4])
                          PopupMenuItem<String>(
                            value: 'concurrency_$count',
                            child: Row(
                              children: [
                                Icon(
                                  state.concurrencyLimit == count
                                      ? Icons.check_rounded
                                      : Icons.speed_rounded,
                                  size: 18,
                                  color: state.concurrencyLimit == count
                                      ? tokens.primary
                                      : tokens.textSecondary,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Simultáneas: $count',
                                  style: VyroTypography.bodyMedium.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (completedCount > 0) const PopupMenuDivider(),
                        if (completedCount > 0)
                          PopupMenuItem<String>(
                            value: 'clear_completed',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.delete_sweep_outlined,
                                  size: 18,
                                  color: tokens.error,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Limpiar historial',
                                  style: VyroTypography.bodyMedium.copyWith(
                                    color: tokens.error,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (_showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: VyroTvFocusRing(
                  radius: 18,
                  child: TextField(
                    controller: _searchController,
                    autofocus: true,
                    onChanged: (v) => setState(() => _query = v),
                    style: VyroTypography.bodyMedium.copyWith(
                      color: tokens.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Filtrar descargas',
                      filled: true,
                      fillColor: tokens.surface,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: tokens.textSecondary,
                        size: 20,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              tooltip: 'Borrar búsqueda',
                              icon: Icon(
                                Icons.close_rounded,
                                color: tokens.textSecondary,
                                size: 18,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              ),

            if (completedCount > 0 && widget.onGoToLibrary != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        completedCount == 1
                            ? '1 descarga lista en Offline'
                            : '$completedCount descargas listas en Offline',
                        style: VyroTypography.bodySmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                    VyroTvFocusRing(
                      radius: 28,
                      child: TextButton(
                        onPressed: widget.onGoToLibrary,
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.primary,
                          minimumSize: Size(44, vyroTvMinTarget(44)),
                        ),
                        child: Text(
                          'Abrir',
                          style: VyroTypography.label.copyWith(
                            color: tokens.primary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // List / 2-column desktop grid or empty state
            Expanded(
              child: filteredItems.isEmpty
                  ? _buildEmptyState(tokens, completedCount)
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        Widget buildCard(int index) {
                          final task = filteredItems[index];
                          return VyroDownloadCard(
                            key: ValueKey(task.id),
                            task: task,
                            onPause: () => context.read<DownloadBloc>().add(
                              PauseDownloadEvent(task.id),
                            ),
                            onResume: () => context.read<DownloadBloc>().add(
                              ResumeDownloadEvent(task.id),
                            ),
                            onCancel: () => context.read<DownloadBloc>().add(
                              CancelDownloadEvent(task.id),
                            ),
                            onRetry: () => context.read<DownloadBloc>().add(
                              RetryDownloadEvent(task.id),
                            ),
                            onRemove: () => context.read<DownloadBloc>().add(
                              RemoveTaskEvent(task.id),
                            ),
                          );
                        }

                        final bottomPad =
                            MediaQuery.paddingOf(context).bottom + 32;

                        if (constraints.maxWidth >= 820) {
                          return GridView.builder(
                            padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                  mainAxisExtent: 132,
                                ),
                            itemCount: filteredItems.length,
                            itemBuilder: (_, index) => buildCard(index),
                          );
                        }

                        return ListView.separated(
                          padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad),
                          itemCount: filteredItems.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, index) => buildCard(index),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEmptyState(VyroThemeTokens tokens, int completedCount) {
    final (String title, String subtitle) = switch (_filter) {
      DownloadsFilter.inProgress => (
        'Nada en cola',
        completedCount > 0
            ? 'Tus descargas terminadas ya están en Offline. Pega un enlace en Guardar para sumar más.'
            : 'Pega un enlace en Guardar y la descarga aparecerá aquí.',
      ),
      DownloadsFilter.failed => (
        'Sin fallidas',
        'Todo lo que pediste se descargó sin problemas.',
      ),
    };

    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: VyroTypography.headingMedium.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: VyroTypography.bodyMedium.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quiet text toggle with a count. Active = primary text + mint underline dot.
class _FilterToggle extends StatelessWidget {
  final String label;
  final int count;
  final bool active;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;
  final bool autofocus;

  const _FilterToggle({
    this.autofocus = false,
    required this.label,
    required this.count,
    required this.active,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final duration = tokens.reduceAnimations ? Duration.zero : VyroMotion.fast;
    return Semantics(
      button: true,
      selected: active,
      label: count > 0 ? '$label, $count' : label,
      child: VyroTvFocusRing(
        radius: 14,
        child: InkWell(
          autofocus: autofocus,
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: vyroTvMinTarget(44),
              minWidth: 44,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AnimatedDefaultTextStyle(
                    duration: duration,
                    curve: VyroMotion.settle,
                    style: VyroTypography.label.copyWith(
                      fontSize: 14,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? tokens.textPrimary : tokens.textSecondary,
                    ),
                    child: Text(label),
                  ),
                  if (count > 0) ...[
                    const SizedBox(width: 6),
                    AnimatedContainer(
                      duration: duration,
                      curve: VyroMotion.snap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? tokens.primary.withValues(alpha: 0.16)
                            : tokens.surface,
                        borderRadius: BorderRadius.circular(active ? 10 : 6),
                      ),
                      child: Text(
                        '$count',
                        style: VyroTypography.metricSmall.copyWith(
                          fontSize: 11,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: active ? tokens.primary : tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
