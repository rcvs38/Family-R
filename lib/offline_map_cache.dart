import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_map/flutter_map.dart';

/// Persistent offline cache for map tiles.
///
/// Every map tile that is displayed is stored on the device with
/// [flutter_cache_manager]. When the internet connection is lost, the cached
/// tiles are served from disk so the map keeps working instead of turning
/// gray.
class OfflineMapCache {
  static const String cacheKey = 'family_r_map_tiles';

  static final CacheManager cacheManager = CacheManager(
    Config(
      cacheKey,
      stalePeriod: const Duration(days: 90),
      maxNrOfCacheObjects: 5000,
      repo: JsonCacheInfoRepository(databaseName: cacheKey),
      fileSystem: IOFileSystem(cacheKey),
      fileService: HttpFileService(),
    ),
  );

  static Future<File?> getCachedTile(String url) async {
    try {
      final info = await cacheManager.getFileFromCache(url);
      if (info != null) {
        final file = info.file;
        if (await file.exists() && await file.length() > 0) return file;
      }
    } catch (_) {}
    return null;
  }

  /// Returns a tile file. Cached tiles are returned immediately (and refreshed
  /// silently in the background when online). When no cached tile exists the
  /// tile is downloaded and stored for offline use.
  static Future<File> getTile(String url, {Map<String, String>? headers}) async {
    final cached = await getCachedTile(url);
    if (cached != null) {
      unawaited(_refreshInBackground(url, headers));
      return cached;
    }
    final downloaded = await cacheManager.getSingleFile(url, headers: headers);
    return downloaded;
  }

  static Future<void> _refreshInBackground(
    String url,
    Map<String, String>? headers,
  ) async {
    try {
      await cacheManager.downloadFile(url, authHeaders: headers);
    } catch (_) {
      // Offline: the cached tile is already being shown.
    }
  }

  static Future<void> clearCache() async {
    try {
      await cacheManager.emptyCache();
    } catch (_) {}
  }
}

/// [TileProvider] backed by [OfflineMapCache].
class OfflineMapTileProvider extends TileProvider {
  OfflineMapTileProvider({super.headers});

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    return OfflineTileImageProvider(url, headers: headers);
  }
}

/// [ImageProvider] that loads a map tile from the persistent offline cache and
/// silently falls back to a transparent image when neither cache nor network
/// is available.
@immutable
class OfflineTileImageProvider extends ImageProvider<OfflineTileImageProvider> {
  final String url;
  final Map<String, String> headers;

  const OfflineTileImageProvider(this.url, {this.headers = const {}});

  @override
  Future<OfflineTileImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<OfflineTileImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    OfflineTileImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _loadAsync(
    OfflineTileImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    try {
      final file = await OfflineMapCache.getTile(url, headers: headers);
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) {
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        return await decode(buffer);
      }
    } catch (_) {}
    final fallback = await ui.ImmutableBuffer.fromUint8List(
      TileProvider.transparentImage,
    );
    return await decode(fallback);
  }

  @override
  bool operator ==(Object other) =>
      other is OfflineTileImageProvider && other.url == url;

  @override
  int get hashCode => url.hashCode;

  @override
  String toString() => 'OfflineTileImageProvider($url)';
}
