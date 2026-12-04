import 'package:app_brand_kit/app_brand_kit.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppBrandKit.initialize();
  runApp(const BrandKitExampleApp());
}

class BrandKitExampleApp extends StatelessWidget {
  const BrandKitExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'app_brand_kit Example',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF155E36),
        useMaterial3: true,
      ),
      home: const BrandKitHomePage(),
    );
  }
}

class BrandKitHomePage extends StatefulWidget {
  const BrandKitHomePage({super.key});

  @override
  State<BrandKitHomePage> createState() => _BrandKitHomePageState();
}

class _BrandKitHomePageState extends State<BrandKitHomePage> {
  BrandCapabilities? _caps;
  String? _currentIcon;
  BrandSwitchResult? _lastResult;
  bool _busy = false;

  static const _icons = [
    (id: null, label: 'Default', asset: 'assets/icons/default.png'),
    (id: 'pizza', label: 'Pizza', asset: 'assets/icons/pizza.png'),
    (id: 'burger', label: 'Burger', asset: 'assets/icons/burger.png'),
    (id: 'pancake', label: 'Pancake', asset: 'assets/icons/pancake.png'),
  ];

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final caps = await AppBrandKit.getCapabilities();
    final current = await AppBrandKit.getCurrentIcon();
    if (!mounted) return;
    setState(() {
      _caps = caps;
      _currentIcon = current;
    });
  }

  Future<void> _applyIcon(String? iconName) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = iconName == null
          ? await AppBrandKit.resetIconWithResult()
          : await AppBrandKit.setIconWithResult(iconName);
      final current = await AppBrandKit.getCurrentIcon();
      if (!mounted) return;
      setState(() {
        _lastResult = res;
        _currentIcon = current;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final caps = _caps;
    return Scaffold(
      appBar: AppBar(title: const Text('app_brand_kit Runtime Icons')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 720;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Platform: ${caps?.platform.toUpperCase() ?? '...'}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Active Icon: ${_currentIcon ?? 'default'}',
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                            if (caps?.notes != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                caps!.notes!,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (caps != null && caps.hasAnyRuntimeSupport) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Select Runtime Icon',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: _busy ? null : () => _applyIcon('invalid_missing_icon'),
                                child: const Text('Test Invalid'),
                              ),
                              OutlinedButton(
                                onPressed: _busy ? null : () => _applyIcon(null),
                                child: const Text('Reset'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: isWide ? 4 : 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 1.1,
                        children: _icons.map((item) {
                          final selected = _currentIcon == item.id;
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _busy ? null : () => _applyIcon(item.id),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.grey.shade300,
                                  width: selected ? 2.5 : 1,
                                ),
                              ),
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Image.asset(item.asset, width: 52, height: 52),
                                  const SizedBox(height: 8),
                                  Text(
                                    item.label,
                                    style: TextStyle(
                                      fontWeight: selected
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ] else if (caps != null) ...[
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Runtime icon switching is not supported on this platform.',
                          ),
                        ),
                      ),
                    ],
                    if (_lastResult != null) ...[
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Last Operation Result',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 6),
                              Text('Status: ${_lastResult!.status.name}'),
                              Text('Requested: ${_lastResult!.requestedIcon ?? 'default'}'),
                              Text('Applied: ${_lastResult!.appliedIcon ?? 'default'}'),
                              Text('Pending: ${_lastResult!.pendingIcon ?? 'none'}'),
                              Text('Persisted: ${_lastResult!.persistedIcon ?? 'default'}'),
                              Text('OS Verified: ${_lastResult!.osVerified}'),
                              if (_lastResult!.message != null)
                                Text('Message: ${_lastResult!.message}'),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (caps != null) ...[
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _capChip('Launcher', caps.launcherIcon),
                              _capChip('Dock', caps.dockIcon),
                              _capChip('Window', caps.windowIcon),
                              _capChip('Taskbar', caps.taskbarIcon),
                              _capChip('Favicon', caps.browserFavicon),
                              _capChip('PWA', caps.installedPwaIcon),
                              _capChip('Shortcut', caps.shortcutIcon),
                              _capChip('Immediate', caps.immediateSwitch),
                              _capChip('Deferred', caps.deferredSwitch),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _capChip(String label, BrandCapabilitySupport support) {
    return Chip(
      label: Text('$label: ${support.name}'),
    );
  }
}
