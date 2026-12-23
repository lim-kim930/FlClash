import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  YamlMap releaseJob() {
    final workflow =
        loadYaml(File('.github/workflows/build.yaml').readAsStringSync())
            as YamlMap;
    return workflow['jobs']['upload'] as YamlMap;
  }

  test('a release waits for packages and validation before publishing', () {
    final job = releaseJob();
    expect(
      job['needs'],
      containsAll([
        'version',
        'build',
        'dart',
        'plugins',
        'go',
        'android',
        'rust',
        'windows-helper-test',
      ]),
    );
    final steps = [
      for (final step in job['steps'] as YamlList)
        (step as YamlMap)['name'] as String?,
    ];
    int at(String name) {
      expect(steps, contains(name));
      return steps.indexOf(name);
    }

    final published = at('Release');
    for (final prerequisite in [
      'Merge the build manifests',
      'Generate release notes',
      'Append download links',
      'Check every file the release is looked up by',
      'Generate sha256',
    ]) {
      expect(published, greaterThan(at(prerequisite)));
    }
  });

  test('a release publishes to GitHub alone', () {
    final steps = (releaseJob()['steps'] as YamlList).cast<YamlMap>();
    final names = steps.map((step) => step['name']).toSet();
    expect(
      names.intersection({
        'Post to Telegram',
        'Push to Homebrew tap',
        'Push to fdroid repo',
        'Delete superseded prereleases',
      }),
      isEmpty,
    );

    final publish = steps.singleWhere((step) => step['name'] == 'Release');
    expect(publish['uses'], 'softprops/action-gh-release@v2');
    expect(publish['with']['files'], './dist/*');
    expect(publish['with']['body_path'], './release.md');
  });
}
