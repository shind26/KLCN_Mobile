import 'package:supabase_flutter/supabase_flutter.dart';
import 'PhamViThongBao.dart';

Future<List<Map<String, dynamic>>> loadTenantNotifications(
  SupabaseClient db,
  TenantNotificationScope scope, {
  int limit = 30,
}) async {
  if (!scope.signedIn) return [];
  final rows = await db
      .from('thong_bao')
      .select()
      .or(scope.queryFilter)
      .order('ngay_tao', ascending: false)
      .limit(limit);
  return rows
      .map((r) => Map<String, dynamic>.from(r))
      .where(scope.allows)
      .toList();
}

/// Shared room/building notifications are read locally, not through a shared da_doc flag.
Future<void> markTenantNotificationsRead(
  SupabaseClient db,
  TenantNotificationScope scope,
  Iterable<String> ids, {
  bool Function()? isCurrent,
}) async {
  if (!scope.signedIn) return;
  final selected = ids.where((id) => id.isNotEmpty).toSet().toList();
  if (selected.isEmpty) return;
  final rows = await db
      .from('thong_bao')
      .select(
        'ma_thong_bao,ma_tai_khoan,ma_phong,toa_nha,loai_thong_bao,du_lieu_dinh_kem',
      )
      .inFilter('ma_thong_bao', selected)
      .eq('ma_tai_khoan', scope.accountId);
  final owned = rows
      .where(
        (row) => row['ma_tai_khoan'] == scope.accountId && scope.allows(row),
      )
      .map((r) => r['ma_thong_bao'].toString())
      .toList();
  if (owned.isEmpty || (isCurrent != null && !isCurrent())) return;
  await db
      .from('thong_bao')
      .update({'da_doc': true})
      .inFilter('ma_thong_bao', owned)
      .eq('ma_tai_khoan', scope.accountId);
}
