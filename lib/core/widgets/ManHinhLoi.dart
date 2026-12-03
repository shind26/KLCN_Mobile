import 'package:flutter/material.dart';

// Flutter vẫn ghi chi tiết lỗi trong log; giao diện chỉ hiển thị hướng dẫn an toàn.
Widget buildUserErrorWidget(
  FlutterErrorDetails details,
) => const Directionality(
  textDirection: TextDirection.ltr,
  child: ColoredBox(
    color: Color(0xFFF8FAFC),
    child: Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Chưa thể hiển thị nội dung này. Vui lòng quay lại hoặc mở lại ứng dụng.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF0F172A), fontSize: 16, height: 1.5),
        ),
      ),
    ),
  ),
);
