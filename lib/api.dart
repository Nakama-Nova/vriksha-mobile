import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;

import 'notices.dart';
import 'signed_in_client.dart';
import 'tasks.dart';
import 'lang.dart';

/// A server answer that was not a success. [message] is safe to show to the user.
class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

class LoginResult {
  LoginResult(this.token, this.username, this.role, {this.refreshToken});
  final String? refreshToken; // null from an older server
  final String token;
  final String username;
  final String role;
}

/// Where and how to send one file (a presigned PUT: the store checks size and type).
class UploadTarget {
  UploadTarget(this.key, this.url, this.method, this.headers);
  final String key;
  final String url;
  final String method;
  final Map<String, String> headers;

  factory UploadTarget.fromJson(Map<String, dynamic> j) => UploadTarget(
        j['key'] as String,
        j['url'] as String,
        (j['method'] as String?) ?? 'PUT',
        Map<String, String>.from((j['headers'] as Map?) ?? const {}),
      );
}

class FileSpec {
  FileSpec(this.filename, this.contentType, this.size);
  final String filename;
  final String contentType;
  final int size;
  Map<String, Object> toJson() =>
      {'filename': filename, 'content_type': contentType, 'size': size};
}

/// A restoration project a scan can be filed under. [temple] is empty for a piece
/// bought in to be finished (the server sends no temple name for those).
class RestorationRef {
  RestorationRef(this.id, this.title, this.temple);
  final String id;
  final String title;
  final String temple;

  String get label => temple.isEmpty ? title : '$title  ($temple)';

  factory RestorationRef.fromJson(Map<String, dynamic> j) => RestorationRef(
      j['id'] as String, j['title'] as String, (j['temple_name'] as String?) ?? '');
}

class ScanJob {
  ScanJob({
    required this.id,
    required this.status,
    required this.sourceKind,
    required this.files,
    required this.sourceBytes,
    required this.progress,
    required this.createdAt,
    this.shape = 'full',
    this.itemName,
    this.note,
    this.error,
    this.worker,
  });

  final String id;
  final String status;
  final String sourceKind;
  final int files;
  final int sourceBytes;
  final int progress;
  final DateTime createdAt;
  final String shape; // 'relief' = flat carving, 'full' = 3D object
  final String? itemName;
  final String? note;
  final String? error;
  final String? worker;

  factory ScanJob.fromJson(Map<String, dynamic> j) => ScanJob(
        id: j['id'] as String,
        status: j['status'] as String,
        sourceKind: j['source_kind'] as String,
        files: (j['files'] as num).toInt(),
        sourceBytes: (j['source_bytes'] as num).toInt(),
        progress: (j['progress'] as num).toInt(),
        createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
        shape: ((j['params'] as Map?)?['shape'] as String?) ?? 'full',
        itemName: j['item_name'] as String?,
        note: j['note'] as String?,
        error: j['error'] as String?,
        worker: j['worker'] as String?,
      );

  bool get canCancel => status == 'created' || status == 'uploaded';

  /// Plain words for the shop floor (same words as the desktop app).
  String get statusLabel => switch (status) {
        'created' => 'Uploading'.tr,
        'uploaded' => 'Waiting for the workshop PC'.tr,
        'processing' => 'Building 3D model'.tr,
        'done' => 'Done'.tr,
        'failed' => 'Failed'.tr,
        'cancelled' => 'Cancelled'.tr,
        _ => status,
      };
}

/// The newest published version of this app.
class LatestApp {
  LatestApp(this.version, this.notes, this.size, [this.sha256 = '']);
  final String version;
  final String notes;
  final int size;
  final String sha256;
}

class CatalogItem {
  CatalogItem(this.id, this.name, this.sku);
  final String id;
  final String name;
  final String sku;
}

/// Plain http:// is only acceptable on this phone's own network (the shop's PC or
/// server). Anything reachable over the internet must be https://.
bool isInsecureRemote(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || u.scheme != 'http') return false;
  final h = u.host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local')) return false;
  final p = h.split('.');
  if (p.length == 4 && p.every((x) => int.tryParse(x) != null)) {
    final a = int.parse(p[0]), b = int.parse(p[1]);
    if (a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31)) {
      return false;
    }
  }
  return true;
}

class ApiClient {
  ApiClient(String baseUrl, {this.token, this.onUnauthorized, http.Client? client})
      : baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _http = token == null
            ? (client ?? http.Client())
            : SignedInClient(baseUrl.trim().replaceAll(RegExp(r'/+$'), ''), client ?? http.Client());

