import 'package:flutter/material.dart';

import '../services/storage_service.dart';

/// Settings are persisted the moment they change, so there is deliberately
/// no «ذخیره تنظیمات» button and no confirmation SnackBar on every toggle.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.storage});

  final StorageService storage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _controller = TextEditingController();
  Map<String, bool> _platforms = <String, bool>{};

  /// Honest, static notes for sources that cannot behave like a normal board.
  static const Map<String, String> _sourceNotes = <String, String>{
    'حامی‌ورکس':
        'دامنهٔ این سایت اکنون به یک سایت نامرتبط هدایت می‌شود؛ برای همین پیش‌فرض خاموش است.',
    'کایا': 'فهرست پروژه‌ها را فقط با اجرای جاوااسکریپت نشان می‌دهد؛ HTML آن پروژه‌ای ندارد.',
    'انجام میدم': 'این سایت بسته‌های خدمات (کاره) منتشر می‌کند، نه پروژه‌های باز کارفرما.',
  };
  Map<String, String> _sourceStatus = <String, String>{};
  List<String> _keywords = <String>[];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final values = await Future.wait(<Future<Object?>>[
      widget.storage.loadPlatforms(),
      widget.storage.loadKeywords(),
      widget.storage.loadSourceStatus(),
    ]);
    if (!mounted) return;
    setState(() {
      _platforms = values[0] as Map<String, bool>;
      _keywords = values[1] as List<String>;
      _sourceStatus = values[2] as Map<String, String>;
      _loaded = true;
    });
  }

  Future<void> _setPlatform(String name, bool value) async {
    setState(() => _platforms[name] = value);
    await widget.storage.savePlatforms(_platforms);
    // Layout/theme stability: no SnackBar, the switch itself is the feedback.
  }

  Future<void> _addKeyword() async {
    final value = _controller.text.trim();
    if (value.isEmpty || _keywords.contains(value)) return;
    setState(() {
      _keywords = <String>[..._keywords, value];
      _controller.clear();
    });
    await widget.storage.saveKeywords(_keywords);
  }

  Future<void> _removeKeyword(String word) async {
    setState(() => _keywords = <String>[..._keywords]..remove(word));
    await widget.storage.saveKeywords(_keywords);
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('پاک‌کردن حافظهٔ پروژه‌ها'),
        content: const Text(
          'فهرست پروژه‌های ذخیره‌شده و زمان آخرین بررسی پاک می‌شود. '
          'واژه‌ها، تنظیمات، پروژه‌های علاقه‌مندی و علامت دیده‌شده دست‌نخورده می‌مانند.',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('پاک کن')),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.storage.clearProjectCache();
    if (!mounted) return;
    setState(() => _sourceStatus = <String, String>{});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('حافظهٔ پروژه‌ها پاک شد')),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('تنظیمات')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: <Widget>[
                Text('منابع دریافت', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text('تغییرات بلافاصله ذخیره می‌شوند.'),
                const SizedBox(height: 8),
                ..._platforms.keys.map(
                  (name) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(name),
                    subtitle: _sourceStatus[name] == null || _sourceStatus[name]!.isEmpty
                        ? (_sourceNotes[name] == null
                            ? null
                            : Text(
                                _sourceNotes[name]!,
                                style: theme.textTheme.bodySmall,
                              ))
                        : Text(
                            'آخرین وضعیت: ${_sourceStatus[name]}',
                            style: theme.textTheme.bodySmall,
                          ),
                    // Unavailable sources stay visible (so the reason is
                    // discoverable) but cannot be switched on: the scraper
                    // would only report the same failure again.
                    value: _platforms[name] ?? false,
                    onChanged: StorageService.disabledByDefaultPlatforms.contains(name)
                        ? null
                        : (value) => _setPlatform(name, value),
                  ),
                ),
                const Divider(height: 32),
                Text('واژه‌های کلیدی', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'این واژه‌ها روی دستگاه ذخیره می‌شوند و برای جست‌وجوی سریع در صفحهٔ اصلی قابل انتخاب‌اند.',
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addKeyword(),
                        decoration: const InputDecoration(
                          labelText: 'مثلاً طراحی رابط کاربری',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(onPressed: _addKeyword, icon: const Icon(Icons.add)),
                  ],
                ),
                const SizedBox(height: 8),
                if (_keywords.isEmpty) const Text('هنوز واژه‌ای اضافه نشده است.'),
                Wrap(
                  spacing: 8,
                  children: _keywords
                      .map(
                        (word) => Chip(
                          label: Text(word),
                          onDeleted: () => _removeKeyword(word),
                        ),
                      )
                      .toList(),
                ),
                const Divider(height: 32),
                Text('حافظهٔ محلی', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'پروژه‌های دریافت‌شده روی همین دستگاه ذخیره می‌شوند تا بدون اینترنت هم قابل مرور باشند.',
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _clearCache,
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text('پاک‌کردن پروژه‌های ذخیره‌شده'),
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'برنامه اطلاعات را مستقیم از وب‌سایت‌های منبع (کارلنسر، پونیشا، '
                      'پارس‌کدرز، لنسریفای، پارس‌فریلنسر، تایپیران، کافه پروژه، '
                      'انجام میدم، کایا) '
                      'دریافت می‌کند و هیچ داده‌ای به سرور دیگری ارسال نمی‌شود. '
                      'اگر سایتی درخواست خودکار را مسدود کند (Cloudflare، آروان‌کلاد یا کد امنیتی)، '
                      'همان منبع خالی می‌ماند و پیام دقیق در «وضعیت منابع» نمایش داده می‌شود؛ '
                      'هیچ پروژهٔ ساختگی نمایش داده نمی‌شود.',
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
