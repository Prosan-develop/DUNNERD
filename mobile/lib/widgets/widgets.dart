/// Reusable UI components (Phase 2 design system).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/app_theme.dart';

class KiksmaCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  const KiksmaCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: margin,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const SectionHeader(this.title, {super.key, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Row(
        children: [
          Container(width: 3, height: 18, decoration: BoxDecoration(
            color: AppColors.cyan, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title,
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700)),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  final String label;
  final JobStatusKind kind;
  final bool small;

  const StatusChip(this.label, {super.key, required this.kind, this.small = false});

  static JobStatusKind kindOf(String status, String stage) {
    switch (status) {
      case AppConstants.statusCompleted:
        return JobStatusKind.success;
      case AppConstants.statusFailed:
        return JobStatusKind.error;
      case AppConstants.statusCancelled:
        return JobStatusKind.muted;
      case AppConstants.statusProcessing:
        return JobStatusKind.active;
      default:
        return JobStatusKind.waiting;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = switch (kind) {
      JobStatusKind.success => AppColors.green,
      JobStatusKind.error => AppColors.red,
      JobStatusKind.active => AppColors.cyan,
      JobStatusKind.waiting => AppColors.amber,
      JobStatusKind.muted => AppColors.textMuted,
    };
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: small ? 8 : 10, vertical: small ? 3 : 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (kind == JobStatusKind.active) ...[
            SizedBox(
              width: small ? 9 : 11,
              height: small ? 9 : 11,
              child: const CircularProgressIndicator(strokeWidth: 1.6),
            ),
            const SizedBox(width: 6),
          ],
          Text(label,
              style: TextStyle(
                  color: color,
                  fontSize: small ? 10.5 : 12,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

enum JobStatusKind { success, error, active, waiting, muted }

class PrimaryActionButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color color;
  final bool expanded;

  const PrimaryActionButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.color = AppColors.green,
    this.expanded = false,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 19),
      label: Text(label),
      style: ElevatedButton.styleFrom(backgroundColor: color),
    );
  }
}

class GhostButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color color;

  const GhostButton(this.label,
      {super.key, this.icon, this.onPressed, this.color = AppColors.cyan});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(foregroundColor: color),
    );
  }
}

class LabeledSlider extends StatelessWidget {
  final String title;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) display;
  final ValueChanged<double> onChanged;

  const LabeledSlider({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.display,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.panel,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(display(value),
                  style: const TextStyle(
                      color: AppColors.cyan,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class SettingTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const SettingTile({super.key, required this.title, this.subtitle, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class DropdownSetting<T> extends StatelessWidget {
  final String title;
  final T value;
  final Map<String, T> options;
  final ValueChanged<T?> onChanged;

  const DropdownSetting({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final entries = options.entries.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: options.containsValue(value)
                  ? value
                  : entries.first.value,
              isExpanded: true,
              dropdownColor: AppColors.surface,
              items: [
                for (final e in entries)
                  DropdownMenuItem<T>(value: e.value, child: Text(e.key,
                      style: const TextStyle(fontSize: 14))),
              ],
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class SwitchSetting extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const SwitchSetting({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      color: AppColors.textPrimary, fontSize: 14.5,
                      fontWeight: FontWeight.w600)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!,
                    style: const TextStyle(
                        color: AppColors.textMuted, fontSize: 12)),
              ],
            ],
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 56, color: AppColors.textMuted),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13.5)),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

class JobProgressBar extends StatelessWidget {
  final double progress;
  final String stage;
  final double? etaSeconds;

  const JobProgressBar({super.key, required this.progress, required this.stage, this.etaSeconds});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress.clamp(0, 100).toDouble() / 100,
            minHeight: 7,
            backgroundColor: AppColors.panel,
            valueColor: const AlwaysStoppedAnimation(AppColors.cyan),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                AppConstants.stages[stage] ?? _humanize(stage),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 11.5),
              ),
            ),
            Text(
              '${progress.toStringAsFixed(0)}%'
              '${etaSeconds != null && etaSeconds! > 1 ? ' · ${_eta(etaSeconds!)}' : ''}',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
            ),
          ],
        ),
      ],
    );
  }

  static String _humanize(String s) =>
      s.isEmpty ? 'Waiting' : s.replaceAll('_', ' ').toUpperCase();

  static String _eta(double seconds) {
    if (seconds < 60) return '~${seconds.round()}s left';
    if (seconds < 3600) return '~${(seconds / 60).round()}m left';
    return '~${(seconds / 3600).toStringAsFixed(1)}h left';
  }
}

Future<bool> confirmDialog(BuildContext context, String title, String message,
    {String confirmLabel = 'Confirm', bool dangerous = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
              backgroundColor: dangerous ? AppColors.red : AppColors.green),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}

void copyToClipboard(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  showSnack(context, 'Copied to clipboard');
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message, style: const TextStyle(color: AppColors.textPrimary)),
    backgroundColor: error ? const Color(0xFF7F1D1D) : AppColors.panel,
    behavior: SnackBarBehavior.floating,
  ));
}
