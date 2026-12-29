import 'dart:io' as io;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file/file.dart' as files;
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_chrome/network_photo.dart';

class _Files implements FileSystem {
  _Files(this.root);
  final io.Directory root;
  @override
  Future<files.File> createFile(String name) async =>
      const LocalFileSystem().file('${root.path}/$name');
}

class _Photos extends FileService {
  _Photos(this.bytes);
  final Uint8List bytes;
  bool online = true;
  int requests = 0;
  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    expect(
      headers?.keys.map((s) => s.toLowerCase()),
      isNot(contains('cookie')),
    );
    expect(
      headers?.keys.map((s) => s.toLowerCase()),
      isNot(contains('authorization')),
    );
    requests++;
    if (!online) throw const io.SocketException('offline fixture');
    return _Response(bytes);
  }
}

class _Chunked extends _Response {
  _Chunked(super.bytes);
  @override
  Stream<List<int>> get content => Stream.fromIterable([
    <int>[],
    bytes.sublist(0, 2),
    bytes.sublist(2, 6),
    bytes.sublist(6),
  ]);
}

class _Response implements FileServiceResponse {
  _Response(this.bytes);
  final Uint8List bytes;
  @override
  int get statusCode => 200;
  @override
  Stream<List<int>> get content => Stream.value(bytes);
  @override
  int get contentLength => bytes.length;
  @override
  String get fileExtension => '.png';
  @override
  DateTime get validTill => DateTime.now().add(const Duration(days: 1));
  @override
  String? get eTag => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reject mislabeled WebP before caching, keeping every chunk of real data',
    () async {
      final html = Uint8List.fromList(
        '<br /> Error in photo service'.codeUnits,
      );
      await expectLater(
        checkedPhotoResponse(_Chunked(html)),
        throwsFormatException,
      );
      await expectLater(
        checkedPhotoResponse(_Response(Uint8List(0))),
        throwsFormatException,
      );
      final webp = Uint8List.fromList('RIFF1234WEBPVP8Xmore-data'.codeUnits);
      final valid = await checkedPhotoResponse(_Chunked(webp));
      expect(await valid.content.expand((part) => part).toList(), webp);
    },
  );

  test('photo keys distinguish avatars and the public catalog', () {
    const url = 'https://example.test/image.png';
    expect(photoCacheKey(url, 'Alpha'), photoCacheKey(url, 'alpha'));
    expect(photoCacheKey(url, 'Alpha'), isNot(photoCacheKey(url, 'Beta')));
    expect(photoCacheKey(url, 'Alpha'), isNot(photoCacheKey(url, null)));
  });

  test(
    'a cold manager reads the sized file offline; eviction and clearing affect photos only',
    () async {
      final temp = await io.Directory.systemTemp.createTemp(
        'refuge_photo_test',
      );
      addTearDown(() => temp.delete(recursive: true));
      final untouched = await io.File(
        '${temp.path}/account-fixture',
      ).writeAsString('preserve');
      final recording = ui.PictureRecorder();
      ui.Canvas(
        recording,
      ).drawColor(const ui.Color(0xFF306077), ui.BlendMode.src);
      final picture = recording.endRecording(),
          source = await picture.toImage(64, 48);
      final bytes = (await source.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      picture.dispose();
      source.dispose();
      final web = _Photos(bytes);
      RefugePhotoCache open({int budget = 65536}) => RefugePhotoCache(
        Config(
          'fixture',
          fileSystem: _Files(temp),
          repo: JsonCacheInfoRepository.withFile(
            io.File('${temp.path}/index.json'),
          ),
          fileService: web,
        ),
        maxBytes: budget,
      );
      const url = 'https://example.test/ship.png';
      final first = open();
      final bad = Uint8List.fromList(
        '<html>temporary error page</html>'.codeUnits,
      );
      await first.putFile(url, bad, key: url, fileExtension: 'webp');
      await first.putFile(url, bad, key: 'thumb.20:$url', fileExtension: 'png');
      final online =
          (await first.getImageFile(url, maxWidth: 20).last) as FileInfo;
      expect(online.source, FileSource.Online);
      final decoded = await ui.instantiateImageCodec(
        await online.file.readAsBytes(),
      );
      final frame = await decoded.getNextFrame();
      expect((frame.image.width, frame.image.height), (20, 15));
      frame.image.dispose();
      decoded.dispose();
      await first.dispose();

      web.online = false;
      final cold = open(budget: 1);
      final offline =
          (await cold.getImageFile(url, maxWidth: 20).last) as FileInfo;
      expect(offline.source, FileSource.Cache);
      expect(offline.file.path, online.file.path);
      expect(web.requests, 1);
      await cold.trim();
      expect(await offline.file.exists(), isFalse);
      final clearedFile = await cold.putFile(
        url,
        Uint8List.fromList([1]),
        key: 'clear-fixture',
      );
      await cold.emptyCache();
      expect(await cold.getFileFromCache('clear-fixture'), isNull);
      expect(await clearedFile.exists(), isFalse);
      expect(await untouched.readAsString(), 'preserve');
      await cold.dispose();
    },
  );
}
