import 'dart:async';

import 'package:biyuya/src/core/presentation/dialogs/confirm_action_dialog.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/widgets/empty_view.dart';
import 'package:biyuya/src/core/presentation/widgets/error_view.dart';
import 'package:biyuya/src/features/projects/domain/entities/project.dart';
import 'package:biyuya/src/features/projects/domain/entities/project_contribution.dart';
import 'package:biyuya/src/features/projects/domain/utils/project_math.dart';
import 'package:biyuya/src/features/projects/presentation/controllers/project_controller.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_entry_sheet.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_entry_tile.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_section_header.dart';
import 'package:biyuya/src/features/projects/presentation/widgets/project_summary_card.dart';
import 'package:biyuya/src/features/projects/provider/project_by_id_provider.dart';
import 'package:biyuya/src/features/projects/provider/project_contributions_provider.dart';
import 'package:biyuya/src/navigation/routes/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Detalle de una meta: resumen, historial de movimientos y alta de aportes.
class ProjectDetailView extends ConsumerWidget {
  const new({required this.projectId, super.key});

  final int projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectAsync = ref.watch(projectByIdProvider(id: projectId));

    return projectAsync.when(
      data: (project) {
        if (project == null) {
          return const _ProjectNotFoundView();
        }
        final contributionsAsync = ref.watch(
          projectContributionsProvider(projectId: projectId),
        );
        return contributionsAsync.when(
          data: (contributions) => _ProjectDetailContent(
            project: project,
            contributions: contributions,
          ),
          loading: () => const _ProjectLoadingView(),
          error: (error, _) => Scaffold(
            appBar: AppBar(title: const Text('Meta')),
            body: ErrorView(
              title: 'No se pudieron cargar los movimientos',
              message: friendlyError(error),
              retryLabel: 'Reintentar',
              onRetry: () => ref.invalidate(
                projectContributionsProvider(projectId: projectId),
              ),
            ),
          ),
        );
      },
      loading: () => const _ProjectLoadingView(),
      // Un fallo de red ya no se disfraza de "no encontrada" (ver
      // projectByIdProvider): muestra el error real con reintento.
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('Meta')),
        body: ErrorView(
          title: 'No se pudo cargar la meta',
          message: friendlyError(error),
          retryLabel: 'Reintentar',
          onRetry: () => ref.invalidate(projectByIdProvider(id: projectId)),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Estados
// ---------------------------------------------------------------------------

class _ProjectLoadingView extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Meta')),
      body: const Center(child: CircularProgressIndicator()),
    );
  }
}

class _ProjectNotFoundView extends StatelessWidget {
  const new();

