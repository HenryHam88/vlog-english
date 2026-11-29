import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/services/organize_json.dart';

void main() {
  test('parses a sentences array and ignores unknown ids later', () {
    const body = '''
```json
{"sentences":[
  {"id":"demo-1","en":"Good morning.","zh":"早上好。"},
  {"id":"demo-2","zh":"窗户正对水面。"}
]}
```
''';
    final patches = OrganizeJson.parse(body);
    expect(patches, hasLength(2));
    expect(patches[0].id, 'demo-1');
    expect(patches[0].en, 'Good morning.');
    expect(patches[0].zh, '早上好。');
    expect(patches[1].en, isNull);
    expect(patches[1].zh, '窗户正对水面。');
  });

  test('accepts a bare list and alternate keys', () {
    const body = '''
{"items":[{"index":3,"english":"Dock is the platform.","translation":"码头是系船的平台。"}]}
''';
    final patches = OrganizeJson.parse(body);
    expect(patches.single.id, '3');
    expect(patches.single.en, startsWith('Dock'));
    expect(patches.single.zh, contains('码头'));
  });

  test('returns empty on junk rather than throwing', () {
    expect(OrganizeJson.parse('{"hello":1}'), isEmpty);
  });
}
