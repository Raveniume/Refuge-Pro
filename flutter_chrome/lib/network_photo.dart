import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
// Mirrors the pinned Cupertino controls used by the other app pages.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:http/io_client.dart';
import 'app_api.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

String photoCacheKey(String url, String? owner) => owner == null
    ? 'public:$url'
    : 'avatar:${Uri.encodeComponent(owner.trim().toLowerCase())}:$url';

/// Public catalog photos can share a file. Avatar keys always include the RSI
/// handle so changing accounts also changes the decoded Flutter image key.
ImageProvider photoProvider(String url, int? pixels, [String? owner]) =>
    ResizeImage.resizeIfNeeded(
      pixels,
      null,
      CachedNetworkImageProvider(
        url,
        cacheKey: photoCacheKey(url, owner),
        cacheManager: RefugePhotoCache.shared,
        maxWidth: pixels,
      ),
    );

class PhotoLoading extends StatelessWidget {
  const PhotoLoading({super.key, this.pending = true});
  // No network transfer remains when the catalog has no artwork or the
  // request failed. Keep the same footprint without ticking all idle rows.
  final bool pending;
  @override
  Widget build(BuildContext context) => Center(
    child: CupertinoActivityIndicator(
      radius: 9,
      animating: pending && !MediaQuery.disableAnimationsOf(context),
    ),
  );
}

Widget networkPhoto(
  String url, {
  String? avatarOwner,
  String? fallbackUrl,
  required ImageErrorWidgetBuilder errorBuilder,
  Widget? placeholder,
  ImageFrameBuilder? frameBuilder,
  BoxFit? fit,
  double? width,
  double? height,
  int? cacheWidth,
}) {
  if (avatarOwner == null &&
      url.startsWith('assets/flight_views/') &&
      !url.contains('..')) {
    return Image.asset(
      url,
      width: width,
      height: height,
      fit: fit,
      frameBuilder: frameBuilder,
      filterQuality: FilterQuality.high,
      errorBuilder: errorBuilder,
    );
  }
  final uri = Uri.tryParse(url);
  final owner = avatarOwner?.trim().toLowerCase();
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      owner == '') {
    return Builder(
      builder: (context) =>
          errorBuilder(context, const FormatException('图片地址不可用'), null),
    );
  }
  final pixels = cacheWidth?.clamp(1, 1600);
  // Retain bounded decoding for animated or unsupported source formats.
  return Image(
    image: photoProvider(url, pixels, owner),
    width: width,
    height: height,
    fit: fit,
    frameBuilder:
        frameBuilder ??
        (_, child, frame, synchronous) => synchronous || frame != null
            ? child
            : SizedBox(
                width: width,
                height: height,
                child: placeholder ?? const PhotoLoading(),
              ),
    errorBuilder:
        fallbackUrl != null && fallbackUrl.isNotEmpty && fallbackUrl != url
        ? (_, _, _) => networkPhoto(
            fallbackUrl,
            fit: fit,
            width: width,
            height: height,
            cacheWidth: cacheWidth,
            placeholder: placeholder,
            errorBuilder: errorBuilder,
          )
        : errorBuilder,
  );
}

// A CDN may send a 200 + image/webp header with a diagnostic HTML body.
// Check the first twelve bytes before CacheManager replaces a usable file.
bool _looksLikePicture(List<int> b) {
  if (b.length < 12) return false;
  bool has(int start, String tag) {
    for (var i = 0; i < tag.length; i++) {
      if (b[start + i] != tag.codeUnitAt(i)) return false;
    }
    return true;
  }

  return (b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) ||
      (b[0] == 0x89 && has(1, 'PNG\r\n\u001a\n')) ||
      has(0, 'GIF87a') ||
      has(0, 'GIF89a') ||
      (has(0, 'RIFF') && has(8, 'WEBP')) ||
      has(4, 'ftyp') ||
      has(0, 'BM') ||
      (b[0] == 0 && b[1] == 0 && b[2] == 1 && b[3] == 0);
}

Future<FileServiceResponse> checkedPhotoResponse(
  FileServiceResponse reply,
) async {
  if (reply.statusCode != 200 && reply.statusCode != 202) return reply;
  final it = StreamIterator(reply.content.timeout(const Duration(seconds: 24)));
  final chunks = <List<int>>[];
  final prefix = <int>[];
  try {
    while (prefix.length < 12 && await it.moveNext()) {
      final chunk = it.current;
      if (chunk.isEmpty) continue;
      prefix.addAll(chunk.take(12 - prefix.length));
      chunks.add(chunk);
    }
    if (!_looksLikePicture(prefix)) throw const FormatException('图片无法读取');
    return _PictureResponse(reply, it, chunks);
  } catch (_) {
    await it.cancel();
    rethrow;
  }
}

class _BadPicture implements Exception {
  const _BadPicture();
}

