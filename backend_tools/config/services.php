<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Mailgun, Postmark, AWS and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    // Trợ lý AI (Ollama chạy cùng máy chủ hoặc máy trong mạng).
    'ollama' => [
        'url' => env('OLLAMA_URL', 'http://127.0.0.1:11434'),
        'model' => env('OLLAMA_MODEL', 'gemma4:e4b'),
        // Model đọc ảnh hóa đơn (phải hỗ trợ vision).
        'vision_model' => env('OLLAMA_VISION_MODEL', env('OLLAMA_MODEL', 'gemma4:e4b')),
        'timeout' => (int) env('OLLAMA_TIMEOUT', 120),
        // false = tắt chế độ suy nghĩ (trả lời nhanh); để trống nếu model không hỗ trợ "think".
        'think' => env('OLLAMA_THINK', false),
        'keep_alive' => env('OLLAMA_KEEP_ALIVE', '30m'),
        // Cửa sổ ngữ cảnh (token). Mặc định của Ollama chỉ 4096: prompt chat (số liệu + danh mục + lịch sử)
        // chiếm gần hết nên câu trả lời bị cắt giữa chừng. Tăng thì tốn thêm RAM/VRAM.
        'num_ctx' => (int) env('OLLAMA_NUM_CTX', 16384),
        // Số token tối đa của một câu trả lời (chặn trả lời lan man / lặp vô hạn).
        'num_predict' => (int) env('OLLAMA_NUM_PREDICT', 2048),
    ],

    // Bản đồ Việt Nam (app_navigation): khóa "services" chỉ dùng phía máy chủ, không đưa vào app.
    'vietmap' => [
        // Nhiều khóa: khóa 1 hết quota / bị từ chối thì tự chuyển sang khóa 2 (VietmapService::keys).
        // quota: hạn mức lượt gọi MỖI THÁNG của khóa (cột Max Txn/Month trên console Vietmap, hoặc quota gói)
        // để app hiện "còn lại tháng này"; 0 = không rõ.
        'accounts' => array_values(array_filter([
            ['name' => 'Khóa 1', 'key' => env('VIETMAP_API_KEY'), 'quota' => (int) env('VIETMAP_QUOTA', 0)],
            ['name' => 'Khóa 2', 'key' => env('VIETMAP_API_KEY_2'), 'quota' => (int) env('VIETMAP_QUOTA_2', 0)],
        ], fn ($a) => ! empty($a['key']))),
        'url' => env('VIETMAP_URL', 'https://maps.vietmap.vn/api'),
        'timeout' => (int) env('VIETMAP_TIMEOUT', 15),
    ],

    // OpenStreetMap Overpass: tên đường, tốc độ tối đa / tối thiểu, quy định dừng đỗ (Vietmap API không có).
    // Máy chủ công cộng có giới hạn: lượng dùng lớn nên tự dựng Overpass riêng.
    'overpass' => [
        // Nhiều máy chủ cách nhau dấu phẩy: lỗi / quá tải thì thử máy tiếp theo (RoadInfoService::overpass).
        'url' => env('OVERPASS_URL', 'https://overpass-api.de/api/interpreter,https://maps.mail.ru/osm/tools/overpass/api/interpreter,https://overpass.private.coffee/api/interpreter'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

    // Pusher (hoặc máy chủ tương thích như Laravel Reverb): app_browser điều khiển TV bằng điện thoại.
    // Phải bật "Enable client events" trong App Settings của Pusher.
    'pusher' => [
        // Cần cho tin nhắn (máy chủ tự gửi sự kiện); điều khiển TV thì không.
        'app_id' => env('PUSHER_APP_ID'),
        'key' => env('PUSHER_APP_KEY'),
        'secret' => env('PUSHER_APP_SECRET'),
        'cluster' => env('PUSHER_APP_CLUSTER', 'ap1'),
        'host' => env('PUSHER_HOST'),
        'port' => env('PUSHER_PORT', 443),
        'scheme' => env('PUSHER_SCHEME', 'https'),
    ],

    // Thông báo tin nhắn khi điện thoại đã tắt app (app_browser): đường dẫn tệp JSON "tài khoản dịch vụ" tải từ
    // Firebase → Project settings → Service accounts. Bỏ trống = chỉ báo khi app đang mở.
    'firebase' => ['credentials' => env('FIREBASE_CREDENTIALS')],

    // Gửi tệp P2P (app_browser). STUN giúp hai máy khác mạng tìm được nhau; TURN (tùy chọn, tự dựng coturn)
    // chuyển tiếp khi nhà mạng chặn kết nối trực tiếp.
    'webrtc' => [
        'stun' => env('STUN_URL', 'stun:stun.l.google.com:19302'),
        'turn' => [
            'url' => env('TURN_URL'),
            'username' => env('TURN_USERNAME'),
            'password' => env('TURN_PASSWORD'),
        ],
    ],

];
