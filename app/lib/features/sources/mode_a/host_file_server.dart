import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

/// Serves ONLY the single selected local file on loopback (`127.0.0.1`) with
/// full HTTP `Range` (`206 Partial Content`), range bounds validation, and a
/// random path token + basic request rate limit.
class HostFileServer {
  HostFileServer({
    required this.filePath,
    this.maxRequestsPerSecond = 200,
  });

  final String filePath;
  final int maxRequestsPerSecond;

  HttpServer? _server;
  late final String _token;
  late final int _fileLength;
  final List<DateTime> _recentHits = [];

  int get port => _server?.port ?? 0;
  int get fileLength => _fileLength;
  String get localUrl => 'http://127.0.0.1:$port/media/$_token';

  Future<void> start() async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw FileSystemException('Selected host file does not exist', filePath);
    }
    _fileLength = await file.length();
    _token = _randomToken();

    _server = await shelf_io.serve(
      _handleRequest,
      InternetAddress.loopbackIPv4,
      0,
    );
  }

  Future<Response> _handleRequest(Request request) async {
    if (request.url.path != 'media/$_token') {
      return Response.forbidden('Invalid token');
    }
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(405, body: 'Method Not Allowed');
    }

    final now = DateTime.now();
    _recentHits.removeWhere(
      (t) => now.difference(t) > const Duration(seconds: 1),
    );
    if (_recentHits.length >= maxRequestsPerSecond) {
      return Response(429, body: 'Rate limit exceeded');
    }
    _recentHits.add(now);

    final rangeHeader = request.headers['range'];
    int start = 0;
    int end = _fileLength - 1;
    bool isPartial = false;

    if (rangeHeader != null) {
      final parsed = _parseRange(rangeHeader, _fileLength);
      if (parsed == null) {
        return Response(
          416,
          headers: {'Content-Range': 'bytes */$_fileLength'},
        );
      }
      start = parsed.$1;
      end = parsed.$2;
      isPartial = true;
    }

    final contentLength = end - start + 1;
    final headers = <String, String>{
      'Accept-Ranges': 'bytes',
      'Content-Type': 'application/octet-stream',
      'Content-Length': '$contentLength',
      if (isPartial) 'Content-Range': 'bytes $start-$end/$_fileLength',
    };

    if (request.method == 'HEAD') {
      return Response(isPartial ? 206 : 200, headers: headers);
    }

    final stream = File(filePath).openRead(start, end + 1);
    return Response(
      isPartial ? 206 : 200,
      body: stream,
      headers: headers,
    );
  }

  static (int, int)? _parseRange(String header, int totalLength) {
    final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
    if (m == null || totalLength <= 0) return null;

    final startStr = m.group(1) ?? '';
    final endStr = m.group(2) ?? '';
    if (startStr.isEmpty && endStr.isEmpty) return null;

    int start;
    int end;
    if (startStr.isEmpty) {
      final suffix = int.tryParse(endStr);
      if (suffix == null || suffix <= 0) return null;
      start = (totalLength - suffix).clamp(0, totalLength - 1);
      end = totalLength - 1;
    } else {
      start = int.tryParse(startStr) ?? -1;
      end = endStr.isEmpty
          ? totalLength - 1
          : (int.tryParse(endStr) ?? -1).clamp(0, totalLength - 1);
    }

    if (start < 0 || start >= totalLength || end < start) return null;
    return (start, end);
  }

  /// Reads an exact byte chunk `[offset, offset + length)` directly from the
  /// single scoped file with bounds validation.
  Future<List<int>> readSlice(int offset, int length) async {
    if (offset < 0 || offset >= _fileLength || length <= 0) {
      throw RangeError('Invalid file slice: $offset+$length / $_fileLength');
    }
    final safeEnd = (offset + length).clamp(0, _fileLength);
    final chunks = await File(filePath).openRead(offset, safeEnd).toList();
    final out = <int>[];
    for (final c in chunks) {
      out.addAll(c);
    }
    return out;
  }

  static String _randomToken() {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
  }
}
