<?php

namespace App\Services\Browser;

use App\Models\Browser\BrowserMessage;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use RuntimeException;

/** Báo tin nhắn: Pusher cho máy đang mở app, Firebase (FCM) cho điện thoại đang tắt app. */
class ChatNotifier
{
    /**
     * Sự kiện `chat` trên kênh riêng của từng tài khoản. Chỉ gửi mã tin, app tự lấy nội dung từ máy chủ này:
     * Pusher không thấy tin nhắn.
     */
    public function realtime(array $userIds, array $data): void
    {
        $c = config('services.pusher');
        if (blank($c['app_id']) || blank($c['key']) || blank($c['secret'])) {
            return;
        }
        $channels = array_map(fn ($id) => "presence-browser-share.$id", array_values(array_unique($userIds)));
        foreach (array_chunk($channels, 100) as $chunk) {
            $body = json_encode(['name' => 'chat', 'channels' => $chunk, 'data' => json_encode($data)]);
            $path = "/apps/{$c['app_id']}/events";
            $query = http_build_query([
                'auth_key' => $c['key'], 'auth_timestamp' => time(), 'auth_version' => '1.0', 'body_md5' => md5($body),
            ]);
            $sign = hash_hmac('sha256', "POST\n$path\n$query", $c['secret']);
            $base = $c['host'] ? "{$c['scheme']}://{$c['host']}:{$c['port']}" : "https://api-{$c['cluster']}.pusher.com";
            rescue(fn () => Http::timeout(8)->withBody($body, 'application/json')
                ->post("$base$path?$query&auth_signature=$sign")->throw());
        }
    }

    public function push(BrowserMessage $m, array $userIds): void
    {
        $file = config('services.firebase.credentials');
        if (blank($file) || $userIds === []) {
            return;
        }
        $tokens = DB::table('browser_push_tokens')->whereIn('user_id', $userIds)->get();
        if ($tokens->isEmpty()) {
            return;
        }
        rescue(function () use ($m, $file, $tokens) {
            $account = json_decode((string) @file_get_contents($file), true);
            throw_unless(isset($account['private_key'], $account['client_email'], $account['project_id']), RuntimeException::class, 'FIREBASE_CREDENTIALS không đọc được.');
            $access = $this->accessToken($account);
            $title = $m->user->name.($m->family_id ? ' · '.DB::table('families')->where('id', $m->family_id)->value('name') : '');
            foreach ($tokens as $t) {
                $thread = $m->threadFor((int) $t->user_id);
                $res = Http::timeout(8)->withToken($access)
                    ->post("https://fcm.googleapis.com/v1/projects/{$account['project_id']}/messages:send", ['message' => [
                        'token' => $t->token,
                        'notification' => ['title' => $title, 'body' => mb_strimwidth($m->summary(), 0, 180, '…')],
                        'data' => ['thread' => $thread],
                        'android' => ['priority' => 'HIGH', 'notification' => ['channel_id' => 'chat', 'tag' => $thread]],
                        'apns' => ['payload' => ['aps' => ['sound' => 'default', 'thread-id' => $thread]]],
                    ]]);
                if ($res->status() === 404) {
                    // Đã gỡ app hoặc mã hết hạn.
                    DB::table('browser_push_tokens')->where('id', $t->id)->delete();
                } elseif ($res->failed()) {
                    Log::warning('FCM: '.$res->status().' '.$res->json('error.status'));
                }
            }
        });
    }

    /** Đổi khóa tài khoản dịch vụ lấy access token của Google (dùng 1 giờ). */
    private function accessToken(array $account): string
    {
        return Cache::remember('browser:fcm:'.md5($account['client_email'].$account['private_key']), 3000, function () use ($account) {
            $b64 = fn (string $s) => rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
            $now = time();
            $jwt = $b64(json_encode(['alg' => 'RS256', 'typ' => 'JWT'])).'.'.$b64(json_encode([
                'iss' => $account['client_email'], 'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
                'aud' => 'https://oauth2.googleapis.com/token', 'iat' => $now, 'exp' => $now + 3600,
            ]));
            throw_unless(openssl_sign($jwt, $sig, $account['private_key'], OPENSSL_ALGO_SHA256), RuntimeException::class, 'Khóa Firebase không hợp lệ.');

            return Http::asForm()->timeout(8)->post('https://oauth2.googleapis.com/token', [
                'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion' => $jwt.'.'.$b64($sig),
            ])->throw()->json('access_token');
        });
    }
}
