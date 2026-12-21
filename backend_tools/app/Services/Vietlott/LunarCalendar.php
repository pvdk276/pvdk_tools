<?php

namespace App\Services\Vietlott;

use Carbon\CarbonInterface;

/**
 * Can chi theo lịch Việt: năm, ngày (qua số ngày Julius), giờ, và mệnh nạp âm.
 * Tính đúng, để AI không phải tự đoán (dễ bịa sai).
 */
class LunarCalendar
{
    public const CAN = ['Giáp', 'Ất', 'Bính', 'Đinh', 'Mậu', 'Kỷ', 'Canh', 'Tân', 'Nhâm', 'Quý'];

    public const CHI = ['Tý', 'Sửu', 'Dần', 'Mão', 'Thìn', 'Tỵ', 'Ngọ', 'Mùi', 'Thân', 'Dậu', 'Tuất', 'Hợi'];

    /** Mệnh nạp âm cho từng cặp năm trong vòng 60 năm, bắt đầu từ Giáp Tý. */
    private const NAP_AM = [
        'Hải Trung Kim', 'Lư Trung Hỏa', 'Đại Lâm Mộc', 'Lộ Bàng Thổ', 'Kiếm Phong Kim',
        'Sơn Đầu Hỏa', 'Giản Hạ Thủy', 'Thành Đầu Thổ', 'Bạch Lạp Kim', 'Dương Liễu Mộc',
        'Tuyền Trung Thủy', 'Ốc Thượng Thổ', 'Thích Lịch Hỏa', 'Tùng Bách Mộc', 'Trường Lưu Thủy',
        'Sa Trung Kim', 'Sơn Hạ Hỏa', 'Bình Địa Mộc', 'Bích Thượng Thổ', 'Kim Bạch Kim',
        'Phú Đăng Hỏa', 'Thiên Hà Thủy', 'Đại Trạch Thổ', 'Thoa Xuyến Kim', 'Tang Đố Mộc',
        'Đại Khê Thủy', 'Sa Trung Thổ', 'Thiên Thượng Hỏa', 'Thạch Lựu Mộc', 'Đại Hải Thủy',
    ];