class _PictureResponse implements FileServiceResponse {
  const _PictureResponse(this.source, this.it, this.buffered);
  final FileServiceResponse source;
  final StreamIterator<List<int>> it;
  final List<List<int>> buffered;
  @override
  int? get contentLength => source.contentLength;
  @override
  int get statusCode => source.statusCode;
  @override
  String get fileExtension => source.fileExtension;
  @override
  DateTime get validTill => source.validTill;
  @override
  String? get eTag => source.eTag;
  @override
  Stream<List<int>> get content async* {
    try {
      for (final bytes in buffered) {
        yield bytes;
      }
      while (await it.moveNext()) {
        yield it.current;
      }
    } finally {
      await it.cancel();
    }
  }
}

// Resolve Android's configured route for public illustration CDNs only.
// Keep the normal file service for RSI, user avatars and all other hosts.
class _PhotoService extends HttpFileService {
  final _routes = <String, HttpFileService>{};
  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse(url);
    if (Platform.isAndroid &&
        uri.scheme == 'https' &&
        const {
          'preview.redd.it',
          'cdn1.fleetviewer.link',
          'scorg.tools',
          'storage.ko-fi.com',
          'media.starcitizen.tools',
          'cdn2.flowcld.com',
          'img.flowcld.com',
          'star.lglrxg.com',
          'loot-verse.com',
        }.contains(uri.host)) {
      final route = await appCall<String?>('terminal.imageProxy', {
        'host': uri.host,
      });
      if (route != null) {
        final service = _routes.putIfAbsent(
          route,
          () => HttpFileService(
            httpClient: IOClient(HttpClient()..findProxy = (_) => route),
          ),
        );
        return checkedPhotoResponse(await service.get(url, headers: headers));
      }
    }
    return checkedPhotoResponse(await super.get(url, headers: headers));
  }
}

class RefugePhotoCache extends CacheManager with ImageCacheManager {
  static const name = 'refuge_photos_v1';
  static const objectLimit = 160, byteLimit = 96 * 1024 * 1024;
  static final shared = RefugePhotoCache(
    Config(
      name,
      fileService: _PhotoService(),
      stalePeriod: const Duration(days: 21),
      maxNrOfCacheObjects: objectLimit,
    ),
  );

  RefugePhotoCache(
    this.settings, {
    this.maxObjects = objectLimit,
    this.maxBytes = byteLimit,
  }) : super(settings);
  final Config settings;
  final int maxObjects, maxBytes;
  Timer? _trimTimer;
  Future<void>? _trimming;
  Completer<void>? _idle;
  Future<void>? _clearing;
  int _readers = 0;
  bool _checkedDisk = false;

