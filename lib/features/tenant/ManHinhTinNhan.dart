import 'dart:async';
import 'package:nhatro_kieugiang/features/auth/ManHinhDangNhap.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:nhatro_kieugiang/core/services/DichVuTinNhan.dart';
import 'package:nhatro_kieugiang/core/services/DichVuXacThuc.dart';
import 'package:nhatro_kieugiang/data/models/MoHinhTinNhan.dart';

const _primary = Color(0xFF09638E);
String _errorText(Object error) => error is ChatError
    ? error.message
    : 'Chưa thể tải tin nhắn. Vui lòng thử lại.';
bool _reauth(Object error) =>
    error is ChatError && (error.status == 401 || error.status == 403);

class TenantMessagesScreen extends StatefulWidget {
  final MessagingService? service;
  const TenantMessagesScreen({super.key, this.service});
  @override
  State<TenantMessagesScreen> createState() => _TenantMessagesScreenState();
}

class _TenantMessagesScreenState extends State<TenantMessagesScreen>
    with WidgetsBindingObserver {
  late final MessagingService _service;
  List<ChatConversation> _items = [];
  String? _userId, _error, _next;
  bool _ready = false,
      _authorized = false,
      _busy = false,
      _inThread = false,
      _active = true,
      _extraPages = false;
  bool? _boundTenant, _boundActive;
  int _generation = 0;
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _service = widget.service ?? MessagingService.instance;
    WidgetsBinding.instance.addObserver(this);
    AuthService.currentUserNotifier.addListener(_accountChanged);
    _bind();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    AuthService.currentUserNotifier.removeListener(_accountChanged);
    super.dispose();
  }

  void _accountChanged() {
    final user = AuthService.currentUser;
    if (user?.maTaiKhoan != _userId ||
        user?.isTenant != _boundTenant ||
        user?.isActive != _boundActive)
      _bind();
  }

  Future<void> _bind() async {
    final generation = ++_generation, user = AuthService.currentUser;
    _timer?.cancel();
    _userId = user?.maTaiKhoan;
    _boundTenant = user?.isTenant;
    _boundActive = user?.isActive;
    setState(() {
      _ready = false;
      _authorized = false;
      _items = [];
      _error = null;
      _busy = false;
    });
    if (user == null || !user.isTenant || !user.isActive) {
      if (mounted) setState(() => _ready = true);
      return;
    }
    await _service.waitForLoginSession();
    if (!mounted || generation != _generation) return;
    await _service.bind(
      user.maTaiKhoan,
      remember: await AuthService.getRememberMe(),
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _ready = true;
      _authorized = _service.hasSession;
    });
    if (_authorized) {
      _poll();
      await _load();
    }
  }

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_active && !_inThread && !_extraPages) _load(silent: true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active && _authorized && !_inThread) _load(silent: true);
  }

  void _loginAgain() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const LoginScreen(forceReauthentication: true),
      ),
      (_) => false,
    );
  }

  Future<void> _load({bool more = false, bool silent = false}) async {
    if (_busy || !_authorized || !_active) return;
    final generation = _generation;
    _busy = true;
    if (!silent) setState(() => _error = null);
    try {
      final page = await _service.inbox(cursor: more ? _next : null);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (more) {
          final map = {for (final c in _items) c.key: c};
          for (final c in page.conversations) {
            map[c.key] = c;
          }
          _items = map.values.toList();
          _extraPages = true;
        } else {
          _items = page.conversations;
          _extraPages = false;
        }
        _next = page.nextCursor;
        _error = null;
      });
    } catch (e) {
      if (mounted && generation == _generation)
        setState(() {
          _error = _errorText(e);
          if (_reauth(e)) {
            _authorized = false;
            _items = [];
            _timer?.cancel();
          }
        });
    } finally {
      if (generation == _generation) {
        _busy = false;
        if (mounted) setState(() {});
      }
    }
  }

  Future<void> _open(ChatConversation conversation) async {
    if (_inThread || !conversation.canMessage) return;
    _inThread = true;
    setState(() => _error = null);
    final generation = _generation;
    try {
      final selected = await _service.open(conversation);
      if (!mounted || generation != _generation) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              TenantChatScreen(conversation: selected, service: _service),
        ),
      );
    } catch (e) {
      if (mounted && generation == _generation)
        setState(() {
          _error = _errorText(e);
          if (_reauth(e)) _authorized = false;
        });
    } finally {
      _inThread = false;
      if (mounted && generation == _generation) {
        if (!_service.hasSession)
          setState(() => _authorized = false);
        else
          await _load();
      }
    }
  }

  Widget _notice(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final user = AuthService.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tin nhắn'),
        actions: [
          if (_authorized)
            IconButton(
              onPressed: _busy ? null : () => _load(),
              tooltip: 'Tải lại',
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : user == null || !user.isTenant || !user.isActive
          ? _notice(
              'Vui lòng đăng nhập bằng tài khoản khách thuê để nhắn tin với ban quản lý.',
            )
          : !_authorized
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _error ??
                            _service.loginError ??
                            'Vui lòng đăng nhập lại để tiếp tục nhắn tin.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _loginAgain,
                        child: const Text('Đăng nhập lại'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : Column(
              children: [
                if (_error != null)
                  MaterialBanner(
                    content: Text(_error!),
                    actions: [
                      TextButton(
                        onPressed: () => _load(),
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _load(),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: [
                        if (_items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(28),
                            child: Text(
                              _busy
                                  ? 'Đang tải cuộc trò chuyện...'
                                  : 'Chưa có phòng hoặc cuộc trò chuyện để nhắn tin. Vui lòng liên hệ ban quản lý.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        for (final c in _items)
                          ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFEAF4FA),
                              child: Icon(
                                Icons.chat_bubble_outline,
                                color: _primary,
                              ),
                            ),
                            title: Text(
                              'Ban quản lý · ${c.buildingLabel}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${c.roomName}\n${c.lastMessage ?? c.unavailableReason ?? 'Bắt đầu cuộc trò chuyện'}',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            isThreeLine: true,
                            trailing: c.unreadCount > 0
                                ? Badge(label: Text('${c.unreadCount}'))
                                : null,
                            onTap: c.canMessage && !_inThread
                                ? () => _open(c)
                                : null,
                          ),
                        if (_next != null)
                          TextButton(
                            onPressed: _busy ? null : () => _load(more: true),
                            child: const Text('Xem thêm'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class TenantChatScreen extends StatefulWidget {
  final ChatConversation conversation;
  final MessagingService service;
  const TenantChatScreen({
    super.key,
    required this.conversation,
    required this.service,
  });
  @override
  State<TenantChatScreen> createState() => _TenantChatScreenState();
}

class _TenantChatScreenState extends State<TenantChatScreen>
    with WidgetsBindingObserver {
  late final TextEditingController _draft;
  final _scroll = ScrollController();
  late final String _id, _accountId;
  late final Map<String, PendingChatMessage> _pending;
  List<ChatMessage> _messages = [];
  String _after = '0';
  String? _error, _inputError, _lastRead;
  bool _loaded = false,
      _busy = false,
      _olderBusy = false,
      _hasOlder = false,
      _newBelow = false,
      _active = true,
      _sessionEnded = false;
  Timer? _timer;
  MessagingService get _service => widget.service;
  bool get _nearBottom =>
      !_scroll.hasClients ||
      _scroll.position.maxScrollExtent - _scroll.offset < 100;
  bool get _sending => _pending.values.any((p) => p.sending);
  @override
  void initState() {
    super.initState();
    _id = widget.conversation.id!;
    _accountId = _service.accountId ?? '';
    _pending = _service.outbox.putIfAbsent(_id, () => {});
    _draft = TextEditingController(text: _service.drafts[_id] ?? '');
    _scroll.addListener(_scrolled);
    WidgetsBinding.instance.addObserver(this);
    AuthService.currentUserNotifier.addListener(_accountChanged);
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_active) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _draft.dispose();
    _scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    AuthService.currentUserNotifier.removeListener(_accountChanged);
    super.dispose();
  }

  void _accountChanged() {
    if (AuthService.currentUser?.maTaiKhoan != _accountId && mounted) {
      _timer?.cancel();
      setState(() {
        _sessionEnded = true;
        _messages = [];
        _pending.clear();
        _draft.clear();
        _error = 'Tài khoản đã thay đổi. Vui lòng quay lại danh sách tin nhắn.';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) _load();
  }

  void _scrolled() {
    if (_nearBottom) {
      if (_newBelow) setState(() => _newBelow = false);
      _read();
    }
  }

  void _bottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      _read();
    });
  }

  void _handleFailure(Object e) {
    _error = _errorText(e);
    if (_reauth(e)) {
      _sessionEnded = true;
      _messages = [];
      _timer?.cancel();
    }
  }

  Future<void> _load() async {
    if (_busy || !_active || _sessionEnded) return;
    _busy = true;
    try {
      final page = await _service.history(_id, after: _loaded ? _after : null);
      if (!mounted || _sessionEnded) return;
      final stick = _nearBottom;
      setState(() {
        if (!_loaded) _hasOlder = page.hasMore;
        if (page.messages.isNotEmpty) _after = page.messages.last.id;
        _messages = mergeChatMessages(_messages, page.messages);
        for (final m in page.messages) {
          if (m.senderId == _accountId) _pending.remove(m.clientId);
        }
        if (_loaded && page.messages.isNotEmpty && !stick) _newBelow = true;
        _loaded = true;
        _error = null;
      });
      if (stick)
        _bottom();
      else
        _read();
    } catch (e) {
      if (mounted) setState(() => _handleFailure(e));
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _older() async {
    if (_olderBusy || _messages.isEmpty || _sessionEnded) return;
    setState(() => _olderBusy = true);
    final height = _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0,
        offset = _scroll.hasClients ? _scroll.offset : 0.0;
    try {
      final page = await _service.history(_id, before: _messages.first.id);
      if (!mounted || _sessionEnded) return;
      setState(() {
        _messages = mergeChatMessages(_messages, page.messages);
        _hasOlder = page.hasMore;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients)
          _scroll.jumpTo(
            (offset + _scroll.position.maxScrollExtent - height).clamp(
              0,
              _scroll.position.maxScrollExtent,
            ),
          );
      });
    } catch (e) {
      if (mounted) setState(() => _handleFailure(e));
    } finally {
      if (mounted) setState(() => _olderBusy = false);
    }
  }

  Future<void> _read() async {
    if (!_active || !_loaded || !_nearBottom || _sessionEnded || _after == '0')
      return;
    final id = _after, previous = _lastRead;
    if (previous != null && BigInt.parse(previous) >= BigInt.parse(id)) return;
    _lastRead = id;
    try {
      await _service.read(_id, id);
    } catch (_) {
      if (_lastRead == id) _lastRead = previous;
    }
  }

  Future<void> _send([PendingChatMessage? retry]) async {
    if (_sessionEnded || _sending || !_loaded) return;
    final body = retry?.body ?? normalizeChatText(_draft.text);
    if (!validChatText(body)) {
      setState(
        () => _inputError =
            'Tin nhắn cần có nội dung, tối đa 2.000 ký tự và không chứa ký tự điều khiển.',
      );
      return;
    }
    final pending =
        retry ?? PendingChatMessage(MessagingService.clientId(), body);
    setState(() {
      _inputError = null;
      pending.sending = true;
      pending.error = null;
      _pending[pending.clientId] = pending;
      if (retry == null) {
        _draft.clear();
        _service.drafts[_id] = '';
      }
    });
    _bottom();
    try {
      final sent = await _service.send(_id, pending);
      _pending.remove(pending.clientId);
      if (!mounted || _sessionEnded) return;
      // Chỉ tiến con trỏ khi tải lịch sử để không bỏ sót tin BQL xen giữa.
      setState(() => _messages = mergeChatMessages(_messages, [sent]));
      _bottom();
    } catch (e) {
      pending.sending = false;
      pending.error = _errorText(e);
      if (mounted)
        setState(() {
          if (_reauth(e)) _handleFailure(e);
        });
    }
  }

  Widget _bubble(
    String body, {
    required bool mine,
    String? sender,
    DateTime? time,
    PendingChatMessage? pending,
  }) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.83,
      ),
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: mine
            ? _primary.withValues(alpha: 0.10)
            : Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            mine ? 'Bạn' : sender ?? 'Ban quản lý',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 5),
          SelectableText(body),
          if (time != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${DateFormat('HH:mm · dd/MM').format(time.toLocal())}${mine ? ' · Đã gửi' : ''}',
                style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (pending != null) ...[
            const SizedBox(height: 6),
            Text(
              pending.sending
                  ? 'Đang gửi...'
                  : pending.error ?? 'Chưa gửi được.',
              style: const TextStyle(fontSize: 11),
            ),
            if (!pending.sending)
              TextButton(
                onPressed: _sending || _sessionEnded
                    ? null
                    : () => _send(pending),
                child: const Text('Gửi lại'),
              ),
          ],
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final count = _draft.text.runes.length;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ban quản lý'),
            Text(
              '${widget.conversation.buildingLabel} · ${widget.conversation.roomName}',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_error != null)
              MaterialBanner(
                content: Text(_error!),
                actions: [
                  TextButton(
                    onPressed: _sessionEnded
                        ? () => Navigator.maybePop(context)
                        : _load,
                    child: Text(_sessionEnded ? 'Quay lại' : 'Thử lại'),
                  ),
                ],
              ),
            Expanded(
              child: !_loaded && !_sessionEnded
                  ? Center(
                      child: _busy
                          ? const CircularProgressIndicator()
                          : const Text('Chưa tải được tin nhắn.'),
                    )
                  : ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      children: [
                        if (_hasOlder)
                          TextButton(
                            onPressed: _olderBusy ? null : _older,
                            child: Text(
                              _olderBusy ? 'Đang tải...' : 'Xem tin nhắn trước',
                            ),
                          ),
                        if (_messages.isEmpty &&
                            _pending.isEmpty &&
                            !_sessionEnded)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Chưa có tin nhắn. Bạn có thể bắt đầu trao đổi bên dưới.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        for (final m in _messages)
                          _bubble(
                            m.body,
                            mine: m.senderId == _accountId,
                            sender: m.senderName,
                            time: m.createdAt,
                          ),
                        if (!_sessionEnded)
                          for (final p in _pending.values)
                            _bubble(p.body, mine: true, pending: p),
                      ],
                    ),
            ),
            if (_newBelow)
              TextButton(
                onPressed: () {
                  setState(() => _newBelow = false);
                  _bottom();
                },
                child: const Text('Tin nhắn mới'),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Column(
                children: [
                  TextField(
                    controller: _draft,
                    minLines: 1,
                    maxLines: 4,
                    enabled: !_sessionEnded,
                    decoration: const InputDecoration(
                      hintText: 'Nhập tin nhắn...',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (text) {
                      if (_service.accountId == _accountId)
                        _service.drafts[_id] = text;
                      setState(() => _inputError = null);
                    },
                  ),
                  if (_inputError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _inputError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '$count/2000',
                        style: TextStyle(
                          fontSize: 12,
                          color: count > 2000
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                      FilledButton(
                        onPressed:
                            _sessionEnded ||
                                _sending ||
                                !_loaded ||
                                !validChatText(normalizeChatText(_draft.text))
                            ? null
                            : () => _send(),
                        child: const Text('Gửi'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
