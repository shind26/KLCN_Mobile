import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:nhatro_kieugiang/data/models/MoHinhNguoiDung.dart';
import 'package:nhatro_kieugiang/core/utils/ThongBaoLoi.dart';
import 'DichVuHopDong.dart';
import 'QuyenThaoTacCuDan.dart';

class IncidentSubmission {
  final String id;
  final List<String> images;
  const IncidentSubmission(this.id, this.images);
}

String _incidentId() {
  final random = Random.secure();
  return 'SC${List.generate(4, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';
}

Future<IncidentSubmission> submitTenantIncident(
  SupabaseClient db,
  UserModel? user, {
  required String expectedContractId,
  required String expectedRoomId,
  required String category,
  required String description,
  required bool emergency,
  required List<Uint8List> images,
  required bool Function() isCurrent,
}) async {
  if (description.trim().isEmpty)
    throw const UserMessageException('Vui lòng mô tả sự cố.');
  if (!{
        'Điện',
        'Nước',
        'Điều hòa',
        'Cửa/Khóa',
        'Wifi/Mạng',
        'Khác',
      }.contains(category) ||
      images.length > 4)
    throw const UserMessageException(
      'Thông tin báo sự cố chưa hợp lệ. Vui lòng kiểm tra lại.',
    );
  Future<ActiveTenantContext> check() async {
    if (!isCurrent())
      throw const ContractAccessException(
        'Phiên đăng nhập đã thay đổi. Vui lòng mở lại báo sự cố.',
      );
    final active = await requireActiveTenantContext(
      db,
      user,
      requestedId: expectedContractId,
    );
    if (!isCurrent())
      throw const ContractAccessException(
        'Phiên đăng nhập đã thay đổi. Vui lòng mở lại báo sự cố.',
      );
    if (active.roomId != expectedRoomId)
      throw const ContractAccessException(
        'Thông tin phòng đã thay đổi. Vui lòng mở lại báo sự cố.',
      );
    return active;
  }

  final context = await check();
  final id = _incidentId(), uploaded = <String>[], urls = <String>[];
  var inserted = false, mayHaveCommitted = false;
  Future<void> write(Map<String, dynamic> row) async {
    mayHaveCommitted = true;
    try {
      await db.from('su_co_bao_tri').insert(row);
    } on PostgrestException catch (e) {
      if (RegExp(r'^(?:[0-9]{5}|PGRST[0-9]+)$').hasMatch(e.code ?? ''))
        mayHaveCommitted = false;
      rethrow;
    }
  }

  try {
    for (var i = 0; i < images.length; i++) {
      if (!isCurrent())
        throw const ContractAccessException(
          'Phiên đăng nhập đã thay đổi. Vui lòng mở lại báo sự cố.',
        );
      final bytes = images[i];
      final file =
          'incidents/$id/${i}_${DateTime.now().microsecondsSinceEpoch}.jpg';
      try {
        await db.storage
            .from('contracts')
            .uploadBinary(
              file,
              bytes,
              fileOptions: const FileOptions(contentType: 'image/jpeg'),
            );
        uploaded.add(file);
        urls.add(db.storage.from('contracts').getPublicUrl(file));
      } catch (_) {
        urls.add('data:image/jpeg;base64,${base64Encode(bytes)}');
      }
    }
    // Revalidate after uploads: an open form does not retain rights after checkout/moving.
    final latest = await check();
    if (latest.tenantId != context.tenantId)
      throw const ContractAccessException(
        'Hồ sơ khách thuê đã thay đổi. Vui lòng mở lại báo sự cố.',
      );
    final row = <String, dynamic>{
      'ma_su_co': id,
      'danh_muc': category,
      'noi_dung': jsonEncode({
        'mo_ta': description.trim(),
        'hinh_anh': urls,
        'muc_do': emergency ? 'Khẩn cấp' : 'Bình thường',
        'ngay_tao': DateTime.now().toIso8601String(),
      }),
      'muc_do_uu_tien': emergency ? 'Khẩn cấp' : 'Bình thường',
      'chi_phi_sua_chua': 0,
      'trang_thai': 'Chờ xử lý',
      'ngay_bao_cao': DateTime.now().toIso8601String(),
      'ma_phong': latest.roomId,
      'ma_khach_bao': latest.tenantId,
    };
    try {
      await write({...row, if (urls.isNotEmpty) 'hinh_anh': urls.first});
    } on PostgrestException catch (e) {
      if (!{'PGRST204', '42703'}.contains(e.code) ||
          !e.message.contains('hinh_anh') ||
          urls.isEmpty)
        rethrow;
      await check();
      await write(row);
    }
    inserted = true;
    return IncidentSubmission(id, urls);
  } finally {
    if (!inserted && !mayHaveCommitted && uploaded.isNotEmpty) {
      try {
        await db.storage.from('contracts').remove(uploaded);
      } catch (_) {}
    }
  }
}
