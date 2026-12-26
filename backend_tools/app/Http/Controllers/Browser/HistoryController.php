<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** Lịch sử truy cập của TV (TV không lưu trên máy). Lịch sử điện thoại không gửi lên đây. */
class HistoryController extends Controller
{
    private const KEEP = 100;

    public function index(Request $request)
    {
        return ['history' => $this->rows($request)->limit(30)->get()->map(fn ($h) => [
            'url' => $h->url, 'title' => $h->title, 'at' => strtotime($h->visited_at) * 1000,
        ])];
    }

    public function store(Request $request)
    {
        $data = $request->validate(['url' => 'required|string|max:2048|url:http,https', 'title' => 'nullable|string|max:255']);
        DB::table('browser_history')->updateOrInsert(
            ['user_id' => $request->user()->id, 'url_hash' => hash('sha256', $data['url'])],
            ['url' => $data['url'], 'title' => $data['title'] ?? '', 'visited_at' => now()],
        );
        $last = $this->rows($request)->offset(self::KEEP)->value('id');
        if ($last) {
            $keep = $this->rows($request)->limit(self::KEEP)->pluck('id');
            DB::table('browser_history')->where('user_id', $request->user()->id)->whereNotIn('id', $keep)->delete();
        }

        return response()->noContent();
    }

    public function destroy(Request $request)
    {
        DB::table('browser_history')->where('user_id', $request->user()->id)->delete();

        return response()->noContent();
    }

    private function rows(Request $request)
    {
        return DB::table('browser_history')->where('user_id', $request->user()->id)->orderByDesc('visited_at')->orderByDesc('id');
    }
}
