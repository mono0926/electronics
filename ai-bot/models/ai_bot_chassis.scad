// ============================================================================
// AI Bot — iPhone 11 x 2WD Round Chassis (Parametric OpenSCAD Model)
// ============================================================================
// 使い方:
//   1. 実物パーツが届いたら「調整用パラメータ」セクションを実測値に合わせて書き換えます。
//   2. PART を "bottom" / "top" / "cradle" に切り替えてそれぞれ STL 書き出しします。
//   3. PART = "assembly" にすると全体の組み立てイメージを確認できます。
// ============================================================================

PART = "assembly"; // "assembly" | "bottom" | "top" | "cradle"

// ----------------------------------------------------------------------------
// 調整用パラメータ (単位: mm / 度) — 実測に合わせてここを調整してください
// ----------------------------------------------------------------------------
CHASSIS_DIA     = 188.0; // 丸型バンパー外径
BASE_H          = 54.0;  // 下部シャーシ高さ
TOP_H           = 4.0;   // 上部カバー板厚
WALL_T          = 2.8;   // 外周壁厚
FLOOR_T         = 3.0;   // 底板厚

// モバイルバッテリー収納ポケット (底面中央・低重心配置)
BATTERY_L       = 105.0; // 長さ (+1〜2mm 余裕推奨)
BATTERY_W       = 68.0;  // 幅 (+1〜2mm 余裕推奨)
BATTERY_H       = 16.0;  // 厚み

// TT ギヤードモーター + タイヤ (左右対称)
TT_W            = 22.5;  // モーター本体幅
TT_H            = 19.0;  // モーター本体高さ
TT_L            = 65.0;  // モーター長さ
TT_SHAFT_Z      = 24.0;  // 底面からモーター車軸中心までの高さ
WHEEL_DIA       = 66.0;  // タイヤ外径 (φ65mm + 余裕)
WHEEL_W         = 28.0;  // タイヤ幅

// ボールキャスター (後部) & 前部スキッド (1mm浮かせ転倒防止)
CASTER_H        = 16.0;  // ボールキャスター総高さ
CASTER_DIA      = 22.0;  // ボールキャスター台座径
CASTER_OFFSET_Y = -66.0; // 後方オフセット (Y負方向=背面側)
SKID_OFFSET_Y   = 68.0;  // 前方オフセット (Y正方向=前面/画面側)

// iPhone 11 無印 (150.9 x 75.7 x 8.3 mm + クリアランス)
IPHONE_W        = 152.2; // 横幅
IPHONE_H        = 77.0;  // 高さ
IPHONE_T        = 9.2;   // 厚み
IPHONE_TILT_DEG = 18.0;  // 画面の上向き傾斜角 (垂直から背面側へ傾ける角度)

// ToF センサー (VL53L0X) 窓サイズ
TOF_WIN_W       = 14.0;
TOF_WIN_H       = 10.0;
TOF_WIN_Z       = 26.0;

// M3 ネジ / ヒートセットインサート
M3_CLEAR_D      = 3.4;   // M3 貫通穴
M3_INSERT_D     = 4.2;   // M3 ヒートセットインサート下穴 (外径4.5〜4.6mm用)
M3_INSERT_DEPTH = 6.0;
M3_HEAD_D       = 6.0;

$fn = 72;

// ----------------------------------------------------------------------------
// 内部定数
// ----------------------------------------------------------------------------
RADIUS = CHASSIS_DIA / 2;
WHEEL_SLOT_X = RADIUS - 14.0;
LID_BOLT_ANGLES = [35, 90, 145, 215, 270, 325];
LID_BOLT_R = RADIUS - 11.0;
CRADLE_BOLT_POS = [[-22, -14], [22, -14], [-22, 14], [22, 14]];

// ----------------------------------------------------------------------------
// 補助モジュール
// ----------------------------------------------------------------------------
module m3_boss(h = BASE_H - FLOOR_T) {
    difference() {
        cylinder(d = 9.5, h = h);
        translate([0, 0, h - M3_INSERT_DEPTH])
            cylinder(d = M3_INSERT_D, h = M3_INSERT_DEPTH + 0.5);
    }
}

module tof_cutout(y_sign = 1) {
    // y_sign = +1 (前面/画面側), -1 (背面/リアカメラ側)
    translate([0, y_sign * (RADIUS - WALL_T / 2), TOF_WIN_Z])
        cube([TOF_WIN_W, WALL_T + 8.0, TOF_WIN_H], center = true);
}

