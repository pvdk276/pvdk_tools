import 'package:flutter/widgets.dart';

/// Khóa Navigator gốc: dùng cho phần nằm ngoài Navigator (thanh thông tin đường)
/// và cho việc tự mở / đóng Chế độ lái xe khi kết nối Android Auto.
final navigatorKey = GlobalKey<NavigatorState>();
