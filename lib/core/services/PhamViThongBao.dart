/// Recipient checks shared by the inbox, polling and realtime callbacks.
class TenantNotificationScope {
  final String accountId;
  final String contractId;
  final String roomId;
  final String building;
  const TenantNotificationScope({
    required this.accountId,
    this.contractId = '',
    this.roomId = '',
    this.building = '',
  });
  static String text(Object? value) => value?.toString().trim() ?? '';
  bool get signedIn => accountId.isNotEmpty;
  bool ownsContract(Object? id) =>
      signedIn && contractId.isNotEmpty && text(id) == contractId;
  bool ownsRoom(Object? id) =>
      signedIn && roomId.isNotEmpty && text(id) == roomId;
  String get identity => '$accountId|$contractId|$roomId|$building';

  bool allows(Map<String, dynamic> row) {
    if (!signedIn) return false;
    final recipient = text(row['ma_tai_khoan']);
    // A private recipient takes precedence over the room/building metadata.
    if (recipient.isNotEmpty) return recipient == accountId;
    final payload = row['du_lieu_dinh_kem'];
    if (payload is Map) {
      for (final key in ['ma_hop_dong', 'ma_hop_dong_ht']) {
        if (text(payload[key]).isNotEmpty && !ownsContract(payload[key])) {
          return false;
        }
      }
      if (text(payload['ma_tai_khoan']).isNotEmpty &&
          text(payload['ma_tai_khoan']) != accountId) {
        return false;
      }
    }
    final room = text(row['ma_phong']), tower = text(row['toa_nha']);
    if (room.isNotEmpty) {
      return ownsRoom(room) &&
          (tower.isEmpty || (building.isNotEmpty && tower == building));
    }
    // Business events without an explicit recipient must never become broadcasts.
    final type = text(row['loai_thong_bao']).toLowerCase();
    if ([
      'hoadon',
      'suco',
      'hopdong',
      'taikhoan',
      'xe',
      'bangiao',
    ].contains(type)) {
      return false;
    }
    if (tower.isNotEmpty) return building.isNotEmpty && tower == building;
    return true;
  }

  static String _quoted(String value) =>
      '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
  static String _empty(String column) => 'or($column.is.null,$column.eq."")';

  /// Limits rows before sorting/pagination. UI checks still run after the query.
  String get queryFilter {
    if (!signedIn) throw StateError('Chưa đăng nhập.');
    final parts = ['ma_tai_khoan.eq.${_quoted(accountId)}'];
    if (roomId.isNotEmpty) {
      parts.add(
        'and(${_empty('ma_tai_khoan')},ma_phong.eq.${_quoted(roomId)},or(toa_nha.is.null,toa_nha.eq.""${building.isNotEmpty ? ',toa_nha.eq.${_quoted(building)}' : ''}))',
      );
    }
    if (building.isNotEmpty) {
      parts.add(
        'and(${_empty('ma_tai_khoan')},${_empty('ma_phong')},toa_nha.eq.${_quoted(building)})',
      );
    }
    parts.add(
      'and(${_empty('ma_tai_khoan')},${_empty('ma_phong')},${_empty('toa_nha')})',
    );
    return parts.join(',');
  }
}