// ----------------------------------------------------------------------------
// 1. 下部シャーシ ("bottom")
// ----------------------------------------------------------------------------
module bottom_chassis() {
    union() {
        difference() {
            // 外殻シリンダー
            cylinder(r = RADIUS, h = BASE_H);

            // 内部くり抜き
            translate([0, 0, FLOOR_T])
                cylinder(r = RADIUS - WALL_T, h = BASE_H);

            // 左右タイヤの逃げ溝（丸型輪郭の内側に少し収める場合）
            for (sx = [-1, 1]) {
                translate([sx * (RADIUS - 8.0), 0, TT_SHAFT_Z])
                    rotate([0, 90, 0])
                    cylinder(d = WHEEL_DIA + 4.0, h = WHEEL_W, center = true);
            }

            // 左右 TT モーター車軸穴
            for (sx = [-1, 1]) {
                translate([sx * (RADIUS - WALL_T), 0, TT_SHAFT_Z])
                    rotate([0, 90, 0])
                    cylinder(d = 12.0, h = WALL_T + 14.0, center = true);
            }

            // 前後 VL53L0X ToF センサー窓
            tof_cutout(1);
            tof_cutout(-1);

            // 背面電源ロッカースイッチ穴 (背面左寄り)
            translate([-28, -(RADIUS - WALL_T / 2), 26])
                rotate([90, 0, 0])
                cube([14.0, 19.5, WALL_T + 6.0], center = true);

            // 底面ボールキャスター取り付け用 M3 貫通穴 (2箇所)
            for (dx = [-10, 10]) {
                translate([dx, CASTER_OFFSET_Y, -0.5])
                    cylinder(d = M3_CLEAR_D, h = FLOOR_T + 1.0);
            }
        }

        // モバイルバッテリー落とし込み枠 (中央低重心)
        difference() {
            translate([0, 0, FLOOR_T + 5.0])
                cube([BATTERY_W + 6.0, BATTERY_L + 6.0, 10.0], center = true);
            translate([0, 0, FLOOR_T + 6.0])
                cube([BATTERY_W, BATTERY_L, 12.0], center = true);
        }

        // 左右 TT モーター保持サドル (簡易クランプ壁)
        for (sx = [-1, 1]) {
            translate([sx * (RADIUS - WALL_T - TT_L / 2 + 4.0), 0, FLOOR_T + TT_H / 2])
                difference() {
                    cube([TT_L - 4.0, TT_W + 6.0, TT_H + 2.0], center = true);
                    cube([TT_L, TT_W, TT_H + 4.0], center = true);
                }
        }

        // 上蓋固定用 M3 インサートボス (外周6箇所)
        for (ang = LID_BOLT_ANGLES) {
            rotate([0, 0, ang])
                translate([LID_BOLT_R, 0, FLOOR_T])
                m3_boss(BASE_H - FLOOR_T);
        }

        // 底面: 後部ボールキャスタースペーサー台座
        translate([0, CASTER_OFFSET_Y, -3.0])
            difference() {
                cylinder(d = CASTER_DIA + 4.0, h = 3.2);
                for (dx = [-10, 10])
                    translate([dx, 0, -0.5])
                        cylinder(d = M3_CLEAR_D, h = 4.2);
            }

        // 底面: 前部 1mm 浮かせ転倒防止スキッド (丸滑走面)
        translate([0, SKID_OFFSET_Y, -(CASTER_H - 1.0) / 2])
            hull() {
                translate([-14, 0, 0]) sphere(d = 8);
                translate([14, 0, 0])  sphere(d = 8);
                translate([-14, 0, (CASTER_H - 1.0) / 2]) cylinder(d = 10, h = 1);
                translate([14, 0, (CASTER_H - 1.0) / 2])  cylinder(d = 10, h = 1);
            }
    }
}

