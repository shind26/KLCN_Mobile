import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:nhatro_kieugiang/data/models/MoHinhTinNhan.dart';

class ChatError implements Exception {
  final String message;
  final int status;
  const ChatError(this.message, [this.status = 0]);
  @override
  String toString() => message;
}

class MessagingService {
  static final instance = MessagingService();
  final http.Client _client;
  final FlutterSecureStorage _storage;
  final String baseUrl;
  String? _accountId, _accessToken, _refreshToken;
  DateTime? _expiresAt;
  bool _remember = false;
  int _epoch = 0;
  Future<void>? _refreshing;
  Future<void>? _loginSession;
  String? loginError;
  Future<void> _storageQueue = Future.value();
  final Map<String, String> drafts = {};
  final Map<String, Map<String, PendingChatMessage>> outbox = {};
  final ValueNotifier<int> unreadCount = ValueNotifier(0);
  MessagingService({
    http.Client? client,
    FlutterSecureStorage? storage,
    String? apiBaseUrl,
  }) : _client = client ?? http.Client(),
       _storage = storage ?? const FlutterSecureStorage(),
       baseUrl = (apiBaseUrl ?? _defaultUrl()).replaceAll(RegExp(r'/+$'), '');
  static String _defaultUrl() {
    const configured = String.fromEnvironment('MESSAGING_API_URL');
    if (configured.isNotEmpty) return configured;
    if (!kDebugMode) return '';
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? 'http://10.0.2.2:3000'
        : 'http://127.0.0.1:3000';
  }

  String? get accountId => _accountId;
  bool get hasSession => _refreshToken != null;
  String _key(String user) =>
      'mobile_messages_v1_${sha256.convert(utf8.encode(baseUrl)).toString().substring(0, 16)}_$user';
  Future<void> _storageAction(Future<void> Function() action) {
    final next = _storageQueue.catchError((_) {}).then((_) => action());
    _storageQueue = next;
    return next;
  }

  Future<void> bind(String userId, {required bool remember}) async {
    if (_accountId == userId) {
      _remember = remember;
      return;
    }
    await clearSession();
    _accountId = userId;
    _remember = remember;
    if (!remember) return;
    final epoch = _epoch;
    try {
      final saved = await _storage.read(key: _key(userId));
      if (saved == null || epoch != _epoch) return;
      final value = Map<String, dynamic>.from(jsonDecode(saved));
      if (value['accountId'] != userId) throw const FormatException();
      await _accept(value, epoch);
    } catch (_) {
      if (epoch == _epoch) {
        _accessToken = null;
        _refreshToken = null;
        _expiresAt = null;
      }
    }
  }

  Future<void> clearSession() async {
    final old = _accountId;
    _epoch++;
    _accountId = null;
    _accessToken = null;
    _refreshToken = null;
    _expiresAt = null;
    _refreshing = null;
    _loginSession = null;
    loginError = null;
    drafts.clear();
    outbox.clear();
    unreadCount.value = 0;
    if (old != null) {
      try {
        await _storageAction(() => _storage.delete(key: _key(old)));
      } catch (_) {}
    }
  }

