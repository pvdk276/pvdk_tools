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

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

];