  final String baseUrl;
  final String? token;
  /// Called when the server refuses our token (expired or switched off), from any call.
  /// Not called for a login, which has no token.
  final void Function()? onUnauthorized;
  final http.Client _http;

  static const _timeout = Duration(seconds: 30);

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Map<String, String> get _headers => {
        if (token != null) 'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  /// Decode a JSON answer, or turn a failure into an [ApiException].
  dynamic _decode(http.Response r) {
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    }
    if (r.statusCode == 401 && token != null) onUnauthorized?.call();
    throw ApiException(r.statusCode, _detail(r));
  }

  String _detail(http.Response r) {
    try {
      final d = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['detail'];
      if (d is String) return d;
      if (d is Map && d['message'] is String) return d['message'] as String;
      if (d is List && d.isNotEmpty && d.first is Map) {
        return (d.first as Map)['msg']?.toString() ?? 'Request was not valid'.tr;
      }
    } catch (_) {}
    if (r.statusCode == 401) return 'Please sign in again'.tr;
    if (r.statusCode == 403) return 'You are not allowed to do this'.tr;
    return 'Server error ({0})'.trf([r.statusCode]);
  }

  Future<http.Response> _send(Future<http.Response> Function() call, [Duration limit = _timeout]) async {
    try {
      return await call().timeout(limit);
    } on TimeoutException {
      throw ApiException(0, 'The server did not answer. Check the connection.'.tr);
    } on http.ClientException {
      throw ApiException(0, 'Cannot reach the server. Check the connection.'.tr);
    } on Exception catch (e) {
      // e.g. a failed secure (TLS) handshake, which is not a ClientException
      throw ApiException(0,
          'Could not connect ({0}). Check the date, time and connection of the phone.'.trf([e.runtimeType]));
    }
  }

  /// [otp] is the code from the authenticator app, for someone with two-step sign-in on.
  Future<LoginResult> login(String username, String password, {String? otp}) async {
    final r = await _send(() => _http.post(
          _uri('/auth/login'),
          body: {'username': username, 'password': password, 'otp': ?otp},
        ));
    final j = _decode(r) as Map<String, dynamic>;
    return LoginResult(j['access_token'] as String, j['username'] as String, j['role'] as String,
        refreshToken: j['refresh_token'] as String?);
  }

  /// Tell the server this phone's sign-in is over.
  Future<void> logout(String refreshToken) async {
    _decode(await _send(
        () => _http.post(_uri('/auth/logout'),
            headers: _headers, body: jsonEncode({'refresh_token': refreshToken})),
        const Duration(seconds: 5)));
  }

  /// What is new for this person since [since] (a UTC time from the last answer).
  /// Without [since] the server only says where to start.
  Future<NoticeFeed> notifications({String? since}) async {
    final r = await _send(() => _http.get(
          _uri('/notifications', since == null ? null : {'since': since}),
          headers: _headers,
        ));
    return NoticeFeed.fromJson(_decode(r) as Map<String, dynamic>);
  }

  /// The newest published version of this app, or null when none is published yet.
  Future<LatestApp?> latestApp() async {
    final r = await _send(() => _http.get(_uri('/app/updates/mobile/latest'), headers: _headers));
    if (r.statusCode == 404) return null;
    final j = _decode(r) as Map<String, dynamic>;
    return LatestApp(
      j['version'] as String,
      (j['notes'] as String?) ?? '',
      (j['size'] as num?)?.toInt() ?? 0,
      (j['sha256'] as String?) ?? '',
    );
  }

  /// A short-lived download address for [version]; open it in the browser.
  Future<String> appDownloadUrl(String version) async {
    final r = await _send(() => _http.get(_uri('/app/updates/mobile/download/$version'), headers: _headers));
    return (_decode(r) as Map<String, dynamic>)['url'] as String;
  }

  /// My own id (the board is asked for "my" cards by person).
  Future<String> myId() async {
    final r = await _send(() => _http.get(_uri('/auth/me'), headers: _headers));
    return (_decode(r) as Map<String, dynamic>)['id'] as String;
  }

  /// The task board: [person] is one person's cards, [team] a person and everyone under them.
  Future<TaskBoard> taskBoard({String? person, String? team}) async {
    final r = await _send(() => _http.get(
          _uri('/tasks/board', {'person': ?person, 'team': ?team}),
          headers: _headers,
        ));
    return TaskBoard.fromJson(_decode(r) as Map<String, dynamic>);
  }

