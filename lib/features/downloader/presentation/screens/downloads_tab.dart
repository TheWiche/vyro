import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/vyro_colors.dart';
import '../../../../core/theme/vyro_dimensions.dart';
import '../../../../core/theme/vyro_typography.dart';
import '../../../../shared/widgets/vyro_download_card.dart';
import '../../data/models/download_task.dart';
import '../bloc/download_bloc.dart';
import '../bloc/download_event.dart';
import '../bloc/download_state.dart';

enum DownloadsFilter {
  inProgress,
  failed,
}

/// VYRO Downloads screen — focused active & failed download monitor.
/// Completed downloads are consolidated cleanly inside Biblioteca to eliminate duplication.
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
            .where((t) =>
                t.status == DownloadStatus.failed ||
                t.status == DownloadStatus.canceled)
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
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Descargas',
                      style: VyroTypography.headingLarge.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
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
                    icon: Icon(
                      _showSearch ? Icons.search_off_rounded : Icons.search_rounded,
                      color: _showSearch ? tokens.primary : tokens.textSecondary,
                      size: 22,
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_vert_rounded,
                      color: tokens.textSecondary,
                      size: 22,
                    ),
                    color: tokens.surface,
                    onSelected: (value) {
                      if (value == 'clear_completed') {
                        context
                            .read<DownloadBloc>()
                            .add(const ClearCompletedEvent());
                      } else if (value.startsWith('concurrency_')) {
                        final count = int.tryParse(value.split('_').last);
                        if (count != null) {
                          context
                              .read<DownloadBloc>()
                              .add(UpdateConcurrencyLimitEvent(count));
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
                ],
              ),
            ),

            if (_showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: TextField(
                  controller: _searchController,
                  autofocus: true,
                  onChanged: (v) => setState(() => _query = v),
                  style: VyroTypography.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Filtrar descargas...',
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

            // 2 Focused Pills (En curso · Fallidas)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  _FilterPill(
                    label: inProgress.isEmpty
                        ? 'En proceso'
                        : 'En proceso (${inProgress.length})',
                    active: _filter == DownloadsFilter.inProgress,
                    tokens: tokens,
                    onTap: () =>
                        setState(() => _filter = DownloadsFilter.inProgress),
                  ),
                  const SizedBox(width: 8),
                  _FilterPill(
                    label: failed.isEmpty ? 'Fallidas' : 'Fallidas (${failed.length})',
                    active: _filter == DownloadsFilter.failed,
                    tokens: tokens,
                    onTap: () =>
                        setState(() => _filter = DownloadsFilter.failed),
                  ),
                ],
              ),
            ),

            if (completedCount > 0 && widget.onGoToLibrary != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: InkWell(
                  onTap: widget.onGoToLibrary,
                  borderRadius: VyroDimensions.radiusMedium,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surface,
                      borderRadius: VyroDimensions.radiusMedium,
                      border: Border.all(color: tokens.border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.folder_copy_outlined,
                          size: 18,
                          color: tokens.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '$completedCount descarga(s) lista(s) en Biblioteca',
                            style: VyroTypography.bodySmall.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          'Abrir',
                          style: VyroTypography.label.copyWith(
                            color: tokens.primary,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: tokens.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // List / 2-Column Desktop Grid or Empty State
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
                            onPause: () => context
                                .read<DownloadBloc>()
                                .add(PauseDownloadEvent(task.id)),
                            onResume: () => context
                                .read<DownloadBloc>()
                                .add(ResumeDownloadEvent(task.id)),
                            onCancel: () => context
                                .read<DownloadBloc>()
                                .add(CancelDownloadEvent(task.id)),
                            onRetry: () => context
                                .read<DownloadBloc>()
                                .add(RetryDownloadEvent(task.id)),
                            onRemove: () => context
                                .read<DownloadBloc>()
                                .add(RemoveTaskEvent(task.id)),
                          );
                        }

                        if (constraints.maxWidth >= 820) {
                          return GridView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 14,
                              mainAxisSpacing: 12,
                              mainAxisExtent: 124,
                            ),
                            itemCount: filteredItems.length,
                            itemBuilder: (_, index) => buildCard(index),
                          );
                        }

                        return ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          itemCount: filteredItems.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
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
    final (IconData icon, String title, String subtitle) = switch (_filter) {
      DownloadsFilter.inProgress => (
          Icons.download_done_rounded,
          'Sin descargas en proceso',
          completedCount > 0
              ? 'Todas tus descargas completadas están organizadas en Biblioteca.'
              : 'Las descargas activas o en cola aparecerán aquí.',
        ),
      DownloadsFilter.failed => (
          Icons.check_circle_outline_rounded,
          'Todo en orden',
          'No tienes descargas fallidas ni canceladas.',
        ),
    };

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: tokens.surface,
                shape: BoxShape.circle,
                border: Border.all(color: tokens.border),
              ),
              child: Icon(icon, color: tokens.textSecondary, size: 30),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: VyroTypography.headingSmall.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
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

class _FilterPill extends StatelessWidget {
  final String label;
  final bool active;
  final VyroThemeTokens tokens;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.active,
    required this.tokens,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: VyroDimensions.radiusFull,
        child: AnimatedContainer(
          duration: Duration(milliseconds: tokens.reduceAnimations ? 0 : 180),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          decoration: BoxDecoration(
            color: active ? tokens.primary : tokens.surface,
            borderRadius: VyroDimensions.radiusFull,
            border: Border.all(
              color: active ? tokens.primary : tokens.border,
            ),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: VyroTypography.label.copyWith(
                fontSize: 12,
                color: active ? tokens.onPrimary : tokens.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
