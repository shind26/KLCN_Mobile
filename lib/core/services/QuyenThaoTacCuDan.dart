import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:nhatro_kieugiang/data/models/MoHinhNguoiDung.dart';
import 'DichVuHopDong.dart';

class ActiveTenantContext {
  final String accountId;
  final String tenantId;
  final Map<String, dynamic> contract;
  const ActiveTenantContext(this.accountId, this.tenantId, this.contract);
  String get contractId => contract['ma_hop_dong'].toString();
  String get roomId => contract['ma_phong'].toString();
}

bool isCurrentStay(Map<String, dynamic> contract, {DateTime? now}) {
  final status = (contract['trang_thai']?.toString() ?? '')
      .trim()
      .toLowerCase();
  if (!{
    'còn hạn',
    'đang thuê',
    'hieuluc',
    'hiệu lực',
    'chờ tl',
    'chờ thanh lý',
  }.contains(status))
    return false;
  final today = (now ?? DateTime.now())
      .toUtc()
      .add(const Duration(hours: 7))
      .toIso8601String()
      .substring(0, 10);
  String date(Object? raw) =>
      raw?.toString().split('T').first.split(' ').first ?? '';
  final start = date(contract['ngay_bd']), end = date(contract['ngay_kt']);
  return DateTime.tryParse(start) != null &&
      DateTime.tryParse(end) != null &&
      start.compareTo(today) <= 0 &&
      end.compareTo(today) >= 0 &&
      (contract['ma_phong']?.toString().trim().isNotEmpty ?? false);
}

/// Resolve a live stay independently from the history resolver, which may return ended contracts.
Future<ActiveTenantContext> requireActiveTenantContext(
  SupabaseClient db,
  UserModel? user, {
  String requestedId = '',
  DateTime? now,
}) async {
  if (user == null ||
      !user.isTenant ||
      !user.isActive ||
      user.maTaiKhoan.trim().isEmpty)
    throw const ContractAccessException(
      'Vui lòng đăng nhập bằng tài khoản khách thuê đang hoạt động.',
    );
  final account = await db
      .from('tai_khoan')
      .select('ma_tai_khoan,vai_tro,trang_thai')
      .eq('ma_tai_khoan', user.maTaiKhoan)
      .maybeSingle();
  if (account == null ||
      !UserModel.fromJson(Map<String, dynamic>.from(account)).isActive ||
      !UserModel.fromJson(Map<String, dynamic>.from(account)).isTenant)
    throw const ContractAccessException(
      'Tài khoản hiện không được phép thực hiện thao tác này. Vui lòng liên hệ ban quản lý.',
    );
  final profiles = await db
      .from('khach_thue')
      .select('ma_khach')
      .eq('ma_tai_khoan', user.maTaiKhoan);
  final ids = profiles
      .map((r) => r['ma_khach']?.toString() ?? '')
      .where((id) => id.isNotEmpty)
      .toSet();
  if (ids.isEmpty)
    throw const ContractAccessException(
      'Không tìm thấy hồ sơ khách thuê thuộc tài khoản của bạn.',
    );
  final members = await db
      .from('chi_tiet_hop_dong_khach_thue')
      .select('ma_hop_dong,ma_khach,trang_thai_luu_tru')
      .inFilter('ma_khach', ids.toList());
  final living = members
      .where((m) => {'Đang ở', 'DangO'}.contains(m['trang_thai_luu_tru']))
      .toList();
  final memberIds = living.map((m) => m['ma_hop_dong'].toString()).toSet();
  final represented = await db
      .from('hop_dong')
      .select()
      .inFilter('ma_khach_dai_dien', ids.toList());
  final joined = memberIds.isEmpty
      ? <Map<String, dynamic>>[]
      : await db
            .from('hop_dong')
            .select()
            .inFilter('ma_hop_dong', memberIds.toList());
  final candidates = <String, ActiveTenantContext>{};
  for (final row in [...represented, ...joined]) {
    if (!isCurrentStay(row, now: now)) continue;
    final id = row['ma_hop_dong']?.toString() ?? '';
    if (id.isEmpty || (requestedId.isNotEmpty && id != requestedId)) continue;
    final rep = row['ma_khach_dai_dien']?.toString() ?? '';
    final membership = living.where(
      (m) => m['ma_hop_dong'] == id && ids.contains(m['ma_khach']),
    );
    final tenant = ids.contains(rep)
        ? rep
        : membership.isNotEmpty
        ? membership.first['ma_khach'].toString()
        : '';
    if (tenant.isNotEmpty)
      candidates[id] = ActiveTenantContext(
        user.maTaiKhoan,
        tenant,
        Map<String, dynamic>.from(row),
      );
  }
  final ordered = candidates.values.toList()
    ..sort((a, b) {
      final d = b.contract['ngay_bd'].toString().compareTo(
        a.contract['ngay_bd'].toString(),
      );
      return d != 0 ? d : b.contractId.compareTo(a.contractId);
    });
  if (ordered.isEmpty)
    throw const ContractAccessException(
      'Bạn không còn hợp đồng đang thuê nên chưa thể gửi yêu cầu mới. Bạn vẫn có thể xem lịch sử hoặc liên hệ ban quản lý.',
    );
  return ordered.first;
}