  Uri _url(String path, [Map<String, String>? query]) {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        (!kDebugMode && uri.scheme != 'https') ||
        !['http', 'https'].contains(uri.scheme)) {
      throw const ChatError('Tin nhắn chưa sẵn sàng. Vui lòng thử lại sau.');
    }
    return uri.replace(
      path: '/api/mobile/messages$path',
      queryParameters: query,
    );
  }

  Future<Map<String, dynamic>> _fetch(
    String path, {
    Map<String, dynamic>? body,
    String? token,
    Map<String, String>? query,
    Duration? timeout,
  }) async {
    try {
      final uri = _url(path, query),
          headers = {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          };
      final response =
          await (body == null
                  ? _client.get(uri, headers: headers)
                  : _client.post(uri, headers: headers, body: jsonEncode(body)))
              .timeout(timeout ?? Duration(seconds: body == null ? 15 : 30));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      if (response.statusCode < 200 || response.statusCode >= 300)
        throw ChatError(
          decoded['error'] is String
              ? decoded['error']
              : 'Chưa thể thực hiện. Vui lòng thử lại.',
          response.statusCode,
        );
      return decoded;
    } on ChatError {
      rethrow;
    } on TimeoutException {
      throw const ChatError(
        'Kết nối đang chậm. Vui lòng thử lại sau giây lát.',
      );
    } catch (_) {
      throw const ChatError(
        'Chưa thể kết nối tin nhắn. Vui lòng kiểm tra mạng và thử lại.',
      );
    }
  }

  Future<void> _accept(Map<String, dynamic> value, int epoch) async {
    if (epoch != _epoch || _accountId == null)
      throw const ChatError(
        'Tài khoản đã thay đổi. Vui lòng mở lại tin nhắn.',
        401,
      );
    final returnedId = value['account'] is Map
        ? value['account']['id']
        : value['accountId'];
    if (returnedId != _accountId)
      throw const ChatError(
        'Vui lòng dùng đúng tài khoản đang đăng nhập.',
        401,
      );
    final access = value['accessToken'], refresh = value['refreshToken'];
    final expiry = DateTime.tryParse(value['expiresAt']?.toString() ?? '');
    if (access is! String ||
        refresh is! String ||
        access.length > 4096 ||
        refresh.length > 4096 ||
        !access.startsWith('mm1.') ||
        !refresh.startsWith('mm1.') ||
        expiry == null)
      throw const ChatError('Chưa thể xác thực tin nhắn. Vui lòng thử lại.');
    _accessToken = access;
    _refreshToken = refresh;
    _expiresAt = expiry;
    if (_remember) {
      final user = _accountId!;
      final saved = jsonEncode({
        'accountId': user,
        'accessToken': access,
        'refreshToken': refresh,
        'expiresAt': expiry.toUtc().toIso8601String(),
      });
      try {
        await _storageAction(() async {
          if (epoch == _epoch)
            await _storage.write(key: _key(user), value: saved);
        });
      } catch (_) {
        /* Giữ phiên RAM, không lưu vào nơi kém bảo mật hơn. */
      }
    }
  }

  // Credentials are used only for this request, never stored in the session.
  void prepareLoginSession({
    required String userId,
    required String username,
    required String password,
    required bool remember,
  }) {
    final cleanup = clearSession();
    final epoch = _epoch;
    final pending = () async {
      try {
        await cleanup;
        if (epoch != _epoch) return;
        _accountId = userId;
        _remember = remember;
        try {
          await _storageAction(() => _storage.delete(key: _key(userId)));
        } catch (_) {}
        if (epoch != _epoch) return;
        await authenticate(
          username,
          password,
          timeout: const Duration(seconds: 8),
        );
      } catch (error) {
        if (epoch == _epoch) {
          loginError = error is ChatError
              ? error.message
              : 'Chưa thể kết nối tin nhắn. Vui lòng đăng nhập lại.';
        }
      }
    }();
    _loginSession = pending;
    unawaited(
      pending.then((_) {
        if (identical(_loginSession, pending)) _loginSession = null;
      }),
    );
  }

  Future<void> waitForLoginSession() async {
    await _loginSession;
  }

  Future<void> authenticate(
    String username,
    String password, {
    Duration? timeout,
  }) async {
    final epoch = _epoch;
    final value = await _fetch(
      '/session',
      body: {'username': username, 'password': password},
      timeout: timeout,
    );
    await _accept(value, epoch);
  }

  Future<void> _refresh() async {
    final token = _refreshToken, epoch = _epoch;
    if (token == null)
      throw const ChatError('Vui lòng xác thực tài khoản để mở tin nhắn.', 401);
    await _accept(
      await _fetch('/session', body: {'refreshToken': token}),
      epoch,
    );
  }

  Future<void> _ensureAccess({bool force = false}) async {
    if (!force &&
        _accessToken != null &&
        _expiresAt != null &&
        _expiresAt!.isAfter(DateTime.now().add(const Duration(seconds: 20))))
      return;
    final pending = _refreshing ??= _refresh();
    try {
      await pending;
    } finally {
      if (identical(_refreshing, pending)) _refreshing = null;
    }
  }

  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final epoch = _epoch;
    try {
      await waitForLoginSession();
      if (epoch != _epoch)
        throw const ChatError(
          'Tài khoản đã thay đổi. Vui lòng mở lại tin nhắn.',
          401,
        );
      await _ensureAccess();
      if (epoch != _epoch)
        throw const ChatError(
          'Tài khoản đã thay đổi. Vui lòng mở lại tin nhắn.',
          401,
        );
      Map<String, dynamic> result;
      try {
        result = await _fetch(
          path,
          body: body,
          token: _accessToken,
          query: query,
        );
      } on ChatError catch (e) {
        if (e.status != 401 || epoch != _epoch) rethrow;
        await _ensureAccess(force: true);
        if (epoch != _epoch)
          throw const ChatError(
            'Tài khoản đã thay đổi. Vui lòng mở lại tin nhắn.',
            401,
          );
        result = await _fetch(
          path,
          body: body,
          token: _accessToken,
          query: query,
        );
      }
      if (epoch != _epoch)
        throw const ChatError(
          'Tài khoản đã thay đổi. Vui lòng mở lại tin nhắn.',
          401,
        );
      return result;
    } on ChatError catch (e) {
      if ((e.status == 401 || e.status == 403) && epoch == _epoch) {
        final user = _accountId;
        final remember = _remember;
        await clearSession();
        _accountId = user;
        _remember = remember;
      }
      rethrow;
    }
  }

  Future<ChatInbox> inbox({String? cursor}) async {
    final page = ChatInbox.fromJson(
      await request('', query: cursor == null ? null : {'cursor': cursor}),
    );
    unreadCount.value = page.unreadCount;
    return page;
  }

  Future<ChatConversation> open(ChatConversation conversation) async {
    if (conversation.id != null) return conversation;
    final value = await request('', body: {'building': conversation.building});
    return ChatConversation.fromJson(
      Map<String, dynamic>.from(value['conversation']),
    );
  }

  Future<ChatHistory> history(
    String id, {
    String? before,
    String? after,
  }) async => ChatHistory.fromJson(
    await request(
      '/threads/$id',
      query: {
        if (before != null) 'before': before,
        if (after != null) 'after': after,
      },
    ),
  );
  Future<ChatMessage> send(String id, PendingChatMessage pending) async {
    final value = await request(
      '/threads/$id',
      body: {'body': pending.body, 'clientId': pending.clientId},
    );
    return ChatMessage.fromJson(Map<String, dynamic>.from(value['message']));
  }

  Future<void> read(String id, String messageId) async {
    await request('/threads/$id/read', body: {'lastMessageId': messageId});
  }

  static String clientId() {
    final random = Random.secure(),
        bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
