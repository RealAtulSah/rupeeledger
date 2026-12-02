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

  test('android/app/src/main/AndroidManifest.xml grants ZERO INTERNET permission (and removes transitive INTERNET if present)', () {
    final manifest = File(
      '${root.path}${Platform.pathSeparator}android${Platform.pathSeparator}app${Platform.pathSeparator}src${Platform.pathSeparator}main${Platform.pathSeparator}AndroidManifest.xml',
    );
    expect(manifest.existsSync(), isTrue);

    // Strip XML comments before inspecting <uses-permission> declarations.
    final stripped = manifest
        .readAsStringSync()
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

    final usesPermissionTags = RegExp(
      r'<uses-permission\b[^>]*>',
      dotAll: true,
    ).allMatches(stripped);

    for (final match in usesPermissionTags) {
      final tag = match.group(0)!;
      if (tag.contains('android.permission.INTERNET') ||
          tag.contains('android.permission.ACCESS_NETWORK_STATE')) {
        expect(
          RegExp(r'''tools:node\s*=\s*["']remove["']''').hasMatch(tag),
          isTrue,
          reason:
              'Main AndroidManifest.xml must never grant network permissions; only tools:node="remove" is allowed. Found: $tag',
        );
      }
    }

    // Confirm INTERNET is explicitly blocked with tools:node="remove".
    final hasInternetRemove = usesPermissionTags.any((m) {
      final tag = m.group(0)!;
      return tag.contains('android.permission.INTERNET') &&
          RegExp(r'''tools:node\s*=\s*["']remove["']''').hasMatch(tag);
    });
    expect(
      hasInternetRemove,
      isTrue,
      reason:
          'Main AndroidManifest.xml must explicitly strip transitive INTERNET permission via tools:node="remove".',
    );
  });

  test('merged release AndroidManifest.xml (when built) contains ZERO INTERNET permission', () {
    final mergedManifest = File(
      '${root.path}${Platform.pathSeparator}build${Platform.pathSeparator}app${Platform.pathSeparator}intermediates${Platform.pathSeparator}merged_manifest${Platform.pathSeparator}release${Platform.pathSeparator}processReleaseMainManifest${Platform.pathSeparator}AndroidManifest.xml',
    );
    if (!mergedManifest.existsSync()) {
      return;
    }

    final stripped = mergedManifest
        .readAsStringSync()
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
    expect(
      stripped.contains('android.permission.INTERNET'),
      isFalse,
      reason:
          'Merged release AndroidManifest.xml must contain ZERO android.permission.INTERNET.',
    );
    expect(
      stripped.contains('android.permission.ACCESS_NETWORK_STATE'),
      isFalse,
      reason:
          'Merged release AndroidManifest.xml must contain ZERO android.permission.ACCESS_NETWORK_STATE.',
    );
  });
}
