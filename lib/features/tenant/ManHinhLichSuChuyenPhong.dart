import 'package:nhatro_kieugiang/core/utils/ThongBaoLoi.dart';
import 'package:flutter/material.dart';
import 'package:nhatro_kieugiang/core/services/DichVuXacThuc.dart';
import 'package:nhatro_kieugiang/core/utils/ThongBaoHelper.dart';
import 'package:nhatro_kieugiang/core/utils/TienIchDinhDang.dart';
import 'package:nhatro_kieugiang/core/widgets/LoadingMeoMeo.dart';
import 'package:nhatro_kieugiang/data/models/MoHinhHopDong.dart';
import 'package:nhatro_kieugiang/features/tenant/ManHinhChiTietHopDong.dart';
import 'package:nhatro_kieugiang/features/tenant/ManHinhChuyenPhongThanhCong.dart';
import 'package:nhatro_kieugiang/features/tenant/ManHinhTimKiemChuyenPhong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Màn hình: Lịch Sử Chuyển Phòng (Room Transfer History)
/// Theo dõi toàn bộ danh sách đơn yêu cầu chuyển phòng, tiến độ phê duyệt,
/// biên bản nghiệm thu hiện trạng và lịch dọn phòng.
class RoomTransferHistoryScreen extends StatefulWidget {
  final String? currentRoomNumber;
  final String? maHopDong;
  final HopDongModel? hopDong;

  const RoomTransferHistoryScreen({
    super.key,
    this.currentRoomNumber,
    this.maHopDong,
    this.hopDong,
  });

  @override
  State<RoomTransferHistoryScreen> createState() =>
      _RoomTransferHistoryScreenState();
}

class _RoomTransferHistoryScreenState extends State<RoomTransferHistoryScreen> {
  // ── Theme Navy Sang Trọng Đồng Bộ Hệ Thống ──
  static const _navyDark = Color(0xFF0F2042);
  static const _navyAccent = Color(0xFF1E3A8A);
  static const _navyBlue = Color(0xFF09638E);
  static const _bg = Color(0xFFF1F6FA);
  static const _textDark = Color(0xFF0F172A);

  int _selectedFilterIndex =
      0; // 0: Tất cả, 1: Đang xử lý, 2: Đã duyệt, 3: Đã hủy/Từ chối
  bool _isLoading = true;
  bool _isDaiDien = true;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  String? _activeRoomNumber;

  List<Map<String, dynamic>> _danhSachYccp = [];
  RealtimeChannel? _rtChannel;