    public const WEEKDAYS = [1 => 'Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'Chủ nhật'];

    /** Can chi của năm (theo số năm; năm âm lịch bắt đầu từ Tết). */
    public static function yearCanChi(int $year): string
    {
        return self::CAN[($year + 6) % 10].' '.self::CHI[($year + 8) % 12];
    }

    public static function napAm(int $year): string
    {
        return self::NAP_AM[intdiv((($year - 4) % 60 + 60) % 60, 2)];
    }

    /** Can chi của ngày dương lịch. */
    public static function dayCanChi(CarbonInterface $d): string
    {
        $jd = self::julianDay((int) $d->year, (int) $d->month, (int) $d->day);

        return self::CAN[($jd + 9) % 10].' '.self::CHI[($jd + 1) % 12];
    }

    /** Giờ sinh (0–23) → tên giờ theo 12 chi (23h–1h là giờ Tý). */
    public static function hourChi(int $hour): string
    {
        return 'giờ '.self::CHI[intdiv($hour + 1, 2) % 12];
    }

    /** 12 sao trực ngày / giờ (true = hoàng đạo), bắt đầu từ Thanh Long. */
    public const STARS = [
        ['Thanh Long', true], ['Minh Đường', true], ['Thiên Hình', false], ['Chu Tước', false],
        ['Kim Quỹ', true], ['Kim Đường', true], ['Bạch Hổ', false], ['Ngọc Đường', true],
        ['Thiên Lao', false], ['Huyền Vũ', false], ['Tư Mệnh', true], ['Câu Trận', false],
    ];

    public static function dayChiIndex(CarbonInterface $d): int
    {
        return (self::julianDay((int) $d->year, (int) $d->month, (int) $d->day) + 1) % 12;
    }

    /**
     * Sao trực của ngày theo tháng âm: tháng 1, 7 khởi Thanh Long tại ngày Tý; tháng 2, 8 tại Dần; …
     *
     * @return array{0: string, 1: bool} [tên sao, hoàng đạo?]
     */
    public static function dayStar(int $lunarMonth, int $dayChi): array
    {
        $start = (($lunarMonth - 1) % 6) * 2;

        return self::STARS[($dayChi - $start + 12) % 12];
    }

    /** Các giờ hoàng đạo của ngày (tên chi + khung giờ), vd "Tý (23–1h)". */
    public static function goodHours(int $dayChi): array
    {
        $start = (8 + 2 * ($dayChi % 6)) % 12;
        $out = [];
        for ($h = 0; $h < 12; $h++) {
            if (self::STARS[($h - $start + 12) % 12][1]) {
                $from = ($h * 2 + 23) % 24;
                $out[] = self::CHI[$h].' ('.$from.'–'.(($from + 2) % 24).'h)';
            }
        }

        return $out;
    }

    /** Ngày âm thuộc Tam nương (3, 7, 13, 18, 22, 27) hoặc Nguyệt kỵ (5, 14, 23). */
    public static function badLunarDay(int $lunarDay): ?string
    {
        return match (true) {
            in_array($lunarDay, [3, 7, 13, 18, 22, 27], true) => 'Tam nương',
            in_array($lunarDay, [5, 14, 23], true) => 'Nguyệt kỵ',
            default => null,
        };
    }

    /** Quan hệ giữa chi của ngày và chi tuổi: lục xung / lục hợp / tam hợp / null. */
    public static function ageRelation(int $dayChi, int $ageChi): ?string
    {
        $diff = ($dayChi - $ageChi + 12) % 12;

        return match (true) {
            $diff === 6 => 'xung tuổi',
            ($dayChi + $ageChi) % 12 === 1 => 'lục hợp',
            $diff === 4 || $diff === 8 => 'tam hợp',
            default => null,
        };
    }

    /**
     * Đổi dương lịch → âm lịch (thuật toán Hồ Ngọc Đức, múi giờ +7).
     *
     * @return array{0: int, 1: int, 2: int, 3: bool} [ngày, tháng, năm, tháng nhuận?]
     */
    public static function solarToLunar(int $y, int $m, int $d): array
    {
        $tz = 7.0;
        $dayNumber = self::julianDay($y, $m, $d);
        $k = (int) floor(($dayNumber - 2415021.076998695) / 29.530588853);
        $monthStart = self::newMoonDay($k + 1, $tz);
        if ($monthStart > $dayNumber) {
            $monthStart = self::newMoonDay($k, $tz);
        }
        $a11 = self::lunarMonth11($y, $tz);
        $b11 = $a11;
        if ($a11 >= $monthStart) {
            $lunarYear = $y;
            $a11 = self::lunarMonth11($y - 1, $tz);
        } else {
            $lunarYear = $y + 1;
            $b11 = self::lunarMonth11($y + 1, $tz);
        }
        $lunarDay = $dayNumber - $monthStart + 1;
        $diff = (int) floor(($monthStart - $a11) / 29);
        $leap = false;
        $lunarMonth = $diff + 11;
        if ($b11 - $a11 > 365) {
            $leapDiff = self::leapMonthOffset($a11, $tz);
            if ($diff >= $leapDiff) {
                $lunarMonth = $diff + 10;
                $leap = $diff === $leapDiff;
            }
        }
        if ($lunarMonth > 12) {
            $lunarMonth -= 12;
        }
        if ($lunarMonth >= 11 && $diff < 4) {
            $lunarYear--;
        }

        return [$lunarDay, $lunarMonth, $lunarYear, $leap];
    }

    private static function newMoonDay(int $k, float $tz): int
    {
        $t = $k / 1236.85;
        $t2 = $t * $t;
        $t3 = $t2 * $t;
        $dr = M_PI / 180;
        $jd1 = 2415020.75933 + 29.53058868 * $k + 0.0001178 * $t2 - 0.000000155 * $t3;
        $jd1 += 0.00033 * sin((166.56 + 132.87 * $t - 0.009173 * $t2) * $dr);
        $mm = 359.2242 + 29.10535608 * $k - 0.0000333 * $t2 - 0.00000347 * $t3;
        $mpr = 306.0253 + 385.81691806 * $k + 0.0107306 * $t2 + 0.00001236 * $t3;
        $f = 21.2964 + 390.67050646 * $k - 0.0016528 * $t2 - 0.00000239 * $t3;
        $c1 = (0.1734 - 0.000393 * $t) * sin($mm * $dr) + 0.0021 * sin(2 * $dr * $mm);
        $c1 -= 0.4068 * sin($mpr * $dr) - 0.0161 * sin($dr * 2 * $mpr);
        $c1 -= 0.0004 * sin($dr * 3 * $mpr);
        $c1 += 0.0104 * sin($dr * 2 * $f) - 0.0051 * sin($dr * ($mm + $mpr));
        $c1 -= 0.0074 * sin($dr * ($mm - $mpr)) - 0.0004 * sin($dr * (2 * $f + $mm));
        $c1 -= 0.0004 * sin($dr * (2 * $f - $mm)) + 0.0006 * sin($dr * (2 * $f + $mpr));
        $c1 += 0.0010 * sin($dr * (2 * $f - $mpr)) + 0.0005 * sin($dr * (2 * $mpr + $mm));
        $deltaT = $t < -11
            ? 0.001 + 0.000839 * $t + 0.0002261 * $t2 - 0.00000845 * $t3 - 0.000000081 * $t * $t3
            : -0.000278 + 0.000265 * $t + 0.000262 * $t2;

        return (int) floor($jd1 + $c1 - $deltaT + 0.5 + $tz / 24);
    }

    private static function sunLongitude(int $jdn, float $tz): int
    {
        $t = ($jdn - 2451545.5 - $tz / 24) / 36525;
        $t2 = $t * $t;
        $dr = M_PI / 180;
        $m = 357.52910 + 35999.05030 * $t - 0.0001559 * $t2 - 0.00000048 * $t * $t2;
        $l0 = 280.46645 + 36000.76983 * $t + 0.0003032 * $t2;
        $dl = (1.914600 - 0.004817 * $t - 0.000014 * $t2) * sin($dr * $m);
        $dl += (0.019993 - 0.000101 * $t) * sin($dr * 2 * $m) + 0.000290 * sin($dr * 3 * $m);
        $l = ($l0 + $dl) * $dr;
        $l -= M_PI * 2 * floor($l / (M_PI * 2));

        return (int) floor($l / M_PI * 6);
    }

    private static function lunarMonth11(int $y, float $tz): int
    {
        $off = self::julianDay($y, 12, 31) - 2415021;
        $k = (int) floor($off / 29.530588853);
        $nm = self::newMoonDay($k, $tz);
        if (self::sunLongitude($nm, $tz) >= 9) {
            $nm = self::newMoonDay($k - 1, $tz);
        }

        return $nm;
    }

    private static function leapMonthOffset(int $a11, float $tz): int
    {
        $k = (int) floor(($a11 - 2415021.076998695) / 29.530588853 + 0.5);
        $i = 1;
        $arc = self::sunLongitude(self::newMoonDay($k + $i, $tz), $tz);
        do {
            $last = $arc;
            $i++;
            $arc = self::sunLongitude(self::newMoonDay($k + $i, $tz), $tz);
        } while ($arc !== $last && $i < 14);

        return $i - 1;
    }

    private static function julianDay(int $y, int $m, int $d): int
    {
        $a = intdiv(14 - $m, 12);
        $yy = $y + 4800 - $a;
        $mm = $m + 12 * $a - 3;

        return $d + intdiv(153 * $mm + 2, 5) + 365 * $yy + intdiv($yy, 4) - intdiv($yy, 100) + intdiv($yy, 400) - 32045;
    }
}
