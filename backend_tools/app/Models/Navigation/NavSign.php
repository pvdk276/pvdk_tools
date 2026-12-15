<?php

namespace App\Models\Navigation;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\SoftDeletes;

/** Biển báo người dùng tự thêm / sửa / ẩn tại một đoạn đường (lib/core/custom_signs.dart). */
class NavSign extends Model
{
    use SoftDeletes;

    protected $table = 'navigation_signs';

    protected $dateFormat = 'Y-m-d H:i:s.v';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return [
            'lat' => 'float',
            'lng' => 'float',
            'heading' => 'float',
            'radius' => 'integer',
            'signed_at' => 'datetime',
            'client_updated_at' => 'datetime',
        ];
    }

    /** Dạng app dùng (CustomSign.fromJson). */
    public function toSync(): array
    {
        return [
            'uid' => $this->uid,
            'code' => $this->code,
            'value' => $this->value,
            'action' => $this->action,
            'lat' => $this->lat,
            'lng' => $this->lng,
            'heading' => $this->heading,
            'street' => $this->street,
            'scope' => $this->scope,
            'radius' => $this->radius,
            'hours' => $this->hours,
            'created_at' => ($this->signed_at ?? $this->created_at)?->toIso8601ZuluString(),
            'updated_at' => $this->client_updated_at->toIso8601ZuluString('millisecond'),
            'deleted' => $this->trashed(),
        ];
    }
}