  /// `maybePop` devuelve un Future: sin catchError un fallo queda mudo.
  void _goBack(BuildContext context) {
    unawaited(
      Navigator.of(context).maybePop().catchError((Object e, StackTrace st) {
        debugPrint('Project not-found back error: $e\n$st');
        return false;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Meta')),
      body: EmptyView(
        title: 'Meta no encontrada',
        message: 'Puede que la hayas eliminado o archivado',
        actionLabel: 'Volver',
        onAction: () => _goBack(context),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Contenido
// ---------------------------------------------------------------------------

class _ProjectDetailContent extends StatelessWidget {
  const new({required this.project, required this.contributions});

  final Project project;
  final List<ProjectContribution> contributions;

  @override
  Widget build(BuildContext context) {
    // Una sola lectura del reloj para todo el subtree.
    final progress = computeProjectProgress(
      project: project,
      contributions: contributions,
      now: DateTime.now(),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [_ProjectMenu(project: project)],
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
            sliver: SliverToBoxAdapter(
              child: ProjectSummaryCard(project: project, progress: progress),
            ),
          ),
          SliverToBoxAdapter(
            child: ProjectSectionHeader(
              title: 'Historial',
              subtitle: '${contributions.length} movimientos',
            ),
          ),
          if (contributions.isEmpty)
            SliverToBoxAdapter(
              child: _EmptyHistory(onAdd: () => _showSheet(context)),
            )
          else
            SliverList.builder(
              itemCount: contributions.length,
              itemBuilder: (context, index) {
                final entry = contributions[index];
                return ProjectEntryTile(
                  key: ValueKey<int>(entry.id),
                  entry: entry,
                  onTap: () => _showSheet(context, entry: entry),
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
      bottomNavigationBar: _AddContributionBar(
        project: project,
        onPressed: () => _showSheet(context),
      ),
    );
  }

  void _showSheet(BuildContext context, {ProjectContribution? entry}) {
    unawaited(
      ProjectEntrySheet.show(
        context,
        projectId: project.id,
        projectName: project.name,
        entry: entry,
      ).catchError((Object e, StackTrace st) {
        debugPrint('Project entry sheet error: $e\n$st');
      }),
    );
  }
}

/// Historial vacío con atajo al alta de aporte.
class _EmptyHistory extends StatelessWidget {
  const new({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Todavía no hay aportes',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          TextButton(onPressed: onAdd, child: const Text('Aportar')),
        ],
      ),
    );
  }
}

/// CTA fija de aporte; deshabilitada cuando la meta no está activa.
class _AddContributionBar extends StatelessWidget {
  const new({required this.project, required this.onPressed});

  final Project project;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = project.status == ProjectStatus.active;
    final helper = switch (project.status) {
      ProjectStatus.active => null,
      ProjectStatus.completed => 'Meta completada',
      ProjectStatus.archived => 'Meta archivada',
    };

    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ElevatedButton.icon(
              onPressed: enabled ? onPressed : null,
              icon: const Icon(Icons.add),
              label: const Text('Aportar'),
            ),
            if (helper != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 4),
                child: Text(
                  helper,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Menú de acciones
// ---------------------------------------------------------------------------

enum _ProjectMenuAction { edit, complete, archive, reactivate }

class _ProjectMenu extends ConsumerWidget {
  const new({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Mantiene vivo el controller durante changeStatus: solo se lee con
    // `ref.read(...notifier)` y, si se autoDisposea a mitad del await, el
    // cambio se aplicaba en el servidor pero la UI lo reportaba como fallo.
    ref.watch(projectControllerProvider);
    final isArchived = project.status == ProjectStatus.archived;

    return PopupMenuButton<_ProjectMenuAction>(
      tooltip: 'Opciones de la meta',
      onSelected: (action) => _onSelected(context, ref, action),
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _ProjectMenuAction.edit,
          child: Text('Editar meta'),
        ),
        if (project.status == ProjectStatus.active)
          const PopupMenuItem(
            value: _ProjectMenuAction.complete,
            child: Text('Marcar como completada'),
          ),
        if (isArchived)
          const PopupMenuItem(
            value: _ProjectMenuAction.reactivate,
            child: Text('Reactivar'),
          )
        else
          const PopupMenuItem(
            value: _ProjectMenuAction.archive,
            child: Text('Archivar'),
          ),
      ],
    );
  }

  void _onSelected(
    BuildContext context,
    WidgetRef ref,
    _ProjectMenuAction action,
  ) {
    unawaited(
      _run(context, ref, action).catchError((Object e, StackTrace st) {
        debugPrint('Project action error: $e\n$st');
      }),
    );
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    _ProjectMenuAction action,
  ) async {
    switch (action) {
      case _ProjectMenuAction.edit:
        unawaited(
          context.push(AppRoute.projectEdit('${project.id}')).catchError((
            Object e,
            StackTrace st,
          ) {
            debugPrint('Project edit navigation error: $e\n$st');
            return null;
          }),
        );
      case _ProjectMenuAction.complete:
        await _changeStatus(
          context,
          ref,
          ProjectStatus.completed,
          title: 'Marcar como completada',
          content: 'La meta pasa a completada. Podés reactivarla después.',
          confirmLabel: 'Completar',
          successMessage: 'Meta completada',
        );
      case _ProjectMenuAction.archive:
        await _changeStatus(
          context,
          ref,
          ProjectStatus.archived,
          title: 'Archivar meta',
          content: 'La meta se archiva y deja de aparecer entre las activas.',
          confirmLabel: 'Archivar',
          successMessage: 'Meta archivada',
        );
      case _ProjectMenuAction.reactivate:
        await _changeStatus(
          context,
          ref,
          ProjectStatus.active,
          title: 'Reactivar meta',
          content: 'La meta vuelve a estar activa y admite nuevos aportes.',
          confirmLabel: 'Reactivar',
          successMessage: 'Meta reactivada',
        );
    }
  }

  Future<void> _changeStatus(
    BuildContext context,
    WidgetRef ref,
    ProjectStatus status, {
    required String title,
    required String content,
    required String confirmLabel,
    required String successMessage,
  }) async {
    final confirmed = await showConfirmActionDialog(
      context: context,
      title: title,
      content: content,
      confirmLabel: confirmLabel,
    );
    if (!confirmed || !context.mounted) {
      return;
    }

    final notifier = ref.read(projectControllerProvider.notifier);
    final loaded =
        ref.read(projectControllerProvider).value ?? const <Project>[];
    if (!loaded.any((candidate) => candidate.id == project.id)) {
      // changeStatus busca el proyecto en la lista del controller: si esta
      // pantalla no pasó por la lista, hay que cargarla primero.
      await notifier.load();
      if (!context.mounted) {
        return;
      }
    }

    final ok = await notifier.changeStatus(id: project.id, status: status);
    if (!context.mounted) {
      return;
    }
    if (!ok) {
      final error = ref.read(projectControllerProvider).error;
      context.showErrorSnackBar(
        error == null ? 'No se pudo actualizar la meta' : friendlyError(error),
      );
      return;
    }
    context.showSuccessSnackBar(successMessage);
  }
}
