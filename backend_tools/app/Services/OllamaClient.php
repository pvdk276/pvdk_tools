<?php

namespace App\Services;

use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/** Gọi Ollama /api/chat theo cấu hình services.ollama (dùng chung cho các tool ngoài finance). */
class OllamaClient
{
    /** @param array|string|null $format JSON schema để ép model trả JSON đúng dạng. */
    public function chat(array $messages, array|string|null $format = null, float $temperature = 0.3): string
    {
        $cfg = config('services.ollama');
        $body = [
            'model' => $cfg['model'],
            'messages' => $messages,
            'stream' => false,
            'keep_alive' => $cfg['keep_alive'],
            'options' => array_filter([
                'temperature' => $temperature,
                'num_ctx' => $cfg['num_ctx'] ?? null,
                'num_predict' => $cfg['num_predict'] ?? null,
            ], fn ($v) => $v !== null && $v !== 0),
        ];
        if ($format !== null) {
            $body['format'] = $format;
        }
        if ($cfg['think'] !== null && $cfg['think'] !== '') {
            $body['think'] = filter_var($cfg['think'], FILTER_VALIDATE_BOOLEAN);
        }

        try {
            $res = Http::timeout($cfg['timeout'])->post(rtrim($cfg['url'], '/').'/api/chat', $body);
        } catch (ConnectionException $e) {
            Log::warning('Ollama không kết nối được', ['error' => $e->getMessage()]);
            Cache::put('ollama_online', false, 60);
            abort(503, 'Trợ lý AI đang không khả dụng.');
        }
        if (! $res->successful()) {
            Log::warning('Ollama lỗi', ['status' => $res->status(), 'body' => mb_substr($res->body(), 0, 500)]);
            abort(502, 'Trợ lý AI trả lỗi: '.($res->json('error') ?? $res->status()));
        }

        return (string) $res->json('message.content', '');
    }

    /** Ollama còn chạy không (nhớ 60 giây, dùng chung khóa cache với finance). */
    public function online(): bool
    {
        return Cache::remember('ollama_online', 60, function () {
            try {
                return Http::timeout(3)->connectTimeout(2)
                    ->get(rtrim(config('services.ollama.url'), '/').'/api/tags')->successful();
            } catch (ConnectionException) {
                return false;
            }
        });
    }
}
