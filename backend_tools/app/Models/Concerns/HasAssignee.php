<?php

namespace App\Models\Concerns;

use App\Models\Finance\FamilyMember;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Validation\ValidationException;

/**
 * Thành viên phụ trách bản ghi (assignee_id). Không truyền khi tạo → người tạo; null = của chung.
 */
trait HasAssignee
{
    public static function bootHasAssignee(): void
    {
        static::creating(function ($model) {
            if (! array_key_exists('assignee_id', $model->getAttributes())) {
                $model->assignee_id = $model->user_id ?? auth()->id();
            }
        });
    }

    public function initializeHasAssignee(): void
    {
        $this->mergeCasts(['assignee_id' => 'integer']);
    }

    public function scopeAssignedTo(Builder $q, int $userId): Builder
    {
        return $q->where('assignee_id', $userId);
    }

    /** Kiểm tra thành viên thuộc gia đình; rỗng → null (của chung). */
    public static function validAssignee(int $familyId, $id): ?int
    {
        if (empty($id)) {
            return null;
        }
        if (! FamilyMember::where('family_id', $familyId)->where('member_id', $id)->exists()) {
            throw ValidationException::withMessages(['assignee_id' => 'Thành viên không thuộc gia đình.']);
        }

        return (int) $id;
    }
}
