import 'package:intl/intl.dart';

/// Giá đã thỏa thuận của một hợp đồng, không lấy lại giá từ danh mục dịch vụ.
class GiaDienNuocHopDong {
  final double? donGiaDien;
  final double? donGiaNuoc;

  const GiaDienNuocHopDong({this.donGiaDien, this.donGiaNuoc});

  factory GiaDienNuocHopDong.fromJson(Map<String, dynamic> json) {
    return GiaDienNuocHopDong(
      donGiaDien: _giaHopLe(json['don_gia_dien']),
      donGiaNuoc: _giaHopLe(json['don_gia_nuoc']),
    );
  }

  static double? _giaHopLe(dynamic raw) {
    if (raw is! num && raw is! String) return null;
    final value = double.tryParse(raw.toString());
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  bool get daXacNhan => donGiaDien != null && donGiaNuoc != null;

  static String hienGia(double? value) => value == null
      ? 'Chưa xác nhận'
      : '${NumberFormat('#,##0.##', 'vi_VN').format(value)} đ';

  String get giaDien => hienGia(donGiaDien);
  String get giaNuoc => hienGia(donGiaNuoc);
}