  /// One row for each person under me; empty when nobody reports to me.
  Future<List<PersonLoad>> taskSummary() async {
    final r = await _send(() => _http.get(_uri('/tasks/summary'), headers: _headers));
    return (_decode(r) as List).cast<Map<String, dynamic>>().map(PersonLoad.fromJson).toList();
  }

  Future<TaskDetail> taskDetail(String id) async {
    final r = await _send(() => _http.get(_uri('/tasks/$id'), headers: _headers));
    return TaskDetail.fromJson(_decode(r) as Map<String, dynamic>);
  }

  /// A new task. [assigneeId] null with [backlog] false means "for me" (the id is left out).
  Future<void> createTask({
    required String title,
    String? description,
    String? assigneeId,
    bool backlog = false,
    String priority = 'normal',
    String? dueDate,
  }) async {
    final r = await _send(() => _http.post(
          _uri('/tasks'),
          headers: _headers,
          body: jsonEncode({
            'title': title,
            if (description != null && description.isNotEmpty) 'description': description,
            if (backlog) 'assignee_id': null else 'assignee_id': ?assigneeId,
            'priority': priority,
            'due_date': ?dueDate,
          }),
        ));
    _decode(r);
  }

  /// Move a card to another column. Moving to `blocked` needs a [blockedReason].
  Future<void> moveTask(String id, String status, {String? blockedReason}) async {
    final r = await _send(() => _http.patch(
          _uri('/tasks/$id'),
          headers: _headers,
          body: jsonEncode({'status': status, 'blocked_reason': ?blockedReason}),
        ));
    _decode(r);
  }

  Future<void> commentOnTask(String id, String note) async {
    final r = await _send(() => _http.post(
          _uri('/tasks/$id/comments'),
          headers: _headers,
          body: jsonEncode({'note': note}),
        ));
    _decode(r);
  }

