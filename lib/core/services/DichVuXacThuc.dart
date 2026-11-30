import 'dart:convert';

import 'package:bcrypt/bcrypt.dart';
import 'package:flutter/foundation.dart';
import 'package:nhatro_kieugiang/data/models/MoHinhNguoiDung.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  static const String _keyCurrentUser = 'auth_current_user_json';
  static const String _keySavedUsername = 'saved_login_username';
  static const String _keyRememberMe = 'saved_remember_me';

  static final ValueNotifier<UserModel?> currentUserNotifier =
      ValueNotifier<UserModel?>(null);

  /// Kiểm tra mật khẩu (hỗ trợ cả chuẩn BCrypt $2a$, $2b$, $2y$ lẫn mật khẩu thường)
  static bool verifyPassword(
    String plainPassword,
    String storedHashOrPassword,
  ) {
    if (storedHashOrPassword.isEmpty) return false;

    // Nếu mật khẩu trong DB được mã hóa bằng BCrypt ($2a$, $2b$, $2y$)
    if (storedHashOrPassword.startsWith(r'$2a$') ||
        storedHashOrPassword.startsWith(r'$2b$') ||
        storedHashOrPassword.startsWith(r'$2y$')) {
      try {
        if (BCrypt.checkpw(plainPassword, storedHashOrPassword)) {
          return true;
        }
      } catch (e) {
        debugPrint('BCrypt checkpw error: $e');
      }

      // Chuẩn hóa tiền tố $2b$ / $2y$ sang $2a$ nếu thư viện yêu cầu format chuẩn
      try {
        final normalized = storedHashOrPassword.replaceFirst(
          RegExp(r'^\$2[by]\$'),
          r'$2a$',
        );
        if (BCrypt.checkpw(plainPassword, normalized)) {
          return true;
        }
      } catch (_) {}

      return false;
    }

    // Trường hợp tài khoản cũ lưu mật khẩu thường dạng plain-text
    return plainPassword == storedHashOrPassword;
  }

  /// Mã hóa mật khẩu thành chuỗi BCrypt (cost factor = 11 tương thích chuẩn hệ thống chủ trọ)
  static String hashPassword(String plainPassword) {
    try {
      final salt = BCrypt.gensalt(logRounds: 11);
      return BCrypt.hashpw(plainPassword, salt);
    } catch (e) {
      debugPrint('Lỗi BCrypt hashPassword: $e');
      return BCrypt.hashpw(plainPassword, BCrypt.gensalt());
    }
  }

  /// Khởi tạo AuthService, đọc session lưu trước đó (chỉ phục hồi khi có chọn Ghi nhớ đăng nhập)
  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rememberMe = prefs.getBool(_keyRememberMe) ?? false;
      if (!rememberMe) {
        // Nếu không tick 'Ghi nhớ đăng nhập', xóa session cũ để người dùng vào với tư cách Khách vãng lai
        await prefs.remove(_keyCurrentUser);
        currentUserNotifier.value = null;
        debugPrint(
          '>>> [AuthService.init] rememberMe = false -> Chế độ Khách vãng lai (Chưa đăng nhập)',
        );
        return;
      }
      final userJsonStr = prefs.getString(_keyCurrentUser);
      debugPrint(
        '>>> [AuthService.init] Đang đọc session từ SharedPreferences: $userJsonStr',
      );
      if (userJsonStr != null && userJsonStr.isNotEmpty) {
        final Map<String, dynamic> userMap = jsonDecode(userJsonStr);
        final localUser = UserModel.fromJson(userMap);

        // Kiểm tra trực tiếp trạng thái tài khoản từ Supabase để chống lọt tài khoản bị TamKhoa
        try {
          final res = await Supabase.instance.client
              .from('tai_khoan')
              .select()
              .eq('ma_tai_khoan', localUser.maTaiKhoan)
              .maybeSingle();
          if (res != null) {
            final latestUser = UserModel.fromJson(
              Map<String, dynamic>.from(res),
            );
            final dbStatus =
                (res['trang_thai']?.toString() ?? latestUser.trangThai).trim();
            final stLower = dbStatus.toLowerCase();
            final isLocked = stLower == 'khoa' ||
                stLower.contains('khoa') ||
                stLower.contains('khoá') ||
                stLower == 'inactive' ||
                stLower == 'tamkhoa' ||
                !latestUser.isActive;
            if (isLocked) {
              debugPrint(
                '>>> [AuthService.init] Tài khoản ${latestUser.maTaiKhoan} có trạng thái $dbStatus trên Supabase -> Tự động đăng xuất!',
              );
              await logout();
              return;
            }
            currentUserNotifier.value = latestUser.copyWith(matKhau: '');
            return;
          }
        } catch (eDb) {
          debugPrint('>>> [AuthService.init] Lỗi đồng bộ Supabase: $eDb');
        }

        if (!localUser.isActive) {
          await logout();
          return;
        }
        currentUserNotifier.value = localUser.copyWith(matKhau: '');
        debugPrint(
          '>>> [AuthService.init] Phục hồi phiên đăng nhập thành công: ${currentUserNotifier.value?.tenDangNhap} (Vai trò: ${currentUserNotifier.value?.vaiTro})',
        );
      } else {
        currentUserNotifier.value = null;
      }
    } catch (e) {
      debugPrint('Lỗi khởi tạo AuthService: $e');
      currentUserNotifier.value = null;
    }
  }

  /// Kiểm tra xem người dùng đã đăng nhập chưa
  static bool get isLoggedIn => currentUserNotifier.value != null;

  /// Lấy thông tin user hiện tại
  static UserModel? get currentUser => currentUserNotifier.value;

  /// Đăng nhập bằng tên đăng nhập / số điện thoại và mật khẩu
  static Future<({bool success, String? error, UserModel? user})> login({
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    try {
      final res = await Supabase.instance.client
          .from('tai_khoan')
          .select()
          .eq('ten_dang_nhap', username.trim())
          .maybeSingle();

      if (res == null) {
        return (
          success: false,
          error: 'Số điện thoại chưa được đăng ký trong hệ thống cư dân',
          user: null,
        );
      }

      // Xác thực mật khẩu với BCrypt / Plain text
      final dbPassword = res['mat_khau']?.toString() ?? '';
      if (!verifyPassword(password, dbPassword)) {
        return (
          success: false,
          error: 'Mật khẩu không chính xác. Vui lòng kiểm tra lại!',
          user: null,
        );
      }

      final user = UserModel.fromJson(Map<String, dynamic>.from(res));
      final dbStatus = (res['trang_thai']?.toString() ?? user.trangThai).trim();
      final stLower = dbStatus.toLowerCase();

      // RÀNG BUỘC: Chặn tuyệt đối trạng thái Khoa do Web Admin thiết lập
      if (stLower == 'khoa' ||
          stLower == 'đã khóa' ||
          stLower == 'da khoa' ||
          stLower == 'bikhoa' ||
          stLower == 'inactive' ||
          stLower == 'vohieuhoa' ||
          stLower.contains('khoa') ||
          stLower.contains('khoá')) {
        return (
          success: false,
          error: 'Tài khoản đã bị khóa bởi Ban Quản Lý. Vui lòng liên hệ BQL (0328.004.663) để được hỗ trợ!',
          user: null,
        );
      }
      if (stLower == 'tamkhoa') {
        return (
          success: false,
          error: 'Tài khoản đang bị tạm khóa. Vui lòng liên hệ BQL (0328.004.663) để được hỗ trợ!',
          user: null,
        );
      }
      if (!user.isActive) {
        return (
          success: false,
          error: 'Tài khoản hiện không hoạt động. Vui lòng liên hệ Ban Quản Lý!',
          user: null,
        );
      }

      // Tự động kiểm tra trễ hạn hóa đơn quá 15 ngày đối với cư dân
      if (user.vaiTro == 'CuDan') {
        final lockReason = await kiemTraVaTamKhoaNeuTreHan15Ngay(user.maTaiKhoan);
        if (lockReason != null) {
          return (
            success: false,
            error: lockReason,
            user: null,
          );
        }
      }

      // BẢO MẬT: Xóa bỏ mật khẩu/hash khỏi UserModel trước khi đưa vào State RAM và lưu phiên
      final safeUser = user.copyWith(matKhau: '');

      // Lưu phiên đăng nhập nếu được chọn ghi nhớ
      final prefs = await SharedPreferences.getInstance();
      if (rememberMe) {
        await prefs.setString(_keyCurrentUser, jsonEncode(safeUser.toJson()));
        await prefs.setString(_keySavedUsername, username.trim());
        await prefs.setBool(_keyRememberMe, true);
      } else {
        await prefs.remove(_keyCurrentUser);
        await prefs.remove(_keySavedUsername);
        await prefs.setBool(_keyRememberMe, false);
      }

      // Cập nhật State toàn cục trong RAM cho phiên hiện tại (không lưu mật khẩu/hash)
      currentUserNotifier.value = safeUser;

      return (success: true, error: null, user: safeUser);
    } catch (e) {
      debugPrint('Lỗi AuthService.login: $e');
      return (
        success: false,
        error: 'Lỗi kết nối cơ sở dữ liệu. Vui lòng thử lại!',
        user: null,
      );
    }
  }

  /// Đăng nhập bằng mã OTP (Zalo OTP hoặc SMS OTP)
  static Future<({bool success, String? error, UserModel? user})>
  loginWithPhoneOtp({required String phone, required String otpType}) async {
    try {
      final cleanPhone = phone.trim();
      final res = await Supabase.instance.client
          .from('tai_khoan')
          .select()
          .eq('ten_dang_nhap', cleanPhone)
          .maybeSingle();

      UserModel user;
      if (res != null) {
        user = UserModel.fromJson(Map<String, dynamic>.from(res));
        final dbStatus = (res['trang_thai']?.toString() ?? user.trangThai).trim();
        final stLower = dbStatus.toLowerCase();
        if (stLower == 'khoa' ||
            stLower == 'đã khóa' ||
            stLower == 'da khoa' ||
            stLower == 'bikhoa' ||
            stLower == 'inactive' ||
            stLower == 'vohieuhoa' ||
            stLower.contains('khoa') ||
            stLower.contains('khoá')) {
          return (
            success: false,
            error: 'Tài khoản đã bị khóa bởi Ban Quản Lý. Vui lòng liên hệ BQL (0328.004.663) để được hỗ trợ!',
            user: null,
          );
        }
        if (stLower == 'tamkhoa') {
          return (
            success: false,
            error: 'Tài khoản đang bị tạm khóa. Vui lòng liên hệ BQL (0328.004.663) để được hỗ trợ!',
            user: null,
          );
        }
        if (!user.isActive) {
          return (
            success: false,
            error: 'Tài khoản hiện không hoạt động. Vui lòng liên hệ Ban Quản Lý!',
            user: null,
          );
        }

        // Tự động kiểm tra trễ hạn hóa đơn quá 15 ngày đối với cư dân
        if (user.vaiTro == 'CuDan') {
          final lockReason = await kiemTraVaTamKhoaNeuTreHan15Ngay(user.maTaiKhoan);
          if (lockReason != null) {
            return (
              success: false,
              error: lockReason,
              user: null,
            );
          }
        }
      } else {
        // Tạo tài khoản mới cho số điện thoại nếu chưa có
        final newAccountCode =
            'TK_${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
        final newUserData = {
          'ma_tai_khoan': newAccountCode,
          'ten_dang_nhap': cleanPhone,
          'mat_khau': 'otp_verified',
          'vai_tro': 'KhachThue',
          'co_so_van_hanh': 'Kiêu Giang House',
          'trang_thai': 'HoatDong',
          'ngay_tao': DateTime.now().toIso8601String(),
        };

        try {
          await Supabase.instance.client.from('tai_khoan').insert(newUserData);
          user = UserModel.fromJson(newUserData);
        } catch (e) {
          debugPrint(
            'Tạo tài khoản Supabase thất bại, sử dụng phiên local: $e',
          );
          user = UserModel(
            maTaiKhoan: newAccountCode,
            tenDangNhap: cleanPhone,
            matKhau: 'otp_verified',
            vaiTro: 'KhachThue',
            coSoVanHanh: 'Kiêu Giang House',
            trangThai: 'HoatDong',
          );
        }
      }

      // BẢO MẬT: Xóa bỏ thông tin mật khẩu/token xác thực trước khi lưu session
      final safeUser = user.copyWith(matKhau: '');

      // Lưu phiên đăng nhập
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyCurrentUser, jsonEncode(safeUser.toJson()));
      await prefs.setString(_keySavedUsername, cleanPhone);

      // Cập nhật State toàn cục
      currentUserNotifier.value = safeUser;

      return (success: true, error: null, user: safeUser);
    } catch (e) {
      debugPrint('Lỗi loginWithPhoneOtp: $e');
      return (
        success: false,
        error: 'Lỗi xác thực OTP. Vui lòng thử lại!',
        user: null,
      );
    }
  }

  /// Đăng xuất tài khoản
  static Future<void> logout() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyCurrentUser);
      await prefs.remove(_keySavedUsername);
      await prefs.setBool(_keyRememberMe, false);
      currentUserNotifier.value = null;
      debugPrint(
        '>>> [AuthService.logout] Đã đăng xuất và xóa toàn bộ session lưu',
      );
    } catch (e) {
      debugPrint('Lỗi khi đăng xuất: $e');
      currentUserNotifier.value = null;
    }
  }

  /// Lấy tên đăng nhập đã lưu
  static Future<String?> getSavedUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keySavedUsername);
  }

  /// Lấy trạng thái ghi nhớ
  static Future<bool> getRememberMe() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyRememberMe) ?? false;
  }

  /// Cập nhật user hiện tại và lưu vào SharedPreferences
  static Future<void> updateCurrentUser(UserModel updatedUser) async {
    try {
      final safeUser = updatedUser.copyWith(matKhau: '');
      currentUserNotifier.value = safeUser;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyCurrentUser, jsonEncode(safeUser.toJson()));
    } catch (e) {
      debugPrint('Lỗi updateCurrentUser: $e');
    }
  }

  /// Tự động quét kiểm tra nếu tài khoản cư dân có hóa đơn trễ hạn quá 15 ngày thì chuyển sang 'TamKhoa'
  static Future<String?> kiemTraVaTamKhoaNeuTreHan15Ngay(
    String maTaiKhoan,
  ) async {
    if (maTaiKhoan.isEmpty) return null;
    try {
      final db = Supabase.instance.client;

      // 1. Tìm thông tin khách thuê
      final ktRow = await db
          .from('khach_thue')
          .select('ma_khach')
          .eq('ma_tai_khoan', maTaiKhoan)
          .maybeSingle();
      if (ktRow == null) return null;
      final maKhach = ktRow['ma_khach']?.toString() ?? '';
      if (maKhach.isEmpty) return null;

      // 2. Tìm danh sách hợp đồng liên quan
      final chiTietList = await db
          .from('chi_tiet_hop_dong_khach_thue')
          .select('ma_hop_dong')
          .eq('ma_khach', maKhach);
      final List<String> maHopDongs = (chiTietList as List)
          .map((e) => e['ma_hop_dong']?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();

      final hdDaiDien = await db
          .from('hop_dong')
          .select('ma_hop_dong')
          .eq('ma_khach_dai_dien', maKhach);
      for (final r in (hdDaiDien as List)) {
        final id = r['ma_hop_dong']?.toString() ?? '';
        if (id.isNotEmpty && !maHopDongs.contains(id)) {
          maHopDongs.add(id);
        }
      }
      if (maHopDongs.isEmpty) return null;

      // 3. Quét các hóa đơn chưa thanh toán
      final hoaDonRows = await db
          .from('hoa_don')
          .select()
          .inFilter('ma_hop_dong', maHopDongs)
          .neq('trang_thai', 'Đã thanh toán')
          .neq('trang_thai', 'Chờ gửi');

      final now = DateTime.now();
      for (final row in (hoaDonRows as List)) {
        final tongTien = (row['tong_tien'] as num?)?.toDouble() ?? 0.0;
        final hanDongTienStr = row['han_dong_tien']?.toString() ?? '';
        final maHoaDon = row['ma_hoa_don']?.toString() ?? '';
        if (tongTien > 0 && hanDongTienStr.isNotEmpty) {
          try {
            final hanDong = DateTime.parse(hanDongTienStr);
            final diffDays = DateTime(now.year, now.month, now.day)
                .difference(DateTime(hanDong.year, hanDong.month, hanDong.day))
                .inDays;
            if (diffDays >= 15) {
              // 4. Thu thập toàn bộ tài khoản trong phòng (Thành viên đại diện + Thành viên ở cùng)
              final allKhachIds = <String>{};
              final hdRows = await db
                  .from('hop_dong')
                  .select('ma_khach_dai_dien')
                  .inFilter('ma_hop_dong', maHopDongs);
              for (final h in (hdRows as List)) {
                final k = h['ma_khach_dai_dien']?.toString();
                if (k != null && k.isNotEmpty) allKhachIds.add(k);
              }

              final ctRows = await db
                  .from('chi_tiet_hop_dong_khach_thue')
                  .select('ma_khach')
                  .inFilter('ma_hop_dong', maHopDongs);
              for (final c in (ctRows as List)) {
                final k = c['ma_khach']?.toString();
                if (k != null && k.isNotEmpty) allKhachIds.add(k);
              }

              final allAccountIds = <String>{maTaiKhoan};
              if (allKhachIds.isNotEmpty) {
                final ktAccounts = await db
                    .from('khach_thue')
                    .select('ma_tai_khoan')
                    .inFilter('ma_khach', allKhachIds.toList());
                for (final a in (ktAccounts as List)) {
                  final tk = a['ma_tai_khoan']?.toString();
                  if (tk != null && tk.isNotEmpty) allAccountIds.add(tk);
                }
              }

              // Tự động chuyển TẤT CẢ tài khoản phòng (đại diện & ở cùng) sang TamKhoa trên Supabase
              await db
                  .from('tai_khoan')
                  .update({'trang_thai': 'TamKhoa'})
                  .inFilter('ma_tai_khoan', allAccountIds.toList());

              debugPrint(
                '[AUTO_LOCK] Đã tự động TẠM KHÓA ${allAccountIds.length} tài khoản phòng (đại diện & ở cùng) $allAccountIds do hóa đơn $maHoaDon trễ hạn $diffDays ngày',
              );

              return 'Tài khoản đã bị TẠM KHÓA do hóa đơn phòng $maHoaDon đã quá hạn $diffDays ngày (quá 15 ngày theo quy định hợp đồng). Toàn bộ thành viên phòng tạm thời bị ngắt quyền truy cập. Vui lòng liên hệ BQL (0328.004.663) để được hỗ trợ!';
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[AUTO_LOCK] Lỗi kiểm tra trễ hạn 15 ngày: $e');
    }
    return null;
  }
}