// ----------------------------------------------------------------------------
// 2. 上部カバー ("top")
// ----------------------------------------------------------------------------
module top_cover() {
    difference() {
        union() {
            cylinder(r = RADIUS, h = TOP_H);
            // 内側位置決めリップ
            translate([0, 0, -2.0])
                difference() {
                    cylinder(r = RADIUS - WALL_T - 0.5, h = 2.2);
                    translate([0, 0, -0.5])
                        cylinder(r = RADIUS - WALL_T - 3.5, h = 3.2);
                }
        }

        // 外周 M3 固定穴 (6箇所)
        for (ang = LID_BOLT_ANGLES) {
            rotate([0, 0, ang])
                translate([LID_BOLT_R, 0, -3.0]) {
                    cylinder(d = M3_CLEAR_D, h = TOP_H + 4.0);
                    translate([0, 0, TOP_H + 1.2])
                        cylinder(d = M3_HEAD_D, h = 2.5);
                }
        }

        // 中央クレードル固定用 M3 貫通穴 (4箇所)
        for (p = CRADLE_BOLT_POS) {
            translate([p[0], p[1], -3.0])
                cylinder(d = M3_CLEAR_D, h = TOP_H + 4.0);
        }

        // USB/L字Lightning ケーブル配線スリット (左側)
        translate([-52, -10, -3.0])
            hull() {
                cylinder(d = 12, h = TOP_H + 4.0);
                translate([10, 0, 0]) cylinder(d = 12, h = TOP_H + 4.0);
            }

        // 放熱用スリット (後方)
        for (dx = [-30, -15, 0, 15, 30]) {
            translate([dx, -48, -3.0])
                cube([4.0, 18.0, TOP_H + 4.0]);
        }
    }
}

// ----------------------------------------------------------------------------
// 3. iPhone 11 固定クレードル ("cradle") — 18°固定傾斜
// ----------------------------------------------------------------------------
module iphone_cradle() {
    clamp_w = 62.0;
    back_t  = 5.0;
    rail_h  = IPHONE_H + 8.0;

    union() {
        // 台座フランジ (M3 インサート用)
        difference() {
            hull() {
                for (p = CRADLE_BOLT_POS)
                    translate([p[0], p[1], 0]) cylinder(d = 14, h = 8.0);
            }
            for (p = CRADLE_BOLT_POS) {
                translate([p[0], p[1], -0.5])
                    cylinder(d = M3_INSERT_D, h = M3_INSERT_DEPTH + 1.0);
            }
        }

        // 18° 傾斜クレードル本体 (画面が前=Y+, 上が背面=Y-側へ傾く)
        translate([0, -2.0, 6.0])
            rotate([-IPHONE_TILT_DEG, 0, 0]) {
                // 背面支柱フレーム (Apple ロゴ覗き窓付き + 背面カメラは左右に完全露出)
                difference() {
                    translate([0, -IPHONE_T / 2 - back_t / 2, rail_h / 2])
                        cube([clamp_w, back_t, rail_h], center = true);
                    // 中央 Apple ロゴ / 放熱ウィンドウ
                    translate([0, -IPHONE_T / 2 - back_t / 2, rail_h / 2 + 4.0])
                        cube([28.0, back_t + 4.0, 32.0], center = true);
                }

                // 下受けリップ (前後に iPhone を挟む)
                translate([0, 0, 4.0])
                    difference() {
                        cube([100.0, IPHONE_T + 10.0, 10.0], center = true);
                        translate([0, 0, 3.0])
                            cube([102.0, IPHONE_T, 10.0], center = true);
                    }

                // 前面保持爪 (画面下部のみ抑える)
                translate([0, IPHONE_T / 2 + 2.0, 8.0])
                    cube([74.0, 4.0, 12.0], center = true);

                // 上部脱落防止フック (着脱用スナップリップ)
                translate([0, 0, rail_h - 1.5])
                    cube([48.0, IPHONE_T + 8.0, 5.0], center = true);
                translate([0, IPHONE_T / 2 + 2.2, rail_h - 4.5])
                    cube([48.0, 3.6, 7.0], center = true);
            }
    }
}

// ----------------------------------------------------------------------------
// 全体アセンブリプレビュー ("assembly")
// ----------------------------------------------------------------------------
module iphone11_mock() {
    %translate([0, -2.0, 6.0])
        rotate([-IPHONE_TILT_DEG, 0, 0])
        translate([0, 0, IPHONE_H / 2 + 3.0])
        cube([IPHONE_W, IPHONE_T, IPHONE_H], center = true);
}

if (PART == "bottom") {
    bottom_chassis();
} else if (PART == "top") {
    top_cover();
} else if (PART == "cradle") {
    iphone_cradle();
} else {
    color("#F5EFE0") bottom_chassis();
    translate([0, 0, BASE_H]) color("#FAF6EC") top_cover();
    translate([0, 0, BASE_H + TOP_H]) color("#FAF6EC") iphone_cradle();
    iphone11_mock();
}
