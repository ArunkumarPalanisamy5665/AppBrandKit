import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

Future<void> main(List<String> args) async {
  final projectRoot = Directory.current.path;
  final pubspecFile = File(p.join(projectRoot, 'pubspec.yaml'));

  if (!pubspecFile.existsSync()) {
    stderr.writeln('Error: pubspec.yaml not found in $projectRoot');
    exit(1);
  }

  final rawYaml = loadYaml(pubspecFile.readAsStringSync());
  final hasYamlSection =
      rawYaml is YamlMap && rawYaml.containsKey('app_brand_kit');

  String mode = 'all';
  String? overrideValue;
  List<String>? platforms;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--help' || arg == '-h') {
      _printUsage();
      exit(0);
    } else if (const {'all', 'icon', 'name', 'package'}.contains(arg)) {
      mode = arg;
    } else if (arg == '--platform' && i + 1 < args.length) {
      platforms = _parsePlatforms(args[i + 1]);
      i++;
    } else if (arg.startsWith('--platform=')) {
      platforms = _parsePlatforms(arg.substring('--platform='.length));
    } else if (!arg.startsWith('-')) {
      overrideValue = arg;
    }
  }

  if (mode == 'all' && overrideValue != null) {
    mode = _inferModeFromValue(overrideValue);
  }

  if (!hasYamlSection && overrideValue == null) {
    stderr.writeln(
      'Error: No "app_brand_kit:" section found in ${pubspecFile.path}',
    );
    exit(1);
  }

  final packageUri = await Isolate.resolvePackageUri(
    Uri.parse('package:app_brand_kit/app_brand_kit.dart'),
  );
  if (packageUri == null) {
    stderr.writeln('Error: Could not resolve app_brand_kit package location.');
    exit(1);
  }

  final packageRoot = p.dirname(p.dirname(packageUri.toFilePath()));
  final scriptPath = p.join(packageRoot, 'scripts', 'brand_generator.py');

  if (!File(scriptPath).existsSync()) {
    stderr.writeln('Error: Python generator not found at $scriptPath');
    exit(1);
  }

  final config = hasYamlSection
      ? Map<String, dynamic>.from(_yamlToJson(rawYaml['app_brand_kit']) as Map)
      : <String, dynamic>{};

  if (overrideValue != null) {
    final key = switch (mode) {
      'package' => 'package_name',
      'name' => 'app_name',
      'icon' => 'app_icon',
      _ => null,
    };
    if (key != null) {
      if (platforms == null || platforms.isEmpty) {
        config[key] = overrideValue;
      } else {
        final platMap = Map<String, dynamic>.from(
          (config['platforms'] as Map?) ?? <String, dynamic>{},
        );
        for (final plat in platforms) {
          final entry = Map<String, dynamic>.from(
            (platMap[plat] as Map?) ?? <String, dynamic>{},
          );
          entry[key] = overrideValue;
          platMap[plat] = entry;
        }
        config['platforms'] = platMap;
      }
    }
  }

  final payload = <String, dynamic>{
    'project_root': projectRoot,
    'mode': mode,
    'platforms_filter': platforms,
    'config': config,
  };

  final tempDir = await Directory.systemTemp.createTemp('app_brand_kit_');
  final configFile = File(p.join(tempDir.path, 'config.json'));
  await configFile.writeAsString(jsonEncode(payload));

  try {
    final pythonCmd = Platform.isWindows ? 'python' : 'python3';
    final result = await Process.run(
      pythonCmd,
      [scriptPath, configFile.path],
      runInShell: true,
    );
    stdout.write(result.stdout);
    stderr.write(result.stderr);
    exit(result.exitCode);
  } finally {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  }
}

String _inferModeFromValue(String value) {
  final lower = value.toLowerCase();
  if (lower.contains('/') ||
      lower.contains(r'\') ||
      lower.endsWith('.png') ||
      lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.webp')) {
    return 'icon';
  }
  if (RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z0-9_]+)+$').hasMatch(value)) {
    return 'package';
  }
  return 'name';
}

List<String> _parsePlatforms(String raw) {
  final list = raw
      .split(',')
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();
  if (list.contains('all')) {
    return ['android', 'ios', 'web', 'macos', 'windows', 'linux'];
  }
  return list;
}

dynamic _yamlToJson(dynamic value) {
  if (value is YamlMap) {
    return value.map((k, v) => MapEntry(k.toString(), _yamlToJson(v)));
  }
  if (value is YamlList) {
    return value.map(_yamlToJson).toList();
  }
  return value;
}

void _printUsage() {
  stdout.writeln('''
app_brand_kit - Unified dynamic_app_icon, dynamic_app_name, dynamic_packagename

Usage:
  dart run app_brand_kit [all|icon|name|package] [value] [--platform android,ios,web,macos,windows,linux|all]

Examples:
  dart run app_brand_kit
  dart run app_brand_kit icon --platform ios
  dart run app_brand_kit icon assets/icon.png --platform ios,web
  dart run app_brand_kit name "My App" --platform all
  dart run app_brand_kit package com.example.expo --platform ios
  dart run app_brand_kit com.example.expo --platform ios
''');
}
