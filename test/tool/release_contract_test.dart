import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../tool/package.dart' as package;
import '../../tool/src/package/context.dart';
import '../../tool/src/package/manifest.dart';
import '../../tool/src/package/release_contract.dart';

const _version = '0.9.5';

/// Packages each of [targets] the way CI does, with every file holding its own
/// name, and merges them into [directory].
Future<void> _writeRelease(
  String directory,
  Iterable<ReleaseTarget> targets,
) async {
  final entries = <ManifestEntry>[];
  for (final (:os, :arch, enabled: _) in targets) {
    final android = os == ReleaseOs.android;
    final context = PackageContext(
      root: Directory.current.path,
      os: os,
      arch: android ? ReleaseArch.universal : arch,
      line: ReleaseLine.dev,
      version: _version,
      channel: 'stable',
      commit: 'c' * 40,
      pubspecVersion: '$_version+1',
      description: '',
      outputDirectory: directory,
    );
    for (final format in package.defaultTargets[os]!) {
      final plan = package.planTarget(
        context,
        format,
        androidArches: [if (android) arch],
      );
      for (final artifact in plan.artifacts) {
        File(
          context.outputPath(artifact.name),
        ).writeAsStringSync(artifact.name);
        entries.add(await describeArtifact(context, artifact));
      }
    }
  }
  writeManifest(directory, entries);
}

void main() {
  final matrix = readReleaseMatrix(Directory.current.path);
  final enabled = matrix.where((target) => target.enabled).toList();

  test('the matrix can build every installer the updater downloads', () {
    expect(
      updaterAssetNames(_version, matrix),
      unorderedEquals([
        'FlClash-0.9.5-android-arm64.apk',
        'FlClash-0.9.5-android-armv7.apk',
        'FlClash-0.9.5-android-amd64.apk',
        'FlClash-0.9.5-windows-amd64-setup.exe',
        'FlClash-0.9.5-windows-arm64-setup.exe',
        'FlClash-0.9.5-macos-arm64.dmg',
        'FlClash-0.9.5-macos-amd64.dmg',
      ]),
    );
  });

  group('a gathered release', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('release_contract'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('serves the updater with the enabled platforms', () async {
      await _writeRelease(temp.path, enabled);

      expect(releaseContractFailures(temp.path, enabled), isEmpty);
    });

    test('serves the updater with every platform switched on', () async {
      await _writeRelease(temp.path, matrix);

      expect(releaseContractFailures(temp.path, matrix), isEmpty);
    });

    test('names a missing installer', () async {
      await _writeRelease(temp.path, matrix);
      const missing = 'FlClash-0.9.5-windows-arm64-setup.exe';
      File(p.join(temp.path, missing)).deleteSync();

      expect(releaseContractFailures(temp.path, matrix), [
        'in-app updater looks for $missing, which is missing',
      ]);
    });

    test('names the installer of a platform that was not packaged', () async {
      await _writeRelease(temp.path, matrix.skip(1));

      expect(releaseContractFailures(temp.path, matrix), [
        'in-app updater looks for FlClash-0.9.5-android-arm64.apk, which is missing',
      ]);
    });

    test('catches a checksum file that misstates an installer', () async {
      await _writeRelease(temp.path, matrix);
      final sums = File(p.join(temp.path, 'FlClash-0.9.5-SHA256SUMS'));
      sums.writeAsStringSync(
        sums
            .readAsLinesSync()
            .map((line) {
              return line.endsWith('android-arm64.apk')
                  ? line.replaceRange(0, 64, '0' * 64)
                  : line;
            })
            .join('\n'),
      );

      const failure =
          'in-app updater finds no matching sha256 for '
          'FlClash-0.9.5-android-arm64.apk in FlClash-0.9.5-SHA256SUMS';
      expect(releaseContractFailures(temp.path, matrix), [failure]);
    });

    test('catches an installer left from an earlier run that neither list '
        'names', () async {
      await _writeRelease(temp.path, matrix);
      const stale = 'FlClash-0.9.5-android-arm64.apk';
      writeManifest(temp.path, [
        for (final entry in readManifest(temp.path))
          if (entry.name != stale) entry,
      ]);

      expect(File(p.join(temp.path, stale)).existsSync(), isTrue);
      expect(releaseContractFailures(temp.path, matrix), [
        'in-app updater finds no sha256 for $stale in the manifest',
      ]);
    });
  });
}
