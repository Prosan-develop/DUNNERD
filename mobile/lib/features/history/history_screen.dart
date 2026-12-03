/// Phase 3 — Job history and backend event feed (filterable).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../utils/utils.dart';
import '../../widgets/widgets.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(length: 2, vsync: this);
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _tab.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.read(jobsProvider.notifier).refresh();
    ref.read(historyProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final jobsAsync = ref.watch(jobsProvider);
    final historyAsync = ref.watch(historyProvider);
    final projectsAsync = ref.watch(projectsProvider);

    final projectNames = <int, String>{
      for (final p in (projectsAsync.valueOrNull ?? const <Project>[]))
        p.id: p.name,
    };

    final q = _query.trim().toLowerCase();
    final jobs = (jobsAsync.valueOrNull ?? const <Job>[]).where((j) {
      if (q.isEmpty) return true;
      final pid = j.projectId;
      final proj = pid != null ? (projectNames[pid] ?? '') : '';
      return '${Formatters.jobType(j.type)} ${j.type} ${j.status} ${j.stage} $proj'
          .toLowerCase()
          .contains(q);
    }).toList();

    final events = (historyAsync.valueOrNull ?? const <HistoryItem>[]).where((h) {
      if (q.isEmpty) return true;
      return '${h.event} ${_pretty(h.detail)}'.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _query = v),
          decoration: const InputDecoration(
            hintText: 'Filter by type, status, project…',
            isDense: true,
            prefixIcon: Icon(Icons.search, size: 20),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _refresh,
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          tabs: const [Tab(text: 'Jobs'), Tab(text: 'Events')],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          // ------------------------------------------------------- Jobs tab
          RefreshIndicator(
            onRefresh: () => ref.read(jobsProvider.notifier).refresh(),
            child: jobsAsync.isLoading && jobs.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 80),
                      Center(child: CircularProgressIndicator()),
                    ],
                  )
                : jobs.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 80),
                          EmptyState(
                            icon: Icons.history,
                            title: 'No jobs yet',
                            subtitle:
                                'Jobs you start (translation, recap, render, voice) will show up here.',
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        itemCount: jobs.length,
                        itemBuilder: (_, i) => _jobCard(jobs[i], projectNames),
                      ),
          ),
          // ----------------------------------------------------- Events tab
          RefreshIndicator(
            onRefresh: () => ref.read(historyProvider.notifier).refresh(),
            child: historyAsync.isLoading && events.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 80),
                      Center(child: CircularProgressIndicator()),
                    ],
                  )
                : events.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 80),
                          EmptyState(
                            icon: Icons.notifications_none,
                            title: 'No events',
                            subtitle:
                                'Backend events like job completions will appear here.',
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        itemCount: events.length,
                        itemBuilder: (_, i) => _eventCard(events[i]),
                      ),
          ),
        ],
      ),
    );
  }

  // ============================================================= widgets

  Widget _jobCard(Job job, Map<int, String> projectNames) {
    final pid = job.projectId;
    final projName = pid != null ? projectNames[pid] : null;
    final timestamps = Formatters.timestamp(job.createdAt) +
        (job.finishedAt.isNotEmpty
            ? '  →  ${Formatters.timestamp(job.finishedAt)}'
            : '');
    return KiksmaCard(
      margin: const EdgeInsets.only(bottom: 10),
      onTap: job.projectId != null
          ? () => context.go('/projects/${job.projectId}')
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_typeIcon(job.type), size: 18, color: AppColors.cyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${Formatters.jobType(job.type)} · #${job.id}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700)),
              ),
              StatusChip(job.status,
                  kind: StatusChip.kindOf(job.status, job.stage), small: true),
            ],
          ),
          const SizedBox(height: 6),
          Text(projName ?? 'No linked project',
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12.5)),
          const SizedBox(height: 4),
          Text(timestamps,
              style: const TextStyle(
                  color: AppColors.textMuted, fontSize: 11.5)),
          if (!job.isTerminal) ...[
            const SizedBox(height: 10),
            JobProgressBar(
                progress: job.progress,
                stage: job.stage,
                etaSeconds: job.etaSeconds),
          ],
          if (job.status == AppConstants.statusFailed &&
              job.error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(job.error,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.red, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _eventCard(HistoryItem h) {
    final (IconData, Color) meta = switch (h.event) {
      'job_completed' => (Icons.check_circle, AppColors.green),
      'job_failed' => (Icons.error, AppColors.red),
      _ => (Icons.info, AppColors.cyan),
    };
    final pretty = _pretty(h.detail);
    return KiksmaCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(meta.$1, size: 18, color: meta.$2),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_humanEvent(h.event),
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
              ),
              Text(Formatters.timestamp(h.createdAt),
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11)),
            ],
          ),
          if (pretty.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.panel,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(pretty,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 10.5,
                      height: 1.4)),
            ),
          ],
        ],
      ),
    );
  }

  // ============================================================== helpers

  IconData _typeIcon(String type) => switch (type) {
        'translate' => Icons.translate,
        'recap' => Icons.auto_stories,
        'render' => Icons.movie_creation_outlined,
        'tts' => Icons.record_voice_over_outlined,
        _ => Icons.work_outline,
      };

  String _humanEvent(String event) {
    if (event.isEmpty) return 'Event';
    final human = event.replaceAll('_', ' ');
    return human[0].toUpperCase() + human.substring(1);
  }

  String _pretty(Map<String, dynamic> detail) {
    if (detail.isEmpty) return '';
    try {
      return const JsonEncoder.withIndent('  ').convert(detail);
    } catch (_) {
      return detail.toString();
    }
  }
}
