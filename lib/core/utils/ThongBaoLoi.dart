import 'dart:async';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Chỉ dùng cho thông báo nghiệp vụ do ứng dụng tự tạo, không bọc lỗi máy chủ.
class UserMessageException implements Exception {
  final String message;
  const UserMessageException(this.message);
}

String userErrorMessage(Object? error, {required String fallback}) {
  if (error is UserMessageException) return error.message;
  if (error is TimeoutException) {
    return 'Kết nối đang chậm. Vui lòng thử lại sau giây lát.';
  }
  if (error is http.ClientException) {
    return 'Chưa thể kết nối. Vui lòng kiểm tra mạng và thử lại.';
  }
  if (error is AuthException) {
    return 'Chưa thể xác thực tài khoản. Vui lòng đăng nhập lại.';
  }
  if (error is PostgrestException) {
    switch (error.code) {
      case '42501':
        return 'Bạn chưa được phép thực hiện thao tác này. Vui lòng liên hệ ban quản lý.';
      case '23505':
        return 'Thông tin này đã tồn tại. Vui lòng kiểm tra lại.';
      case '23503':
        return 'Thông tin liên quan đã thay đổi. Vui lòng tải lại và thử lại.';
      case 'PGRST301':
      case 'PGRST302':
      case 'PGRST303':
        return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    }
  }
  if (error is PlatformException &&
      const {
        'camera_access_denied',
        'photo_access_denied',
        'camera_access_restricted',
        'photo_access_restricted',
        'camera_access_denied_without_prompt',
      }.contains(error.code.toLowerCase())) {
    return 'Ứng dụng chưa được phép dùng máy ảnh hoặc thư viện ảnh. Vui lòng cấp quyền trong cài đặt thiết bị.';
  }
  return fallback;
}

const _publicApiMessages = <String>{
  "Bạn chỉ có thể mở cuộc trò chuyện của mình.",
  "Bạn cần đăng nhập bằng tài khoản quản trị đã đổi mật khẩu để tiếp tục.",
  "Bạn gửi tin quá nhanh. Vui lòng đợi một phút rồi thử lại.",
  "Bạn không có quyền tải ảnh cho phòng của cơ sở khác.",
  "Bạn không có quyền xóa ảnh của phòng thuộc cơ sở khác.",
  "Bạn đã thử quá nhiều lần. Vui lòng đợi 5 phút rồi thử lại.",
  "Chưa thể kết nối tin nhắn. Vui lòng thử lại sau.",
  "Chưa thể tải hoặc gửi tin nhắn lúc này. Vui lòng thử lại sau ít phút.",
  "Chưa thể tải hoặc gửi tin nhắn. Vui lòng thử lại sau ít phút.",
  "Chưa thể tải ảnh lên. Vui lòng kiểm tra kết nối mạng và thử lại.",
  "Chưa thể tải ảnh lên. Vui lòng thử lại sau ít phút. Nếu vẫn không được, hãy liên hệ người quản trị.",
  "Chưa thể xóa ảnh. Vui lòng thử lại sau ít phút.",
  "Chưa thể xử lý ảnh. Vui lòng thử lại sau ít phút.",
  "Chỉ nhận ảnh JPG, PNG, WEBP hoặc AVIF.",
  "Chức năng nhắn tin chưa được mở. Vui lòng quay lại sau.",
  "Chức năng quản lý ảnh chưa sẵn sàng. Vui lòng liên hệ người quản trị để được hỗ trợ.",
  "Chức năng tải ảnh chưa sẵn sàng. Vui lòng liên hệ người quản trị để được hỗ trợ.",
  "Cuộc trò chuyện không hợp lệ.",
  "Danh sách đã thay đổi. Vui lòng tải lại.",
  "Dữ liệu gửi lên không hợp lệ.",
  "Khách không còn tài khoản ứng dụng hợp lệ. Vui lòng tải lại danh sách khách.",
  "Không tìm thấy cuộc trò chuyện trong phạm vi quản lý của bạn.",
  "Không tìm thấy khách có tài khoản ứng dụng trong tòa được chọn. Vui lòng tải lại danh sách khách.",
  "Không tìm thấy tin nhắn cần đánh dấu đã đọc.",
  "Mật khẩu đã thay đổi. Vui lòng xác thực lại tin nhắn.",
  "Mốc danh sách không hợp lệ.",
  "Mốc tin nhắn không hợp lệ.",
  "Phiên nhắn tin đã hết hạn. Vui lòng xác thực lại tài khoản.",
  "Phiên đăng nhập đã hết hạn.",
  "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.",
  "Thiếu mã phòng để đặt tên ảnh.",
  "Tin nhắn chưa sẵn sàng. Vui lòng quay lại sau.",
  "Tin nhắn cần có nội dung, tối đa 2.000 ký tự và không chứa ký tự điều khiển.",
  "Tin nhắn gửi lên không hợp lệ.",
  "Tin nhắn quá dài. Vui lòng rút ngắn nội dung.",
  "Tài khoản chưa được phân công tòa nhà. Vui lòng liên hệ quản trị viên.",
  "Tài khoản hoặc mật khẩu chưa đúng. Vui lòng kiểm tra lại.",
  "Tài khoản không còn quyền sử dụng tin nhắn. Vui lòng đăng nhập lại hoặc liên hệ ban quản lý.",
  "Tòa nhà được chọn không hợp lệ.",
  "Từ khóa tìm kiếm quá dài.",
  "Vui lòng chọn khách thuê.",
  "Vui lòng chọn một tệp ảnh.",
  "Vui lòng chọn tòa nhà cần liên hệ.",
  "Vui lòng hoàn tất đăng nhập và đổi mật khẩu để sử dụng tin nhắn.",
  "Vui lòng nhập mật khẩu tài khoản của bạn.",
  "Vui lòng nhập đầy đủ thông tin.",
  "Vui lòng xác thực tài khoản để mở tin nhắn.",
  "Vui lòng đổi mật khẩu tài khoản trước khi sử dụng tin nhắn.",
  "Yêu cầu gửi lại không khớp nội dung ban đầu. Vui lòng tạo tin nhắn mới.",
  "Yêu cầu không hợp lệ. Vui lòng tải lại trang và thử lại.",
  "Yêu cầu tải tin nhắn không hợp lệ.",
  "Đường dẫn ảnh không thuộc phòng được chọn.",
  "Ảnh cũ không thuộc phòng được chọn.",
  "Ảnh vượt quá 5MB.",
};

String publicApiError(Object? value, {required String fallback}) =>
    value is String && _publicApiMessages.contains(value) ? value : fallback;
