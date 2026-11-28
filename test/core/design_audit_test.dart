import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory _resolveProjectRoot() {
  var dir = Directory.current;
  while (!File('${dir.path}${Platform.pathSeparator}pubspec.yaml').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('Could not locate project root containing pubspec.yaml');
    }
    dir = parent;
  }
  return dir;
}

void main() {
  late Directory root;

  setUpAll(() {
    root = _resolveProjectRoot();
  });

  test('lib/ contains ZERO gradient classes and ZERO package:material_ui imports', () {
    final libDir = Directory('${root.path}${Platform.pathSeparator}lib');
    expect(libDir.existsSync(), isTrue);

    final forbiddenDartPatterns = <RegExp>[
      RegExp(r'\bLinearGradient\b'),
      RegExp(r'\bRadialGradient\b'),
      RegExp(r'\bSweepGradient\b'),
      RegExp(r'package:material_ui'),
    ];

    final violations = <String>[];
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        for (final pattern in forbiddenDartPatterns) {
          if (pattern.hasMatch(line)) {
            violations.add('${entity.path}:${i + 1}: matched ${pattern.pattern}');
          }
        }
      }
    }

    expect(violations, isEmpty, reason: 'Design/package violations found:\n${violations.join('\n')}');
  });

  test('pubspec.yaml does not depend on material_ui', () {
    final pubspec = File('${root.path}${Platform.pathSeparator}pubspec.yaml');
    expect(pubspec.existsSync(), isTrue);
    final content = pubspec.readAsStringSync();
    expect(content.contains('material_ui'), isFalse);
  });

  test('android/app/src/main/res/ contains ZERO gradient XML drawables', () {
    final resDir = Directory(
      '${root.path}${Platform.pathSeparator}android${Platform.pathSeparator}app${Platform.pathSeparator}src${Platform.pathSeparator}main${Platform.pathSeparator}res',
    );
    expect(resDir.existsSync(), isTrue);

    final gradientPattern = RegExp(r'\bgradient\b', caseSensitive: false);
    final violations = <String>[];

    for (final entity in resDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.xml')) continue;
      final content = entity
          .readAsStringSync()
          .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
      final lines = content.split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (gradientPattern.hasMatch(lines[i])) {
          violations.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }

    expect(violations, isEmpty, reason: 'XML gradient violations found:\n${violations.join('\n')}');
  });

  test('android/app/src/main/AndroidManifest.xml declares ZERO INTERNET permission', () {
    final manifest = File(
      '${root.path}${Platform.pathSeparator}android${Platform.pathSeparator}app${Platform.pathSeparator}src${Platform.pathSeparator}main${Platform.pathSeparator}AndroidManifest.xml',
    );
    expect(manifest.existsSync(), isTrue);

    // Strip XML comments before asserting absence of android.permission.INTERNET.
    final stripped = manifest
        .readAsStringSync()
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
    expect(
      stripped.contains('android.permission.INTERNET'),
      isFalse,
      reason: 'Main AndroidManifest.xml must remain strictly offline-first with zero INTERNET permission.',
    );
  });
}
