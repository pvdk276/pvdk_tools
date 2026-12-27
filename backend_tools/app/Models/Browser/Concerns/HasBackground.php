<?php

namespace App\Models\Browser\Concerns;

/** Bản ghi có ảnh nền: cột `background` (ảnh chính) và `background_wide` (bản cho màn hình ngang). */
trait HasBackground
{
    /** Tệp ảnh đang dùng; null = chưa có. */
    public function backgroundPath(bool $wide = false): ?string
    {
        $name = $wide ? $this->background_wide : $this->background;

        return $name ? storage_path("app/private/browser-backgrounds/{$this->user_id}/{$name}.jpg") : null;
    }

    /** @return string[] */
    public function backgroundPaths(): array
    {
        return array_values(array_filter([$this->backgroundPath(), $this->backgroundPath(wide: true)]));
    }
}