  Future<List<ScanJob>> scans() async {
    final r = await _send(() => _http.get(_uri('/scans'), headers: _headers));
    return (_decode(r) as List)
        .map((e) => ScanJob.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Projects that are still open (not restored or cancelled), newest first.
  Future<List<RestorationRef>> restorations() async {
    final r = await _send(() => _http.get(_uri('/restorations'), headers: _headers));
    return (_decode(r) as List)
        .cast<Map<String, dynamic>>()
        .where((j) => j['status'] != 'restored' && j['status'] != 'cancelled')
        .map(RestorationRef.fromJson)
        .toList();
  }

  Future<ScanJob> createScan({
    required String sourceKind,
    String? itemId,
    String? restorationId,
    double? realWidthMm,
    String quality = 'normal',
    bool gcode = false,
    String shape = 'full',
  }) async {
    final r = await _send(() => _http.post(
          _uri('/scans'),
          headers: _headers,
          body: jsonEncode({
            'item_id': itemId,
            'restoration_id': restorationId,
            'source_kind': sourceKind,
            'params': {
              'real_width_mm': realWidthMm,
              'quality': quality,
              'gcode': gcode,
              'shape': shape,
            },
          }),
        ));
    return ScanJob.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<List<UploadTarget>> presignSources(
      String scanId, List<FileSpec> files) async {
    final r = await _send(() => _http.post(
          _uri('/scans/$scanId/presign'),
          headers: _headers,
          body: jsonEncode({'files': files.map((f) => f.toJson()).toList()}),
        ));
    final j = _decode(r) as Map<String, dynamic>;
    return (j['files'] as List)
        .map((e) => UploadTarget.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Send one file to the store. The body is streamed (never held in memory) and
  /// [onBytes] reports each chunk as it goes out.
  Future<void> put(UploadTarget t, Stream<List<int>> body, int length,
      void Function(int) onBytes,
      {Duration stall = const Duration(seconds: 60)}) async {
    // A big video is allowed to take as long as it needs, but not to sit still: if no
    // data moves for [stall] the upload is aborted (the uploader then retries it).
    final stalled = Completer<void>();
    Timer? idle;
    void bump() {
      idle?.cancel();
      idle = Timer(stall, () {
        if (!stalled.isCompleted) stalled.complete();
      });
    }

    final req = http.AbortableStreamedRequest(t.method, Uri.parse(t.url),
        abortTrigger: stalled.future)
      ..headers.addAll(t.headers)
      ..contentLength = length;
    final counted = body.map((chunk) {
      bump();
      onBytes(chunk.length);
      return chunk;
    });
    unawaited(req.sink
        .addStream(counted)
        .catchError((Object e) => req.sink.addError(e))
        .whenComplete(req.sink.close));
    bump();
    try {
      final res = await _http.send(req);
      bump();
      await res.stream.drain<void>();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiException(res.statusCode, 'Upload failed ({0})'.trf([res.statusCode]));
      }
    } on http.RequestAbortedException {
      throw ApiException(0, 'The upload stalled. Check the connection.'.tr);
    } on http.ClientException {
      throw ApiException(0, 'Upload interrupted. Check the connection.'.tr);
    } finally {
      idle?.cancel();
    }
  }

  Future<ScanJob> complete(String scanId, List<String> keys) async {
    final r = await _send(() => _http.post(
          _uri('/scans/$scanId/complete'),
          headers: _headers,
          body: jsonEncode({'keys': keys}),
        ));
    return ScanJob.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<void> cancel(String scanId) async {
    final r = await _send(
        () => _http.post(_uri('/scans/$scanId/cancel'), headers: _headers));
    _decode(r);
  }

  /// GET /events, held open: the server names what changed. [client] is its own connection.
  Future<http.StreamedResponse> openEvents(http.Client client) => client.send(http.Request('GET', _uri('/events'))
    ..headers.addAll({
      if (token != null) 'Authorization': 'Bearer $token',
      'Accept': 'text/event-stream',
      'Accept-Encoding': 'identity', // compression would hold events back
    }));

  // The desktop's screens all speak plain JSON to the same server; one generic
  // call per verb keeps each screen to its own logic. Paths match the desktop's.
  Future<dynamic> getJson(String path, [Map<String, String>? query]) async =>
      _decode(await _send(() => _http.get(_uri(path, query), headers: _headers)));

  Future<dynamic> _body(String verb, String path, Object? body,
          Map<String, String>? query) async =>
      _decode(await _send(() {
        final u = _uri(path, query);
        final b = body == null ? null : jsonEncode(body);
        return switch (verb) {
          'POST' => _http.post(u, headers: _headers, body: b),
          'PUT' => _http.put(u, headers: _headers, body: b),
          'PATCH' => _http.patch(u, headers: _headers, body: b),
          _ => _http.delete(u, headers: _headers),
        };
      }));

  /// A file the server answers with as raw bytes (a letter's PDF).
  Future<Uint8List> getBytes(String path) async {
    final r = await _send(() => _http.get(_uri(path), headers: {if (token != null) 'Authorization': 'Bearer $token'}));
    _decode(r.statusCode >= 200 && r.statusCode < 300 ? http.Response('', 200) : r); // an error is thrown as usual
    return r.bodyBytes;
  }

  /// A file posted as a form, with the form's other fields (a demolition picture). A full-size
  /// photo on a slow line is given longer than other calls.
  Future<dynamic> postFile(String path, List<int> bytes, String filename, String contentType,
          Map<String, String> fields, {String method = 'POST'}) async => // PUT replaces (my signature)
      _decode(await _send(() async {
        final req = http.MultipartRequest(method, _uri(path))
          ..headers.addAll({if (token != null) 'Authorization': 'Bearer $token'})
          ..fields.addAll(fields)
          ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename, contentType: MediaType.parse(contentType)));
        return http.Response.fromStream(await _http.send(req));
      }, const Duration(minutes: 3)));

  Future<dynamic> postJson(String path, [Object? body, Map<String, String>? query]) =>
      _body('POST', path, body, query);
  Future<dynamic> putJson(String path, Object body) => _body('PUT', path, body, null);
  Future<dynamic> patchJson(String path, [Object? body]) => _body('PATCH', path, body, null);
  Future<dynamic> deleteJson(String path, [Map<String, String>? query]) => _body('DELETE', path, null, query);

  /// Every product: the server returns at most 100 per call, so read page by page.
  Future<List<Map<String, dynamic>>> allItems() => allRows('/items/');

  /// Every row of a list, page by page: the server returns at most 100 a call.
  Future<List<Map<String, dynamic>>> allRows(String path, [Map<String, String> query = const {}]) async {
    final out = <Map<String, dynamic>>[];
    while (true) {
      final page = (await getJson(path, {...query, 'limit': '100', 'offset': '${out.length}'})) as List;
      out.addAll(page.cast<Map<String, dynamic>>());
      if (page.length < 100) return out;
    }
  }

  /// Owner and manager only (the server refuses everyone else).
  Future<List<CatalogItem>> items() async {
    final r = await _send(() =>
        _http.get(_uri('/items/', {'limit': '100'}), headers: _headers));
    return (_decode(r) as List)
        .map((e) => CatalogItem(e['id'] as String, e['name'] as String,
            (e['sku'] as String?) ?? ''))
        .toList();
  }
}
