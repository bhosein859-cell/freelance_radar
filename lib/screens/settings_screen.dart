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
  Map<String, bool> _platforms = {};
  List<String> _keywords = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([widget.storage.loadPlatforms(), widget.storage.loadKeywords()]);
    if (!mounted) return;
    setState(() {
      _platforms = results[0] as Map<String, bool>;
      _keywords = results[1] as List<String>;
      _loaded = true;
    });
  }

  Future<void> _save() async {
    await Future.wait([widget.storage.savePlatforms(_platforms), widget.storage.saveKeywords(_keywords)]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تنظیمات ذخیره شد')));
  }

  void _addKeyword() {
    final value = _controller.text.trim();
    if (value.isEmpty || _keywords.contains(value)) return;
    setState(() { _keywords = [..._keywords, value]; _controller.clear(); });
    _save();
  }

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تنظیمات')),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(20), children: [
                Text('منابع دریافت', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text('منابع دلخواه را برای جست‌وجو فعال کنید.'),
                const SizedBox(height: 8),
                ..._platforms.keys.toList().map((name) => SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(name),
                      value: _platforms[name] ?? false,
                      onChanged: (value) { setState(() => _platforms[name] = value); _save(); },
                    )),
                const Divider(height: 32),
                Text('واژه‌های کلیدی', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text('این واژه‌ها روی دستگاه ذخیره می‌شوند و برای جست‌وجوی سریع در صفحهٔ اصلی قابل انتخاب‌اند.'),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextField(controller: _controller, textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addKeyword(), decoration: const InputDecoration(labelText: 'مثلاً طراحی رابط کاربری', border: OutlineInputBorder()))),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: _addKeyword, icon: const Icon(Icons.add)),
                ]),
                const SizedBox(height: 8),
                if (_keywords.isEmpty) const Text('هنوز واژه‌ای اضافه نشده است.'),
                Wrap(spacing: 8, children: _keywords.map((word) => Chip(
                  label: Text(word), onDeleted: () { setState(() => _keywords.remove(word)); _save(); },
                )).toList()),
                const SizedBox(height: 16),
                FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save_outlined), label: const Text('ذخیره تنظیمات')),
                const SizedBox(height: 20),
                const Card(child: Padding(padding: EdgeInsets.all(16), child: Text(
                  'اطلاعات پروژه و تنظیمات فقط روی همین دستگاه نگه‌داری می‌شوند. دریافت اطلاعات مستقیماً از وب‌سایت‌های منبع انجام می‌شود؛ ممکن است تغییرات سایت یا محدودیت‌های ضدربات مانع دریافت شوند.',
                ))),
              ]),
      );
}