  void _thongBaoKhongCoQuyen({required String hanhDong}) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.admin_panel_settings_outlined,
                color: Color(0xFFD97706),
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Quyền Hạn Đại Diện',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Bạn đang đăng nhập với tư cách Thành viên phòng (Bạn cùng phòng).',
              style: TextStyle(
                fontSize: 13.5,
                color: Colors.grey.shade700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 18,
                    color: Color(0xFF09638E),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Theo quy định hợp đồng, thủ tục "$hanhDong" chỉ có Người đại diện (Trưởng phòng đứng tên trên hợp đồng) mới có thẩm quyền thực hiện.',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1E293B),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Vui lòng báo cho Người đại diện của phòng bạn để tiến hành thủ tục này nhé!',
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade600,
                height: 1.3,
              ),
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF09638E),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: const Text(
                'Đã hiểu',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _fetchTransferRequests();
    _initRealtime();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _rtChannel?.unsubscribe();
    super.dispose();
  }

  void _initRealtime() {
    try {
      final db = Supabase.instance.client;
      _rtChannel =
          db.channel(
              'public:yccp_history_${DateTime.now().millisecondsSinceEpoch}',
            )
            ..onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'yeu_cau_chuyen_phong',
              callback: (_) {
                _fetchTransferRequests(isSilent: true);
              },
            )
            ..subscribe();
    } catch (_) {}
  }

  Future<void> _fetchTransferRequests({bool isSilent = false}) async {
    if (!isSilent) setState(() => _isLoading = true);

    try {
      final db = Supabase.instance.client;
      String? contractCode = widget.maHopDong ?? widget.hopDong?.maHopDong;
      final curRoom =
          widget.currentRoomNumber ?? widget.hopDong?.maPhong ?? 'P203';

      final user = AuthService.currentUser;
      bool userIsDaiDien = true;
      if (user != null) {
        final authRole = user.vaiTro.toLowerCase();
        if (authRole.contains('admin') ||
            authRole.contains('chutro') ||
            authRole.contains('quanly')) {
          userIsDaiDien = true;
        } else if (authRole.contains('thanhvien') ||
            authRole.contains('banocung') ||
            authRole.contains('ocung')) {
          userIsDaiDien = false;
        } else if (user.maTaiKhoan.isNotEmpty) {
          final kt = await db
              .from('khach_thue')
              .select('ma_khach')
              .eq('ma_tai_khoan', user.maTaiKhoan)
              .maybeSingle();
          if (kt != null) {
            final maKhach = kt['ma_khach']?.toString() ?? '';
            final cthd = await db
                .from('chi_tiet_hop_dong_khach_thue')
                .select('ma_hop_dong, vai_tro')
                .eq('ma_khach', maKhach)
                .maybeSingle();
            if (cthd != null) {
              contractCode ??= cthd['ma_hop_dong']?.toString();
              final vt = (cthd['vai_tro']?.toString() ?? '').toLowerCase();
              if (vt.contains('ở cùng') ||
                  vt.contains('thành viên') ||
                  vt.contains('ocung')) {
                userIsDaiDien = false;
              } else if (vt.contains('đại diện') ||
                  vt.contains('trưởng phòng')) {
                userIsDaiDien = true;
              }
            }
          }
        }
      }

      if (contractCode == null || contractCode.isEmpty) {
        if (user != null && user.maTaiKhoan.isNotEmpty) {
          final kt = await db
              .from('khach_thue')
              .select('ma_khach')
              .eq('ma_tai_khoan', user.maTaiKhoan)
              .maybeSingle();
          if (kt != null) {
            final cthd = await db
                .from('chi_tiet_hop_dong_khach_thue')
                .select('ma_hop_dong')
                .eq('ma_khach', kt['ma_khach'])
                .limit(1)
                .maybeSingle();
            if (cthd != null) {
              contractCode = cthd['ma_hop_dong']?.toString();
            }
          }
        }
      }

      var query = db.from('yeu_cau_chuyen_phong').select();

      if (contractCode != null && contractCode.isNotEmpty) {
        query = query.or(
          'ma_hop_dong_ht.eq.$contractCode,ma_phong_cu.eq.$curRoom',
        );
      }

      final rows = await query.order('ngay_tao', ascending: false);
      final List<Map<String, dynamic>> combinedList =
          List<Map<String, dynamic>>.from(rows as List);

      // Nạp thêm các Phụ Lục Chuyển Phòng ĐÃ DUYỆT từ bảng phu_luc_hop_dong
      try {
        var plQuery = db.from('phu_luc_hop_dong').select();
        if (contractCode != null && contractCode.isNotEmpty) {
          plQuery = plQuery.eq('ma_hop_dong', contractCode);
        }
        final plRows = await plQuery;
        for (final pl in plRows) {
          final maPhuLuc = pl['ma_phu_luc']?.toString() ?? '';
          final maPhongMoi = pl['ma_phong_moi']?.toString() ?? '';
          final noiDung = pl['noi_dung_dieu_chinh']?.toString() ?? '';
          final trangThai = pl['trang_thai']?.toString() ?? '';

          // Nhận diện phụ lục chuyển phòng
          final isChuyenPhong =
              maPhongMoi.isNotEmpty ||
              maPhuLuc.toUpperCase().startsWith('PLCP') ||
              noiDung.toLowerCase().contains('chuyển');

          if (!isChuyenPhong) continue;

          // Trích xuất mã yêu cầu chuyển phòng nếu có trong nội dung (VD: YCCP_42501451)
          String ticketCode = maPhuLuc;
          final match = RegExp(r'YCCP_\w+').firstMatch(noiDung);
          if (match != null) {
            ticketCode = match.group(0)!;
          }

          // Kiểm tra xem mã này đã có trong danh sách yeu_cau_chuyen_phong chưa
          final alreadyExists = combinedList.any(
            (item) =>
                (item['ma_yeu_cau']?.toString() ?? '').toLowerCase() ==
                ticketCode.toLowerCase(),
          );

          if (!alreadyExists) {
            // Trích xuất phòng cũ từ nội dung nếu có (VD: "từ P203 sang phòng P105")
            String oldRoom = curRoom;
            final roomMatch = RegExp(
              r'từ\s+(P\w+)',
              caseSensitive: false,
            ).firstMatch(noiDung);
            if (roomMatch != null) {
              oldRoom = roomMatch.group(1)!;
            }

            combinedList.add({
              'ma_yeu_cau': ticketCode,
              'ma_hop_dong_ht': pl['ma_hop_dong'] ?? contractCode ?? '',
              'ma_phong_cu': oldRoom,
              'ma_phong_moi': maPhongMoi.isNotEmpty ? maPhongMoi : 'Phòng mới',
              'tien_coc_bao_luu': pl['chenh_lech_tien_coc'] ?? 0,
              'thoi_gian_hen': pl['ngay_lap'] ?? '',
              'nguoi_don_bql': 'BQL Kiều Giang',
              'tien_phat_sinh': 0,
              'tien_dien_nuoc_cu': 0,
              'tien_hu_hai_cu': 0,
              'trang_thai_tien_do': trangThai.isNotEmpty
                  ? trangThai
                  : 'Đã duyệt',
              'ngay_tao':
                  pl['ngay_lap'] != null && pl['ngay_lap'].toString().isNotEmpty
                  ? '${pl['ngay_lap']}T00:00:00Z'
                  : DateTime.now().toIso8601String(),
              'ghi_chu_hu_hai': null,
              'ly_do_chuyen': noiDung.isNotEmpty
                  ? noiDung
                  : 'Chuyển sang phòng $maPhongMoi theo phụ lục $maPhuLuc',
              'ma_phu_luc': maPhuLuc,
              'is_from_phu_luc': true,
            });
          }
        }
      } catch (e) {
        debugPrint('[YCCP_HISTORY] Lỗi nạp phụ lục chuyển phòng: $e');
      }

      // Sắp xếp đơn mới nhất lên trước
      combinedList.sort((a, b) {
        final dateA = a['ngay_tao']?.toString() ?? '';
        final dateB = b['ngay_tao']?.toString() ?? '';
        return dateB.compareTo(dateA);
      });

      // TỰ ĐỘNG ĐỒNG BỘ PHÒNG HIỆN TẠI NẾU CÓ PHỤ LỤC / ĐƠN CHUYỂN PHÒNG ĐÃ DUYỆT
      String? latestApprovedNewRoom;
      for (final item in combinedList) {
        final st = item['trang_thai_tien_do']?.toString() ?? '';
        final stLower = st.toLowerCase().trim();
        final newR = item['ma_phong_moi']?.toString() ?? '';
        final isApproved = !stLower.contains('chờ') &&
            !stLower.contains('cho') &&
            (stLower.contains('đã duyệt') ||
                stLower.contains('da duyet') ||
                stLower.contains('hoàn tất') ||
                stLower.contains('hoan tat') ||
                stLower == 'approved');
        if (isApproved &&
            newR.isNotEmpty &&
            newR != 'Phòng mới') {
          latestApprovedNewRoom = newR;
          break;
        }
      }

      // Nếu đã có phòng mới được duyệt (VD: P105), cập nhật phòng đang ở cho các đơn đang chờ duyệt
      if (latestApprovedNewRoom != null && latestApprovedNewRoom.isNotEmpty) {
        for (final item in combinedList) {
          final st = (item['trang_thai_tien_do']?.toString() ?? '')
              .toLowerCase()
              .trim();
          final isPending =
              st.contains('chờ') || st.contains('đang') || st.contains('xử lý');
          if (isPending) {
            final oldR = item['ma_phong_cu']?.toString() ?? '';
            if (oldR != latestApprovedNewRoom) {
              item['ma_phong_cu'] = latestApprovedNewRoom;
              final ycCode = item['ma_yeu_cau']?.toString() ?? '';
              if (ycCode.isNotEmpty && !ycCode.startsWith('PLCP')) {
                try {
                  db
                      .from('yeu_cau_chuyen_phong')
                      .update({'ma_phong_cu': latestApprovedNewRoom})
                      .eq('ma_yeu_cau', ycCode)
                      .then(
                        (_) => debugPrint(
                          '[YCCP] Đã sync ma_phong_cu của $ycCode sang $latestApprovedNewRoom',
                        ),
                      );
                } catch (_) {}
              }
            }
          }
        }
      }

      if (mounted) {
        setState(() {
          if (latestApprovedNewRoom != null &&
              latestApprovedNewRoom.isNotEmpty) {
            _activeRoomNumber = latestApprovedNewRoom;
          }
          _isDaiDien = userIsDaiDien;
          _danhSachYccp = combinedList;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[YCCP_HISTORY] Lỗi tải lịch sử chuyển phòng: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Đếm số lượng theo trạng thái ──
  int get _countInProgress => _danhSachYccp.where((r) {
    final st = r['trang_thai_tien_do']?.toString() ?? '';
    return st == 'Chờ duyệt' ||
        st == 'Đang xử lý' ||
        st == 'Đã kiểm tra' ||
        st == 'Chờ khách xác nhận' ||
        st == 'Khách đã xác nhận' ||
        st == 'Chờ chủ duyệt';
  }).length;

  int get _countCompleted => _danhSachYccp.where((r) {
    final st = r['trang_thai_tien_do']?.toString() ?? '';
    return st == 'Đã duyệt' || st == 'Hoàn tất';
  }).length;

  int get _countCancelled => _danhSachYccp.where((r) {
    final st = r['trang_thai_tien_do']?.toString() ?? '';
    return st == 'Từ chối' || st == 'Đã hủy';
  }).length;

  List<Map<String, dynamic>> get _filteredList {
    var list = _danhSachYccp;

    // Lọc theo Tab
    if (_selectedFilterIndex == 1) {
      list = list.where((r) {
        final st = r['trang_thai_tien_do']?.toString() ?? '';
        return st == 'Chờ duyệt' ||
            st == 'Đang xử lý' ||
            st == 'Đã kiểm tra' ||
            st == 'Chờ khách xác nhận' ||
            st == 'Khách đã xác nhận' ||
            st == 'Chờ chủ duyệt';
      }).toList();
    } else if (_selectedFilterIndex == 2) {
      list = list.where((r) {
        final st = r['trang_thai_tien_do']?.toString() ?? '';
        return st == 'Đã duyệt' || st == 'Hoàn tất';
      }).toList();
    } else if (_selectedFilterIndex == 3) {
      list = list.where((r) {
        final st = r['trang_thai_tien_do']?.toString() ?? '';
        return st == 'Từ chối' || st == 'Đã hủy';
      }).toList();
    }

    // Lọc theo từ khóa tìm kiếm
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      list = list.where((r) {
        final maYC = (r['ma_yeu_cau'] ?? '').toString().toLowerCase();
        final phongCu = (r['ma_phong_cu'] ?? '').toString().toLowerCase();
        final phongMoi = (r['ma_phong_moi'] ?? '').toString().toLowerCase();
        final lyDo = (r['ly_do_chuyen'] ?? '').toString().toLowerCase();
        return maYC.contains(q) ||
            phongCu.contains(q) ||
            phongMoi.contains(q) ||
            lyDo.contains(q);
      }).toList();
    }

    return list;
  }

  // ── Mở màn hình biên bản nghiệm thu / chi tiết ──
  Future<void> _moManHinhNghiemThu(Map<String, dynamic> r) async {
    final maYC = r['ma_yeu_cau']?.toString() ?? '';
    final maPhongCu =
        r['ma_phong_cu']?.toString() ?? widget.currentRoomNumber ?? 'P203';
    final maPhongMoi = r['ma_phong_moi']?.toString() ?? 'P201';

    Map<String, dynamic>? phongMoiData;
    try {
      final res = await Supabase.instance.client
          .from('phong')
          .select()
          .eq('ma_phong', maPhongMoi)
          .maybeSingle();
      if (res != null) {
        phongMoiData = res;
      }
    } catch (_) {}

    final giaThueMoi = (phongMoiData?['gia_thue'] as num?) ?? 3500000;
    final tienCocMoi = (phongMoiData?['tien_dat_coc'] as num?) ?? giaThueMoi;
    final tangMoi = (phongMoiData?['tang'] as num?)?.toInt() ?? 2;
    final dienTichMoi = (phongMoiData?['dien_tich'] as num?)?.toInt() ?? 26;

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoomTransferSuccessScreen(
          ticketCode: maYC,
          targetRoom: {
            'maPhong': maPhongMoi,
            'toaNha': phongMoiData?['toa_nha']?.toString() ?? 'Kiêu Giang',
            'tang': tangMoi,
            'dienTich': dienTichMoi,
            'giaThue': giaThueMoi,
            'tienDatCoc': tienCocMoi,
          },
          currentRoomNumber: maPhongCu,
          currentPrice:
              (r['tien_coc_bao_luu'] as num?) ??
              widget.hopDong?.giaThueThaoThuan ??
              3800000,
          moveInDateFormatted: r['thoi_gian_hen']?.toString() ?? '',
          reason: r['ly_do_chuyen']?.toString() ?? 'Chuyển phòng theo yêu cầu',
          note: '',
        ),
      ),
    ).then((_) => _fetchTransferRequests(isSilent: true));
  }

  // ── Xử lý Hủy đơn chuyển phòng ──
  Future<void> _xacNhanHuyDon(Map<String, dynamic> r) async {
    final maYC = r['ma_yeu_cau']?.toString() ?? '';
    final currentActive =
        _activeRoomNumber ??
        widget.currentRoomNumber ??
        widget.hopDong?.maPhong ??
        'P105';
    final rawPhongCu = r['ma_phong_cu']?.toString() ?? '';
    final maPhongCu = rawPhongCu.isNotEmpty && rawPhongCu != 'P203'
        ? rawPhongCu
        : currentActive;
    final maPhongMoi = r['ma_phong_moi']?.toString() ?? 'phòng mới';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.warning_amber_rounded,
                color: Color(0xFFEF4444),
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: const Text(
                'Hủy yêu cầu\nchuyển phòng?',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  height: 1.25,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Bạn có chắc chắn muốn hủy đơn yêu cầu chuyển từ phòng $maPhongCu sang phòng $maPhongMoi (#$maYC) không?\n\nSau khi hủy, bạn có thể tạo lại yêu cầu mới bất kỳ lúc nào.',
          style: const TextStyle(fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Giữ lại đơn',
              style: TextStyle(
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Xác nhận hủy',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final db = Supabase.instance.client;
        await db
            .from('yeu_cau_chuyen_phong')
            .update({'trang_thai_tien_do': 'Đã hủy'})
            .eq('ma_yeu_cau', maYC);

        if (!mounted) return;
        ThongBaoHelper.hienThongBao(
          context,
          tieuDe: 'Đã Hủy Yêu Cầu Thành Công',
          noiDung: 'Yêu cầu chuyển phòng #$maYC đã được hủy thành công.',
          type: ThongBaoType.thanhCong,
        );
        _fetchTransferRequests();
      } catch (e) {
        if (!mounted) return;
        ThongBaoHelper.hienThongBao(
          context,
          tieuDe: 'Lỗi Hủy Yêu Cầu',
          noiDung: userErrorMessage(e, fallback: 'Chưa thể hủy yêu cầu chuyển phòng. Vui lòng tải lại trạng thái và thử lại.'),
          type: ThongBaoType.thatBai,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopAppBar(),
            Expanded(
              child: _isLoading
                  ? const LoadingMeoMeo(
                      message: 'Đang tải lịch sử chuyển phòng...',
                      subMessage: 'Mèo con đang kiểm tra dữ liệu yêu cầu~ 🐾',
                    )
                  : RefreshIndicator(
                      onRefresh: _fetchTransferRequests,
                      color: _navyDark,
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(
                          parent: BouncingScrollPhysics(),
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildSubHeader(),
                            const SizedBox(height: 12),
                            _buildSearchBar(),
                            const SizedBox(height: 12),
                            _buildFilterTabs(),
                            const SizedBox(height: 14),
                            _buildSummaryBanner(),
                            const SizedBox(height: 16),
                            _buildRequestsList(),
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: null,
    );
  }

  /// Mở màn hình tìm kiếm & tạo yêu cầu đổi phòng mới
  void _moManHinhDoiPhong() {
    if (!_isDaiDien) {
      _thongBaoKhongCoQuyen(hanhDong: 'Chuyển phòng');
      return;
    }
    final curRoom =
        _activeRoomNumber ?? widget.currentRoomNumber ?? widget.hopDong?.maPhong ?? 'P105';
    final curPrice = widget.hopDong?.giaThueThaoThuan ?? 3400000;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoomTransferSearchScreen(
          currentRoomNumber: curRoom,
          currentPrice: curPrice,
          maHopDong: widget.maHopDong ?? widget.hopDong?.maHopDong,
          hopDong: widget.hopDong,
        ),
      ),
    ).then((_) => _fetchTransferRequests(isSilent: true));
  }

  // ─── 1. TOP APP BAR ───
  Widget _buildTopAppBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => Navigator.pop(context),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: _navyDark,
                size: 16,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Lịch Sử Chuyển Phòng',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: _navyDark,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  (_activeRoomNumber != null ||
                          widget.currentRoomNumber != null)
                      ? 'Cư dân phòng ${_activeRoomNumber ?? widget.currentRoomNumber} • Kiêu Giang House'
                      : 'Theo dõi tiến trình & biên bản nghiệm thu',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (_isDaiDien) ...[
            const SizedBox(width: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _moManHinhDoiPhong,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [_navyDark, _navyAccent],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: _navyDark.withValues(alpha: 0.25),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                      SizedBox(width: 3),
                      Text(
                        'Đổi phòng',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─── 2. SUB HEADER ───
  Widget _buildSubHeader() {
    return Row(
      children: [
        const Icon(Icons.info_outline_rounded, color: _navyBlue, size: 16),
        const SizedBox(width: 6),
        const Expanded(
          child: Text(
            'Quy trình: Gửi đơn → BQL kiểm tra → Khách ký nghiệm thu → Đổi phòng',
            style: TextStyle(
              fontSize: 11,
              color: Color(0xFF475569),
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // ─── 3. SEARCH BAR ───
  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (val) => setState(() => _searchQuery = val),
        style: const TextStyle(fontSize: 13, color: _textDark),
        decoration: InputDecoration(
          hintText: 'Tìm theo mã đơn (#YCCP), phòng cũ, phòng mới...',
          hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: Color(0xFF94A3B8),
            size: 18,
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 16),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
        ),
      ),
    );
  }

  // ─── 4. FILTER TABS ───
  Widget _buildFilterTabs() {
    final tabs = [
      'Tất cả (${_danhSachYccp.length})',
      'Đang xử lý ($_countInProgress)',
      'Đã duyệt ($_countCompleted)',
      'Từ chối/Hủy ($_countCancelled)',
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final isSelected = _selectedFilterIndex == index;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => setState(() => _selectedFilterIndex = index),
              borderRadius: BorderRadius.circular(20),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  gradient: isSelected
                      ? const LinearGradient(
                          colors: [_navyDark, _navyAccent],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  color: isSelected ? null : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected ? _navyDark : const Color(0xFFCBD5E1),
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: _navyDark.withValues(alpha: 0.25),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  tabs[index],
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                    color: isSelected ? Colors.white : const Color(0xFF334155),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  // ─── 5. SUMMARY BANNER ───
  Widget _buildSummaryBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F2042), Color(0xFF09638E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: _navyDark.withValues(alpha: 0.25),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.sync_alt_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Quy chế đổi phòng Kiêu Giang',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Tiền cọc cũ được bảo lưu 100% sang phòng mới. Giãn cách mỗi lần đổi phòng là 60 ngày.',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.85),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── 6. REQUESTS LIST ───
  Widget _buildRequestsList() {
    final list = _filteredList;

    if (list.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.find_in_page_outlined,
              size: 48,
              color: Color(0xFF94A3B8),
            ),
            const SizedBox(height: 12),
            const Text(
              'Không tìm thấy yêu cầu chuyển phòng nào',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Bạn chưa gửi đơn chuyển phòng nào hoặc không khớp từ khóa tìm kiếm.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
            ),
            if (_isDaiDien) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _moManHinhDoiPhong,
                icon: const Icon(Icons.add_home_rounded, size: 16),
                label: const Text('Tìm phòng mới để chuyển'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navyDark,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(children: list.map((r) => _buildTransferCard(r)).toList());
  }

  // ─── 7. CARD TỪNG ĐƠN CHUYỂN PHÒNG ───
  Widget _buildTransferCard(Map<String, dynamic> r) {
    final maYC = r['ma_yeu_cau']?.toString() ?? 'YCCP';
    final status = r['trang_thai_tien_do']?.toString() ?? 'Chờ duyệt';
    final isProcessing = status == 'Chờ duyệt' || status == 'Đang xử lý';

    final activeR =
        _activeRoomNumber ??
        widget.currentRoomNumber ??
        widget.hopDong?.maPhong ??
        '';
    final rawPhongCu = r['ma_phong_cu']?.toString() ?? '';
    final maPhongCu = (isProcessing && activeR.isNotEmpty)
        ? activeR
        : (rawPhongCu.isNotEmpty
              ? rawPhongCu
              : (activeR.isNotEmpty ? activeR : 'P203'));
    final maPhongMoi = r['ma_phong_moi']?.toString() ?? 'P.302';
    final ngayTao = r['ngay_tao']?.toString() ?? '';
    final thoiGianHen = r['thoi_gian_hen']?.toString() ?? '';
    final lyDo = r['ly_do_chuyen']?.toString() ?? 'Chuyển phòng theo nhu cầu';
    final ghiChu = r['ghi_chu_hu_hai']?.toString() ?? '';
    final lyDoTuChoi = r['ly_do_tu_choi']?.toString() ?? '';
    final tienPhatSinh =
        num.tryParse(r['tien_phat_sinh']?.toString() ?? '0') ?? 0;
    final dienNuocCu =
        num.tryParse(r['tien_dien_nuoc_cu']?.toString() ?? '0') ?? 0;
    final huHaiCu = num.tryParse(r['tien_hu_hai_cu']?.toString() ?? '0') ?? 0;

    // Phân loại trạng thái
    final isAwaitingInspection =
        status == 'Chờ khách xác nhận' || status == 'Đã kiểm tra';
    final isApproved = status == 'Đã duyệt' || status == 'Hoàn tất';
    final isRejected = status == 'Từ chối';
    final isCancelled = status == 'Đã hủy';
    final isAwaitingLandlord =
        status == 'Khách đã xác nhận' || status == 'Chờ chủ duyệt';

    Color statusColor;
    Color statusBg;
    IconData statusIcon;

    if (isApproved) {
      statusColor = const Color(0xFF16A34A);
      statusBg = const Color(0xFFDCFCE7);
      statusIcon = Icons.check_circle_rounded;
    } else if (isAwaitingInspection) {
      statusColor = const Color(0xFF0284C7);
      statusBg = const Color(0xFFE0F2FE);
      statusIcon = Icons.assignment_turned_in_rounded;
    } else if (isAwaitingLandlord) {
      statusColor = const Color(0xFF9333EA);
      statusBg = const Color(0xFFF3E8FF);
      statusIcon = Icons.hourglass_top_rounded;
    } else if (isRejected) {
      statusColor = const Color(0xFFDC2626);
      statusBg = const Color(0xFFFEE2E2);
      statusIcon = Icons.cancel_rounded;
    } else if (isCancelled) {
      statusColor = const Color(0xFF64748B);
      statusBg = const Color(0xFFF1F5F9);
      statusIcon = Icons.remove_circle_outline_rounded;
    } else {
      statusColor = const Color(0xFFD97706);
      statusBg = const Color(0xFFFEF3C7);
      statusIcon = Icons.pending_actions_rounded;
    }

    String ngayTaoFormatted = ngayTao;
    if (ngayTao.isNotEmpty) {
      try {
        final dt = DateTime.parse(ngayTao);
        ngayTaoFormatted =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      } catch (_) {}
    }

    String thoiGianHenFormatted = thoiGianHen;
    if (thoiGianHen.isNotEmpty) {
      try {
        final dt = DateTime.parse(thoiGianHen);
        thoiGianHenFormatted =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
      } catch (_) {}
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isAwaitingInspection
              ? const Color(0xFF0284C7)
              : (isApproved
                    ? const Color(0xFF86EFAC)
                    : const Color(0xFFE2E8F0)),
          width: isAwaitingInspection ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Mã đơn & Status Badge
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.confirmation_number_outlined,
                        size: 14,
                        color: _navyDark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '#$maYC',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: _navyDark,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 12, color: statusColor),
                    const SizedBox(width: 4),
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 2. Chuyển đổi trực quan: Phòng cũ -> Phòng mới
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                // Phòng cũ
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Phòng đang ở',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(
                            Icons.meeting_room_outlined,
                            size: 15,
                            color: Color(0xFF64748B),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              maPhongCu,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.bold,
                                color: _textDark,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Icon Mũi tên chuyển hướng
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _navyBlue.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: _navyBlue,
                    size: 18,
                  ),
                ),

                // Phòng mới
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Phòng chuyển đến',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: Text(
                              maPhongMoi,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: _navyBlue,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.hotel_rounded,
                            size: 16,
                            color: _navyBlue,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. Thông tin chi tiết: Thời gian & Chi phí phát sinh
          if (thoiGianHenFormatted.isNotEmpty)
            _buildDetailRow(
              Icons.event_available_rounded,
              'Ngày hẹn dọn:',
              thoiGianHenFormatted,
              valueColor: _navyDark,
              isBold: true,
            ),
          _buildDetailRow(
            Icons.access_time_rounded,
            'Thời gian gửi đơn:',
            ngayTaoFormatted,
          ),
          _buildDetailRow(Icons.comment_outlined, 'Lý do chuyển:', lyDo),

          if (tienPhatSinh != 0)
            _buildDetailRow(
              Icons.account_balance_wallet_outlined,
              'Chênh lệch cọc/phí:',
              FormatUtils.currency(tienPhatSinh),
              valueColor: tienPhatSinh > 0
                  ? const Color(0xFFD97706)
                  : const Color(0xFF16A34A),
              isBold: true,
            ),

          if (dienNuocCu > 0 || huHaiCu > 0)
            _buildDetailRow(
              Icons.handyman_outlined,
              'Điện nước & Khấu trừ:',
              FormatUtils.currency(dienNuocCu + huHaiCu),
              valueColor: const Color(0xFFDC2626),
              isBold: true,
            ),

          if (isRejected && lyDoTuChoi.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 15,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Lý do từ chối: $lyDoTuChoi',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF991B1B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (ghiChu.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Ghi chú BQL: $ghiChu',
              style: const TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: Color(0xFF64748B),
              ),
            ),
          ],

          const SizedBox(height: 12),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 10),

          // 4. Các nút hành động tương tác thông minh
          Row(
            children: [
              if (isAwaitingInspection) ...[
                // Banner nhắc nhở cần ký
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _moManHinhNghiemThu(r),
                    icon: const Icon(Icons.draw_rounded, size: 16),
                    label: const Text(
                      'Xem Biên Bản & Ký Xác Nhận',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      elevation: 2,
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ] else if (isProcessing) ...[
                if (_isDaiDien)
                  OutlinedButton.icon(
                    onPressed: () => _xacNhanHuyDon(r),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: Color(0xFFEF4444),
                    ),
                    label: const Text(
                      'Hủy yêu cầu',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFFEF4444),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: () => _moManHinhNghiemThu(r),
                  icon: const Icon(Icons.remove_red_eye_rounded, size: 14),
                  label: const Text(
                    'Xem tiến độ',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navyDark,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ] else if (isApproved) ...[
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: () {
                    final targetContract =
                        (r['ma_hop_dong_ht']?.toString() ?? '').isNotEmpty
                        ? r['ma_hop_dong_ht'].toString()
                        : (widget.maHopDong ?? widget.hopDong?.maHopDong ?? '');
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            ContractDetailScreen(maHopDong: targetContract),
                      ),
                    );
                  },
                  icon: const Icon(Icons.description_rounded, size: 14),
                  label: const Text(
                    'Xem Hợp Đồng & Phụ Lục Mới',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ] else ...[
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: () => _moManHinhNghiemThu(r),
                  icon: const Icon(Icons.info_outline_rounded, size: 14),
                  label: const Text(
                    'Chi tiết đơn',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _navyDark,
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(
    IconData icon,
    String label,
    String value, {
    Color? valueColor,
    bool isBold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 13.5, color: const Color(0xFF94A3B8)),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
                color: valueColor ?? _textDark,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
