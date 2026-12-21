<?php

namespace App\Models\Vietlott;

use Illuminate\Database\Eloquent\Model;

/** Giá trị Jackpot của một kỳ quay (từ trang kết quả vietlott.vn). */
class VietlottJackpot extends Model
{
    protected $table = 'vietlott_jackpots';

    protected $guarded = ['id'];

    protected function casts(): array
    {
        return [
            'draw_id' => 'integer',
            'draw_date' => 'date',
            'jackpot' => 'integer',
            'jackpot2' => 'integer',
            'winners' => 'integer',
            'winners2' => 'integer',
        ];
    }

    public function toApi(): array
    {
        return [
            'draw_id' => $this->draw_id,
            'date' => $this->draw_date->toDateString(),
            'jackpot' => $this->jackpot,
            'jackpot2' => $this->jackpot2,
            'winners' => $this->winners,
            'winners2' => $this->winners2,
        ];
    }
}
