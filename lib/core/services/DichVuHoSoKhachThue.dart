import 'package:supabase_flutter/supabase_flutter.dart';

const duplicateTenantCccdMessage =
    'CCCD đã được sử dụng trong một hồ sơ khác. Vui lòng kiểm tra lại hoặc liên hệ ban quản lý.';

class TenantProfileException implements Exception {
  final String message;
  const TenantProfileException(this.message);
  @override
  String toString() => message;
}

String _tenantId(String value) {
  final id = value.trim();
  if (id.isEmpty) {
    throw const TenantProfileException(
      'Không xác định được hồ sơ khách thuê. Vui lòng tải lại và thử lại.',
    );
  }
  return id;
}

/// Read-only check. A conflicting profile is never modified or reassigned.
Future<void> ensureUniqueTenantCccd(
  SupabaseClient db,
  String tenantId,
  String cccd,
) async {
  final id = _tenantId(tenantId), value = cccd.trim();
  if (value.isEmpty) return;
  final matches = await db
      .from('khach_thue')
      .select('ma_khach')
      .eq('cccd', value)
      .neq('ma_khach', id)
      .limit(1);
  if (matches.isNotEmpty)
    throw const TenantProfileException(duplicateTenantCccdMessage);
}

/// The existing database UNIQUE constraint also protects concurrent submissions.
Future<void> saveTenantProfile(
  SupabaseClient db,
  String tenantId,
  Map<String, dynamic> data,
) async {
  final id = _tenantId(tenantId);
  final payload = Map<String, dynamic>.from(data);
  if (payload['cccd'] is String)
    payload['cccd'] = (payload['cccd'] as String).trim();
  try {
    final updated = await db
        .from('khach_thue')
        .update(payload)
        .eq('ma_khach', id)
        .select('ma_khach');
    if (updated.length != 1) {
      throw const TenantProfileException(
        'Không tìm thấy hồ sơ khách thuê. Vui lòng tải lại và thử lại.',
      );
    }
  } on PostgrestException catch (error) {
    if (_isDuplicateCccd(error))
      throw const TenantProfileException(duplicateTenantCccdMessage);
    rethrow;
  }
}

bool _isDuplicateCccd(PostgrestException error) =>
    error.code == '23505' &&
    '${error.message} ${error.details ?? ''}'.toLowerCase().contains('cccd');

String tenantProfileSaveMessage(Object error) {
  if (error is TenantProfileException) return error.message;
  if (error is PostgrestException && error.code == '23505') {
    return _isDuplicateCccd(error)
        ? duplicateTenantCccdMessage
        : 'Thông tin bị trùng với hồ sơ đã có. Vui lòng kiểm tra lại hoặc liên hệ ban quản lý.';
  }
  return 'Chưa thể lưu hồ sơ. Vui lòng kiểm tra kết nối và thử lại.';
}
