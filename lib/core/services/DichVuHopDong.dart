import 'package:nhatro_kieugiang/core/utils/ThongBaoLoi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:nhatro_kieugiang/data/models/MoHinhNguoiDung.dart';

class ContractAccessException extends UserMessageException {
  const ContractAccessException(super.message);
  @override
  String toString() => message;
}

/// Resolve only contracts linked to the signed-in tenant; never guess a contract ID.
Future<Map<String, dynamic>?> findTenantContract(
  SupabaseClient db,
  UserModel? user, {
  String requestedId = '',
}) async {
  if (user == null ||
      user.maTaiKhoan.isEmpty ||
      !user.isTenant ||
      !user.isActive) {
    throw const ContractAccessException(
      'Vui lòng đăng nhập bằng tài khoản khách thuê để xem hợp đồng.',
    );
  }
  final profiles = await db
      .from('khach_thue')
      .select('ma_khach')
      .eq('ma_tai_khoan', user.maTaiKhoan);
  final tenantIds = profiles
      .map((row) => row['ma_khach']?.toString() ?? '')
      .where((id) => id.isNotEmpty)
      .toSet();
  if (tenantIds.isEmpty) return null;

  final memberships = await db
      .from('chi_tiet_hop_dong_khach_thue')
      .select('ma_hop_dong')
      .inFilter('ma_khach', tenantIds.toList());
  final memberContracts = memberships
      .map((row) => row['ma_hop_dong']?.toString() ?? '')
      .where((id) => id.isNotEmpty)
      .toSet();
  bool belongsToTenant(Map<String, dynamic> row) =>
      tenantIds.contains(row['ma_khach_dai_dien']?.toString()) ||
      memberContracts.contains(row['ma_hop_dong']?.toString());

  final requested = requestedId.trim();
  if (requested.isNotEmpty) {
    var query = db.from('hop_dong').select().eq('ma_hop_dong', requested);
    if (!memberContracts.contains(requested)) {
      query = query.inFilter('ma_khach_dai_dien', tenantIds.toList());
    }
    final row = await query.maybeSingle();
    if (row == null ||
        row['ma_hop_dong']?.toString() != requested ||
        !belongsToTenant(row)) {
      return null;
    }
    return Map<String, dynamic>.from(row);
  }

  final candidates = <String, Map<String, dynamic>>{};
  final represented = await db
      .from('hop_dong')
      .select()
      .inFilter('ma_khach_dai_dien', tenantIds.toList())
      .neq('trang_thai', 'Đã hủy')
      .order('ngay_bd', ascending: false);
  final joined = memberContracts.isEmpty
      ? <Map<String, dynamic>>[]
      : await db
            .from('hop_dong')
            .select()
            .inFilter('ma_hop_dong', memberContracts.toList())
            .neq('trang_thai', 'Đã hủy')
            .order('ngay_bd', ascending: false);
  for (final row in [...represented, ...joined]) {
    final id = row['ma_hop_dong']?.toString() ?? '';
    final status = row['trang_thai']?.toString().trim().toLowerCase() ?? '';
    if (id.isNotEmpty &&
        belongsToTenant(row) &&
        !{'đã hủy', 'dahuy'}.contains(status)) {
      candidates[id] = Map<String, dynamic>.from(row);
    }
  }
  bool active(Map<String, dynamic> row) => const {
    'còn hạn',
    'đang thuê',
    'hieuluc',
    'chờ tl',
    'chờ thanh lý',
  }.contains(row['trang_thai']?.toString().trim().toLowerCase());
  int started(Map<String, dynamic> row) =>
      DateTime.tryParse(
        row['ngay_bd']?.toString() ?? '',
      )?.millisecondsSinceEpoch ??
      0;
  final ordered = candidates.values.toList()
    ..sort((a, b) {
      final current = (active(b) ? 1 : 0).compareTo(active(a) ? 1 : 0);
      if (current != 0) return current;
      final date = started(b).compareTo(started(a));
      if (date != 0) return date;
      return b['ma_hop_dong'].toString().compareTo(a['ma_hop_dong'].toString());
    });
  return ordered.isEmpty ? null : ordered.first;
}
