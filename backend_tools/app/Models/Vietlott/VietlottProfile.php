<?php

namespace App\Models\Vietlott;

use App\Services\Vietlott\LunarCalendar;
use Illuminate\Database\Eloquent\Model;

class VietlottProfile extends Model
{
    protected $table = 'vietlott_profiles';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return [
            'birth_date' => 'date',
            'fortune_custom' => 'boolean',
            'fortune_at' => 'datetime',
            'schedule' => 'array',
            'schedule_at' => 'datetime',
        ];
    }

    /** Giờ sinh dạng HH:MM (cột time trả về HH:MM:SS). */
    public function birthTime(): ?string
    {
        return $this->birth_time ? substr((string) $this->birth_time, 0, 5) : null;
    }

    public function toApi(): array
    {
        return [
            'birth_date' => $this->birth_date->toDateString(),
            'birth_time' => $this->birthTime(),
            'birth_hour_chi' => $this->birthTime() ? LunarCalendar::hourChi((int) substr($this->birthTime(), 0, 2)) : null,
            'gender' => $this->gender,
            'can_chi' => LunarCalendar::yearCanChi(
                LunarCalendar::solarToLunar((int) $this->birth_date->year, (int) $this->birth_date->month, (int) $this->birth_date->day)[2],
            ),
            'fortune_text' => $this->fortune_text,
            'fortune_custom' => $this->fortune_custom,
            'fortune_at' => $this->fortune_at?->toIso8601String(),
            'schedule_text' => $this->schedule_text,
            'schedule' => $this->schedule ?? [],
            'schedule_at' => $this->schedule_at?->toIso8601String(),
        ];
    }
}