  @override
  Stream<FileResponse> getImageFile(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
    int? maxHeight,
    int? maxWidth,
  }) async* {
    // This cache only serves public GETs. Never pass RSI request headers.
    while (_clearing != null) {
      await _clearing;
    }
    _readers++;
    try {
      yield* _files(
        url,
        key: key,
        maxWidth: maxWidth,
        withProgress: withProgress,
      );
    } finally {
      if (--_readers == 0) {
        _idle?.complete();
        _idle = null;
      }
    }
  }

  final _verified = <String>{};
  Future<bool> _storedPhoto(FileInfo info, String key) async {
    if (info.source == FileSource.Online || _verified.contains(info.file.path))
      return true;
    try {
      final head = <int>[];
      await for (final chunk in info.file.openRead(0, 12)) {
        head.addAll(chunk);
      }
      if (_looksLikePicture(head)) {
        if (_verified.length >= maxObjects * 2)
          _verified.remove(_verified.first);
        _verified.add(info.file.path);
        return true;
      }
    } on FileSystemException {
      // A concurrent trim may already have removed it.
    }
    await _invalidate(info, key);
    return false;
  }

  Future<void> _invalidate(FileInfo info, String key) async {
    _verified.remove(info.file.path);
    final current = await getFileFromCache(key);
    if (current?.file.path == info.file.path) await removeFile(key);
  }

  Stream<FileResponse> _files(
    String url, {
    String? key,
    int? maxWidth,
    required bool withProgress,
  }) async* {
    final baseKey = key ?? url;
    final scaledKey = maxWidth == null ? null : 'thumb.$maxWidth:$baseKey';
    final thumbnail = scaledKey == null
        ? null
        : await getFileFromCache(scaledKey);
    final hasThumb =
        thumbnail != null &&
        scaledKey != null &&
        await _storedPhoto(thumbnail, scaledKey);
    if (hasThumb) {
      if (!_checkedDisk) _scheduleTrim();
      yield thumbnail;
      if (thumbnail.validTill.isAfter(DateTime.now())) return;
    }
    // Repair just one corrupt key, once. Concurrent readers still share
    // the download and valid offline thumbnails are always served first.
    for (var attempt = 0; attempt < 2; attempt++) {
      var corrupt = false;
      await for (final response in getFileStream(
        url,
        key: baseKey,
        withProgress: withProgress,
      )) {
        if (response is! FileInfo) {
          yield response;
          continue;
        }
        if (response.source == FileSource.Cache && hasThumb) continue;
        if (!await _storedPhoto(response, baseKey)) {
          corrupt = true;
          continue;
        }
        if (!_checkedDisk || response.source == FileSource.Online)
          _scheduleTrim();
        if (scaledKey != null && maxWidth != null) {
          try {
            final scaled = await _thumbnail(response, scaledKey, maxWidth);
            yield scaled;
          } on _BadPicture {
            await _invalidate(response, baseKey);
            if (response.source == FileSource.Online) rethrow;
            corrupt = true;
            continue;
          }
        } else {
          yield response;
        }
        corrupt = false;
      }
      if (!corrupt) return;
    }
    throw const FormatException('图片无法读取');
  }

  void _scheduleTrim() {
    _checkedDisk = true;
    _trimTimer ??= Timer(const Duration(seconds: 2), () {
      _trimTimer = null;
      unawaited(trim().catchError((Object _) {}));
    });
  }

  // The upstream resize helper first decodes a full-size bitmap just to get
  // its dimensions. Read the encoded descriptor and decode the target only.
  Future<FileInfo> _thumbnail(FileInfo source, String key, int pixels) async {
    final extension = source.file.path.split('.').last.toLowerCase();
    if (!const {'jpg', 'jpeg', 'png', 'webp'}.contains(extension))
      return source;
    final buffer = await ui.ImmutableBuffer.fromFilePath(source.file.path);
    try {
      late ui.ImageDescriptor descriptor;
      try {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
      } on Exception {
        throw const _BadPicture();
      }
      try {
        if (descriptor.width <= pixels) return source;
        final codec = await descriptor.instantiateCodec(targetWidth: pixels);
        try {
          if (codec.frameCount > 1) return source;
          final image = (await codec.getNextFrame()).image;
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            if (data == null) return source;
            final file = await putFile(
              source.originalUrl,
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              key: key,
              maxAge: source.validTill.difference(DateTime.now()),
              fileExtension: 'png',
            );
            return FileInfo(
              file,
              source.source,
              source.validTill,
              source.originalUrl,
            );
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  // Keep the current full-size file available for region decoding. Oversized
  // downloads participate in the usual disk limit once the viewer closes.
  final _viewers = <String, int>{};
  void retainPhoto(String key) =>
      _viewers.update(key, (n) => n + 1, ifAbsent: () => 1);
  void releasePhoto(String key) {
    if ((_viewers[key] ?? 0) <= 1) {
      _viewers.remove(key);
    } else {
      _viewers[key] = _viewers[key]! - 1;
    }
    _scheduleTrim();
  }

  Future<void> trim() =>
      _trimming ??= _evict().whenComplete(() => _trimming = null);

  Future<void> _evict() async {
    final records = await settings.repo.getAllObjects();
    records.sort(
      (a, b) => (b.touched?.millisecondsSinceEpoch ?? 0).compareTo(
        a.touched?.millisecondsSinceEpoch ?? 0,
      ),
    );
    var bytes = 0, count = 0;
    for (final item in records) {
      // Resized PNGs from ImageCacheManager can have no length in the index.
      int length;
      try {
        length =
            item.length ??
            await (await settings.fileSystem.createFile(
              item.relativePath,
            )).length();
      } on FileSystemException {
        continue;
      }
      if (_viewers.containsKey(item.key)) continue;
      if (count >= maxObjects || bytes + length > maxBytes) {
        await removeFile(item.key);
        final file = await settings.fileSystem.createFile(item.relativePath);
        if (await file.exists()) await file.delete();
      } else {
        count++;
        bytes += length;
      }
    }
    await _removeOrphans(keep: records.map((r) => r.relativePath).toSet());
  }

  static final _cacheFilename = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}(?:\.[a-zA-Z0-9]+)?$',
  );

  // flutter_cache_manager 3.4.1 expires its index by relative path, which
  // can leave a physical file behind. Look only in this cache's directory.
  Future<void> _removeOrphans({Set<String>? keep}) async {
    final directory = (await settings.fileSystem.createFile(
      '.directory',
    )).parent;
    final cutoff = DateTime.now().subtract(const Duration(minutes: 5));
    await for (final entry in directory.list(followLinks: false)) {
      final filename = entry.basename;
      if (!_cacheFilename.hasMatch(filename) ||
          (keep?.contains(filename) ?? false))
        continue;
      if (keep != null && (await entry.stat()).modified.isAfter(cutoff))
        continue;
      if (await entry.exists()) await entry.delete();
    }
  }

  @override
  Future<void> emptyCache() =>
      _clearing ??= _clear().whenComplete(() => _clearing = null);

  Future<void> _clear() async {
    if (_readers > 0) await (_idle ??= Completer<void>()).future;
    _trimTimer?.cancel();
    _trimTimer = null;
    await _trimming;
    await super.emptyCache();
    _verified.clear();
    await _removeOrphans();
  }

  @override
  Future<void> dispose() async {
    _trimTimer?.cancel();
    await _trimming;
    await super.dispose();
  }
}
