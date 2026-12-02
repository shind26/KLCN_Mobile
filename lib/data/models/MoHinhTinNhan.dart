class ChatMessage {
  final String id, threadId, senderId, senderName, senderRole, clientId, body;
  final DateTime createdAt;
  const ChatMessage({
    required this.id,
    required this.threadId,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    required this.clientId,
    required this.body,
    required this.createdAt,
  });
  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'].toString(),
    threadId: json['threadId'].toString(),
    senderId: json['senderId'].toString(),
    senderName: json['senderName']?.toString() ?? 'Ban quản lý',
    senderRole: json['senderRole']?.toString() ?? '',
    clientId: json['clientId'].toString(),
    body: json['body']?.toString() ?? '',
    createdAt: DateTime.parse(json['createdAt'].toString()),
  );
}

class ChatConversation {
  final String? id;
  final String customerId, building, roomName;
  final String? lastMessage, unavailableReason;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final bool canMessage;
  const ChatConversation({
    this.id,
    required this.customerId,
    required this.building,
    required this.roomName,
    this.lastMessage,
    this.unavailableReason,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.canMessage = true,
  });
  String get key => '$customerId\u0000$building';
  String get buildingLabel =>
      building.toLowerCase().startsWith('tòa') ? building : 'Tòa $building';
  factory ChatConversation.fromJson(Map<String, dynamic> json) =>
      ChatConversation(
        id: json['id']?.toString(),
        customerId: json['customerId'].toString(),
        building: json['building']?.toString() ?? '',
        roomName: json['roomName']?.toString() ?? '',
        lastMessage: json['lastMessage']?.toString(),
        unavailableReason: json['unavailableReason']?.toString(),
        lastMessageAt: DateTime.tryParse(
          json['lastMessageAt']?.toString() ?? '',
        ),
        unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
        canMessage: json['canMessage'] == true,
      );
}

class ChatInbox {
  final List<ChatConversation> conversations;
  final String? nextCursor;
  final int unreadCount;
  ChatInbox.fromJson(Map<String, dynamic> json)
    : conversations = (json['conversations'] as List)
          .map((e) => ChatConversation.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      nextCursor = json['nextCursor']?.toString(),
      unreadCount = (json['unreadCount'] as num?)?.toInt() ?? 0;
}

class ChatHistory {
  final List<ChatMessage> messages;
  final bool hasMore;
  ChatHistory.fromJson(Map<String, dynamic> json)
    : messages = (json['messages'] as List)
          .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      hasMore = json['hasMore'] == true;
}

class PendingChatMessage {
  final String clientId, body;
  bool sending = true;
  String? error;
  PendingChatMessage(this.clientId, this.body);
}

String normalizeChatText(String value) =>
    value.replaceAll(RegExp(r'\r\n?'), '\n').trim();
bool validChatText(String value) {
  if (value.trim().isEmpty || value.runes.length > 2000) return false;
  return !value.runes.any(
    (c) =>
        c <= 8 ||
        c == 11 ||
        c == 12 ||
        (c >= 14 && c <= 31) ||
        (c >= 127 && c <= 159) ||
        (c >= 0xd800 && c <= 0xdfff),
  );
}

List<ChatMessage> mergeChatMessages(
  List<ChatMessage> old,
  List<ChatMessage> incoming,
) {
  final map = {for (final m in old) m.id: m};
  for (final m in incoming) {
    map[m.id] = m;
  }
  return map.values.toList()
    ..sort((a, b) => BigInt.parse(a.id).compareTo(BigInt.parse(b.id)));
}
