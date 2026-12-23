import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;

import 'manifest.dart';
import 'steps.dart';

const releaseMatrix = '.github/release_matrix.json';

typedef ReleaseTarget = ({ReleaseOs os, ReleaseArch arch, bool enabled});

List<ReleaseTarget> readReleaseMatrix(String root) {
  final rows = jsonDecode(File(p.join(root, releaseMatrix)).readAsStringSync());
  return [
    for (final row in (rows as List).cast<Map<String, dynamic>>())
      (
        os: ReleaseOs.values.byName(row['platform'] as String),
        arch: ReleaseArch.values.byName(row['arch'] as String),
        enabled: row['enabled'] as bool,
      ),
  ];
}

/// The files the in-app updater downloads on the platforms of [targets].
List<String> updaterAssetNames(
  String version,
  Iterable<ReleaseTarget> targets,
) {
  final built = {for (final target in targets) (target.os, target.arch)};
  final assets = {
    for (final abi in Abi.values) ?selfUpdateAssetFor(abi, replaceable: true),
  };
  return [
    for (final asset in assets)
      if (built.contains((asset.os, asset.arch)))
        releaseAssetName(
          version: version,
          os: asset.os,
          arch: asset.arch,
          form: asset.form,
          extension: asset.extension,
        ),
  ];
}

/// Every file the in-app updater would miss in the release gathered in
/// [directory] on the platforms of [targets], as one line each.
List<String> releaseContractFailures(
  String directory,
  Iterable<ReleaseTarget> targets,
) {
  final entries = readManifest(directory);
  final versions = {for (final entry in entries) entry.version};
  if (versions.length != 1) {
    throw PackageError('$directory holds versions $versions, not one');
  }
  final version = versions.single;
  final present = {
    for (final file in Directory(directory).listSync().whereType<File>())
      p.basename(file.path),
  };
  final checksums = releaseChecksumsName(version);
  final installers = updaterAssetNames(version, targets);
  final failures = [
    for (final name in [...installers, checksums])
      if (!present.contains(name))
        'in-app updater looks for $name, which is missing',
  ];
  if (!present.contains(checksums)) return failures;
  final sums = File(p.join(directory, checksums)).readAsStringSync();
  final digests = {for (final entry in entries) entry.name: entry.sha256};
  for (final name in installers) {
    if (!present.contains(name)) continue;
    final digest = digests[name];
    if (digest == null) {
      failures.add('in-app updater finds no sha256 for $name in the manifest');
    } else if (releaseChecksum(sums, name) != digest) {
      failures.add(
        'in-app updater finds no matching sha256 for $name in $checksums',
      );
    }
  }
  return failures;
}
