import 'package:flutter/material.dart';

import '../services/storage_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.storage});

  final StorageService storage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _controller = TextEditingController();
  Map<String, bool> _platforms = <String, bool>{};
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

  Future<void> _save() async {
    await Future.wait(<Future<void>>[
      widget.storage.savePlatforms(_platforms),
      widget.storage.saveKeywords(_keywords),
    ]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تنظیمات ذخیره شد')),
    );
  }

  void _addKeyword() {
    final value = _controller.text.trim();
    if (value.isEmpty || _keywords.contains(value)) return;
    setState(() {
      _keywords = <String>[..._keywords, value];
      _controller.clear();
    });
    _save();
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('پاک‌کردن حافظهٔ پروژه‌ها'),
        content: const Text(
          'فهرست پروژه‌های ذخیره‌شده و زمان آخرین بررسی پاک می‌شود. '
          'واژه‌ها، تنظیمات و علامت‌های علاقه‌مندی/دیده‌شده دست‌نخورده می‌مانند.',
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
                const Text('منابع دلخواه را برای جست‌وجو فعال کنید.'),
                const SizedBox(height: 8),
                ..._platforms.keys.map((name) => SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(name),
                      subtitle: _sourceStatus[name] == null || _sourceStatus[name]!.isEmpty
                          ? null
                          : Text('آخرین وضعیت: ${_sourceStatus[name]}',
                              style: theme.textTheme.bodySmall),
                      value: _platforms[name] ?? false,
                      onChanged: (value) {
                        setState(() => _platforms[name] = value);
                        _save();
                      },
                    )),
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
                      .map((word) => Chip(
                            label: Text(word),
                            onDeleted: () {
                              setState(() => _keywords.remove(word));
                              _save();
                            },
                          ))
                      .toList(),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('ذخیره تنظیمات'),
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
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'برنامه اطلاعات را مستقیم از وب‌سایت‌های منبع (کارلنسر، پونیشا، پارس‌کدرز) '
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
