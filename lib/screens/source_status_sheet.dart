import 'package:flutter/material.dart';

import '../scrapers/scrape_result.dart';

/// Bottom sheet that explains, per source, what happened during the last
/// refresh: status kind, HTTP code, Persian message and technical details.
class SourceStatusSheet extends StatelessWidget {
  const SourceStatusSheet({
    super.key,
    required this.results,
    required this.onRetry,
  });

  final List<ScrapeResult> results;
  final VoidCallback onRetry;

  static Future<void> show(
    BuildContext context, {
    required List<ScrapeResult> results,
    required VoidCallback onRetry,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SourceStatusSheet(results: results, onRetry: onRetry),
    );
  }

  Color _statusColor(BuildContext context, ScrapeStatus status) {
    final scheme = Theme.of(context).colorScheme;
    if (status == ScrapeStatus.success) return scheme.primary;
    if (status == ScrapeStatus.empty) return scheme.tertiary;
    return scheme.error;
  }

  IconData _statusIcon(ScrapeStatus status) {
    switch (status) {
      case ScrapeStatus.success:
        return Icons.check_circle_outline;
      case ScrapeStatus.empty:
        return Icons.inbox_outlined;
      case ScrapeStatus.blocked:
        return Icons.shield_outlined;
      case ScrapeStatus.rateLimited:
        return Icons.hourglass_bottom;
      case ScrapeStatus.notFound:
        return Icons.link_off;
      case ScrapeStatus.forbidden:
        return Icons.lock_outline;
      case ScrapeStatus.serverError:
        return Icons.dns_outlined;
      case ScrapeStatus.timeout:
        return Icons.timer_off_outlined;
      case ScrapeStatus.networkError:
        return Icons.wifi_off;
      case ScrapeStatus.parseError:
        return Icons.code_off;
      case ScrapeStatus.unavailable:
        return Icons.public_off;
      case ScrapeStatus.unknown:
        return Icons.help_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('وضعیت منابع', style: theme.textTheme.titleLarge),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onRetry();
                    },
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('تلاش دوباره'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'هیچ داده‌ای برای جبران خطا ساخته نمی‌شود؛ اگر منبعی پاسخ نداد، فهرست آن خالی می‌ماند.',
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.black54),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text('هنوز بررسی‌ای انجام نشده است.', textAlign: TextAlign.center),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: results.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final result = results[index];
                          final color = _statusColor(context, result.status);
                          return Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: color.withValues(alpha: .35)),
                              color: color.withValues(alpha: .06),
                            ),
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(_statusIcon(result.status), size: 18, color: color),
                                    const SizedBox(width: 8),
                                    Text(result.sourceName,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(fontWeight: FontWeight.w700)),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: .14),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(result.status.persianLabel,
                                          style: TextStyle(fontSize: 11, color: color)),
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${result.projects.length} پروژه',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                                if (result.statusCode != null) ...[
                                  const SizedBox(height: 6),
                                  Text('کد پاسخ HTTP: ${result.statusCode}',
                                      style: theme.textTheme.bodySmall),
                                ],
                                if (result.elapsed.inMilliseconds > 0) ...[
                                  const SizedBox(height: 2),
                                  Text('زمان پاسخ: ${result.elapsed.inMilliseconds} میلی‌ثانیه',
                                      style: theme.textTheme.bodySmall),
                                ],
                                if (result.hasError) ...[
                                  const SizedBox(height: 8),
                                  Text(result.errorMessage!,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(color: scheme.error, height: 1.6)),
                                ],
                                if (result.debugDetails != null) ...[
                                  const SizedBox(height: 6),
                                  ExpansionTile(
                                    tilePadding: EdgeInsets.zero,
                                    childrenPadding: EdgeInsets.zero,
                                    dense: true,
                                    title: Text('جزئیات فنی', style: theme.textTheme.bodySmall),
                                    children: [
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: SelectableText(
                                          result.debugDetails!,
                                          textDirection: TextDirection.ltr,
                                          style: const TextStyle(fontSize: 11, height: 1.4),
                                        ),
                                      ),
                                      if (result.attemptedUrls.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Align(
                                          alignment: Alignment.centerLeft,
                                          child: SelectableText(
                                            result.attemptedUrls.join('\n'),
                                            textDirection: TextDirection.ltr,
                                            style: const TextStyle(fontSize: 11, height: 1.4),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
