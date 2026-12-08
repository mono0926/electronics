// ============================================================================
// AI Bot — iPhone 11 x 2WD Round Chassis (Parametric OpenSCAD Model)
// ============================================================================
// 座標系定義 (右手系, 単位: mm):
//   +X : ロボット右側 (画面側から見て左=ノッチ側 / 背面側から見て右=2眼カメラ側)
//   -X : ロボット左側 (画面側から見て右=Lightning側 / 背面側から見て左=L字Lightning側)
//   +Y : ロボット前面 (画面側 / Front VL53L0X / 前部スキッド)
//   -Y : ロボット背面 (背面超広角カメラ側 / Rear VL53L0X / 後部キャスター / 電源SW)
//   +Z : 上方向 (Z = 0 が下部シャーシの完全フラット底面)
//
// 使い方:
//   1. 実物パーツが届いたら「調整用パラメータ」セクションを実測値に合わせて書き換えます。
//   2. PART を "bottom" / "top" / "cradle" / "hardware" に切り替えてそれぞれ STL 出力。
//   3. PART = "assembly" にするとタイヤ・キャスター・iPhone 11 を含む全体位置を確認できます。
// ============================================================================

PART = "assembly"; // "assembly" | "bottom" | "top" | "cradle" | "hardware"

// ----------------------------------------------------------------------------
// 調整用パラメータ (単位: mm / 度) — 実測に合わせてここを調整してください
// ----------------------------------------------------------------------------
CHASSIS_DIA      = 188.0; // 丸型バンパー外径
BASE_H           = 54.0;  // 下部シャーシ高さ
TOP_H            = 4.0;   // 上部カバー板厚
WALL_T           = 2.8;   // 外周壁厚
FLOOR_T          = 3.0;   // 底板厚

// モバイルバッテリー収納ポケット (底面中央・やや後寄り低重心配置)
BATTERY_L        = 105.0; // 長さ (+1〜2mm 余裕推奨)
BATTERY_W        = 68.0;  // 幅 (+1〜2mm 余裕推奨)
BATTERY_H        = 16.0;  // 厚み
BATTERY_OFFSET_Y = -4.0;  // 重心を車軸よりわずかに後部キャスター寄りへ

// TT ギヤードモーター + タイヤ (左右対称・Y方向に縦置き配置)
TT_L             = 65.0;  // モーター長手方向 (Y軸)
TT_T             = 19.0;  // モーター厚み / 車軸方向 (X軸)
TT_H             = 22.5;  // モーター高さ (Z軸)
TT_SHAFT_Z       = 16.5;  // 底面 Z=0 からモーター車軸中心までの高さ
WHEEL_DIA        = 65.0;  // タイヤ外径
WHEEL_W          = 26.0;  // タイヤ幅

// ボールキャスター (後部) & 前部スキッド (床から 1mm 浮かせ転倒防止)
CASTER_H         = 16.0;  // ボールキャスター総高さ
CASTER_DIA       = 22.0;  // ボールキャスター台座径
CASTER_OFFSET_Y  = -66.0; // 後方オフセット (Y負方向=背面側)
SKID_OFFSET_Y    = 68.0;  // 前方オフセット (Y正方向=前面/画面側)

// iPhone 11 無印 (150.9 x 75.7 x 8.3 mm + クリアランス)
IPHONE_W         = 152.2; // 横幅
IPHONE_H         = 77.0;  // 高さ
IPHONE_T         = 9.2;   // 厚み
IPHONE_TILT_DEG  = 18.0;  // 画面の上向き傾斜角 (+X右ねじ回転で画面+Yが上を向く)

// ToF センサー (VL53L0X) 窓サイズ
TOF_WIN_W        = 14.0;
TOF_WIN_H        = 10.0;
TOF_WIN_Z        = 26.0;

// M3 ネジ / ヒートセットインサート
M3_CLEAR_D       = 3.4;   // M3 貫通穴
M3_INSERT_D      = 4.2;   // M3 ヒートセットインサート下穴 (外径4.5〜4.6mm用)
M3_INSERT_DEPTH  = 6.0;
M3_HEAD_D        = 6.0;

$fn = 72;

// ----------------------------------------------------------------------------
// 派生幾何パラメータ（自動接地合わせ＆干渉回避検証）
// ----------------------------------------------------------------------------
RADIUS           = CHASSIS_DIA / 2;
WHEEL_SLOT_W     = WHEEL_W + 4.0;                       // タイヤ左右クリアランス込み幅
WHEEL_ARCH_Z     = TT_SHAFT_Z + WHEEL_DIA / 2 + 2.0;    // タイヤ上端 + 2mm 逃げ
WHEEL_INNER_X    = 61.0;                                // 内壁内側面 |X| (壁厚3mm -> 61..64mm)
WHEEL_WALL_T     = 3.0;
WHEEL_OUTER_WALL = WHEEL_INNER_X + WHEEL_WALL_T;        // タイヤ開始位置 |X| = 64mm

// 接地計算: タイヤ下端は Z = -(WHEEL_DIA / 2 - TT_SHAFT_Z)
GROUND_DROP      = WHEEL_DIA / 2 - TT_SHAFT_Z;          // 初期値 16.0mm
CASTER_SPACER_H  = max(0.0, GROUND_DROP - CASTER_H);    // 初期値 0.0mm
SKID_H           = max(4.0, GROUND_DROP - 1.0);         // 初期値 15.0mm (床から1mm浮き)

assert(GROUND_DROP >= CASTER_H,
       "CASTER_H exceeds GROUND_DROP; decrease TT_SHAFT_Z or use a shorter ball caster.");
assert(WHEEL_ARCH_Z < BASE_H - 2.0,
       "WHEEL_ARCH_Z collides with top of bottom chassis; increase BASE_H or lower TT_SHAFT_Z.");
assert((BATTERY_W / 2 + 3.0) < (WHEEL_INNER_X - TT_T),
       "Battery retainer collides with TT motor body.");

LID_BOLT_ANGLES  = [35, 90, 145, 215, 270, 325];
LID_BOLT_R       = RADIUS - 11.0;
CRADLE_BOLT_POS  = [[-22, -14], [22, -14], [-22, 14], [22, 14]];
PCB_BOSS_POS     = [[-26, 58], [26, 58], [-26, -64], [26, -64]];
PCB_STANDOFF_H   = BATTERY_H + 5.0; // バッテリー上面 + 5mm クリアランス

// ----------------------------------------------------------------------------
// 補助モジュール
// ----------------------------------------------------------------------------
module m3_boss(h = BASE_H - FLOOR_T, d = 9.5) {
    difference() {
        cylinder(d = d, h = h);
        translate([0, 0, h - M3_INSERT_DEPTH])
            cylinder(d = M3_INSERT_D, h = M3_INSERT_DEPTH + 0.5);
    }
}

module tof_cutout(y_sign = 1) {
    // y_sign = +1 (前面/画面側), -1 (背面/リアカメラ側)
    translate([0, y_sign * (RADIUS - WALL_T / 2), TOF_WIN_Z])
        cube([TOF_WIN_W, WALL_T + 8.0, TOF_WIN_H], center = true);
}

module tof_holder_guides(y_sign = 1) {
    // バンパー内側に VL53L0X 基板を垂直差込できる左右ガイドレール
    inner_y = y_sign * (RADIUS - WALL_T - 2.2);
    for (sx = [-1, 1]) {
        translate([sx * 12.0, inner_y, FLOOR_T + 14.0])
            cube([3.0, 5.0, 28.0], center = true);
    }
}

// ----------------------------------------------------------------------------
// 1. 下部シャーシ ("bottom") — Z=0 完全フラット底面・サポート不要設計
// ----------------------------------------------------------------------------
module bottom_chassis() {
    tt_center_x = WHEEL_INNER_X - TT_T / 2;
    tt_bottom_z = TT_SHAFT_Z - TT_H / 2;

    union() {
        difference() {
            // 外殻シリンダー
            cylinder(r = RADIUS, h = BASE_H);

            // 内部くり抜き
            translate([0, 0, FLOOR_T])
                cylinder(r = RADIUS - WALL_T, h = BASE_H);

            // 左右タイヤのホイールハウス切り欠き (Z=0 から WHEEL_ARCH_Z まで貫通)
            for (sx = [-1, 1]) {
                translate([
                    sx * (WHEEL_OUTER_WALL + WHEEL_SLOT_W / 2),
                    0,
                    WHEEL_ARCH_Z / 2 - 0.5
                ])
                    cube([WHEEL_SLOT_W + 6.0, WHEEL_DIA + 8.0, WHEEL_ARCH_Z + 1.0], center = true);
            }

            // 前後 VL53L0X ToF センサー窓
            tof_cutout(1);
            tof_cutout(-1);

            // 背面電源ロッカースイッチ穴 (背面左寄り -X)
            translate([-28, -(RADIUS - WALL_T / 2), 26])
                rotate([90, 0, 0])
                cube([14.0, 19.5, WALL_T + 6.0], center = true);

            // 底面: 後部ボールキャスター取り付け M3 貫通穴 (2箇所)
            for (dx = [-10, 10]) {
                translate([dx, CASTER_OFFSET_Y, -0.5])
                    cylinder(d = M3_CLEAR_D, h = FLOOR_T + 1.0);
            }

            // 底面: 前部スキッド取り付け M3 貫通穴 (2箇所)
            for (dx = [-10, 10]) {
                translate([dx, SKID_OFFSET_Y, -0.5])
                    cylinder(d = M3_CLEAR_D, h = FLOOR_T + 1.0);
            }
        }

        // 左右ホイールハウス内壁 (|X| = 61..64mm) + 車軸穴 + TT固定M3長穴
        for (sx = [-1, 1]) {
            difference() {
                translate([sx * (WHEEL_INNER_X + WHEEL_WALL_T / 2), 0, BASE_H / 2])
                    cube([WHEEL_WALL_T, WHEEL_DIA + 10.0, BASE_H], center = true);

                // 車軸穴 (Y=0, Z=TT_SHAFT_Z)
                translate([sx * (WHEEL_INNER_X + WHEEL_WALL_T / 2), 0, TT_SHAFT_Z])
                    rotate([0, 90, 0])
                    cylinder(d = 12.0, h = WHEEL_WALL_T + 4.0, center = true);

                // TT モーター M3 固定穴 2箇所 (Y = -11.0, -28.5 の2点・縦長穴対応)
                for (my = [-11.0, -28.5]) {
                    translate([sx * (WHEEL_INNER_X + WHEEL_WALL_T / 2), my, TT_SHAFT_Z])
                        rotate([0, 90, 0])
                        hull() {
                            translate([-4.0, 0, 0]) cylinder(d = M3_CLEAR_D, h = WHEEL_WALL_T + 4.0, center = true);
                            translate([ 4.0, 0, 0]) cylinder(d = M3_CLEAR_D, h = WHEEL_WALL_T + 4.0, center = true);
                        }
                }
            }

            // TT モーター底面支持サドル ＋ 内側ガイドリブ (バッテリー枠と干渉しない)
            if (tt_bottom_z > FLOOR_T) {
                translate([sx * tt_center_x, 0, (FLOOR_T + tt_bottom_z) / 2])
                    cube([TT_T + 1.0, TT_L, tt_bottom_z - FLOOR_T], center = true);
            }
            for (dy = [-22, 22]) {
                translate([sx * (WHEEL_INNER_X - TT_T - 2.0), dy, FLOOR_T + 7.0])
                    cube([3.0, 10.0, 14.0], center = true);
            }
        }

        // モバイルバッテリー保持用 4隅 L字コーナーポスト (前後開放で USB 配線可)
        post_w = 14.0;
        post_t = 3.0;
        post_h = 11.0;
        for (sx = [-1, 1], sy = [-1, 1]) {
            cx = sx * (BATTERY_W / 2);
            cy = BATTERY_OFFSET_Y + sy * (BATTERY_L / 2);
            // X側壁
            translate([cx + sx * post_t / 2, cy - sy * (post_w / 2 - post_t), FLOOR_T + post_h / 2])
                cube([post_t, post_w, post_h], center = true);
            // Y側コーナー爪
            translate([cx - sx * (post_w / 2 - post_t), cy + sy * post_t / 2, FLOOR_T + post_h / 2])
                cube([post_w, post_t, post_h], center = true);
        }

        // ユニバーサル基板 (95x72mm等) 固定用 M3 スタンドオフボス (4箇所)
        for (p = PCB_BOSS_POS) {
            translate([p[0], p[1], FLOOR_T])
                m3_boss(PCB_STANDOFF_H, d = 8.5);
        }

        // 前後 VL53L0X 基板保持ガイドレール
        tof_holder_guides(1);
        tof_holder_guides(-1);

        // 上蓋固定用 M3 インサートボス (外周6箇所)
        for (ang = LID_BOLT_ANGLES) {
            rotate([0, 0, ang])
                translate([LID_BOLT_R, 0, FLOOR_T])
                m3_boss(BASE_H - FLOOR_T);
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

        // 中央クレードル固定用 M3 貫通穴 (4箇所・裏側から上向きに締結)
        for (p = CRADLE_BOLT_POS) {
            translate([p[0], p[1], -3.0])
                cylinder(d = M3_CLEAR_D, h = TOP_H + 4.0);
        }

        // USB / L字 Lightning ケーブル配線スリット (-X 左側)
        translate([-52, -10, -3.0])
            hull() {
                cylinder(d = 12, h = TOP_H + 4.0);
                translate([10, 0, 0]) cylinder(d = 12, h = TOP_H + 4.0);
            }

        // 放熱用スリット (後方 -Y)
        for (dx = [-30, -15, 0, 15, 30]) {
            translate([dx - 2, -52, -3.0])
                cube([4.0, 18.0, TOP_H + 4.0]);
        }
    }
}

// ----------------------------------------------------------------------------
// 3. iPhone 11 固定クレードル ("cradle") — 18°固定傾斜
//    装着向き: 画面(+Y)に向かって左(+X)がノッチ、右(-X)が L字 Lightning
// ----------------------------------------------------------------------------
module iphone_cradle() {
    clamp_w = 56.0; // |X|<=28mm の狭幅にし、背面右上の 2眼カメラを完全露出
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

        // 18° 上向き傾斜クレードル (+X軸正回転で画面+Yが上向き、上端が背面-Y側へ傾く)
        translate([0, -2.0, 6.0])
            rotate([IPHONE_TILT_DEG, 0, 0]) {
                // 背面支柱フレーム (Apple ロゴ覗き窓付き + 背面カメラは左右に完全露出)
                difference() {
                    translate([0, -IPHONE_T / 2 - back_t / 2, rail_h / 2])
                        cube([clamp_w, back_t, rail_h], center = true);
                    // 中央 Apple ロゴ / 放熱ウィンドウ
                    translate([0, -IPHONE_T / 2 - back_t / 2, rail_h / 2 + 4.0])
                        cube([26.0, back_t + 4.0, 32.0], center = true);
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
                    cube([46.0, IPHONE_T + 8.0, 5.0], center = true);
                translate([0, IPHONE_T / 2 + 2.2, rail_h - 4.5])
                    cube([46.0, 3.6, 7.0], center = true);
            }
    }
}

// ----------------------------------------------------------------------------
// 4. 底面パーツ ("hardware") — 前部 1mm 浮かせスキッド (+ 必要時キャスタースペーサー)
//    印刷向きをそのままフラット配置しているためサポート不要で印刷可能
// ----------------------------------------------------------------------------
module front_skid() {
    dome_r = 4.0;
    body_h = max(1.0, SKID_H - dome_r);
    difference() {
        union() {
            // 取付フランジ
            hull() {
                for (dx = [-10, 10])
                    translate([dx, 0, 0]) cylinder(d = 12, h = body_h);
            }
            // 丸みのある先端滑走部 (先端 Z = SKID_H)
            translate([0, 0, body_h])
                hull() {
                    translate([-9, 0, 0]) sphere(r = dome_r);
                    translate([ 9, 0, 0]) sphere(r = dome_r);
                }
        }
        // M3 ヒートセットインサート穴 (底面側から差し込み)
        for (dx = [-10, 10]) {
            translate([dx, 0, -0.5])
                cylinder(d = M3_INSERT_D, h = M3_INSERT_DEPTH + 0.5);
        }
    }
}

module caster_spacer() {
    difference() {
        cylinder(d = CASTER_DIA + 4.0, h = CASTER_SPACER_H);
        for (dx = [-10, 10])
            translate([dx, 0, -0.5])
                cylinder(d = M3_CLEAR_D, h = CASTER_SPACER_H + 1.0);
    }
}

module bottom_hardware() {
    front_skid();
    if (CASTER_SPACER_H > 0.2) {
        translate([0, -32.0, 0])
            caster_spacer();
    }
}

// ----------------------------------------------------------------------------
// 全体アセンブリプレビュー ("assembly") — 半透明モックで接地・傾斜・干渉確認
// ----------------------------------------------------------------------------
module iphone11_mock() {
    %translate([0, -2.0, 6.0])
        rotate([IPHONE_TILT_DEG, 0, 0])
        translate([0, 0, IPHONE_H / 2 + 3.0])
        cube([IPHONE_W, IPHONE_T, IPHONE_H], center = true);
}

module drivetrain_ground_mock() {
    // 左右タイヤモック (床 Z = -GROUND_DROP に正確に接する)
    for (sx = [-1, 1]) {
        %translate([sx * (WHEEL_OUTER_WALL + WHEEL_W / 2), 0, TT_SHAFT_Z])
            rotate([0, 90, 0])
            cylinder(d = WHEEL_DIA, h = WHEEL_W, center = true);
    }
    // 後部ボールキャスターモック (スペーサー含む最下端 Z = -GROUND_DROP)
    %translate([0, CASTER_OFFSET_Y, -GROUND_DROP + CASTER_H / 2])
        cylinder(d = CASTER_DIA, h = CASTER_H, center = true);
}

if (PART == "bottom") {
    bottom_chassis();
} else if (PART == "top") {
    top_cover();
} else if (PART == "cradle") {
    iphone_cradle();
} else if (PART == "hardware") {
    bottom_hardware();
} else {
    color("#F5EFE0") bottom_chassis();
    translate([0, 0, BASE_H]) color("#FAF6EC") top_cover();
    translate([0, 0, BASE_H + TOP_H]) {
        color("#FAF6EC") iphone_cradle();
        iphone11_mock();
    }
    // 底面スキッド & キャスタースペーサー (上下反転して底面に装着状態を表示)
    translate([0, SKID_OFFSET_Y, 0]) rotate([180, 0, 0]) color("#C62828") front_skid();
    if (CASTER_SPACER_H > 0.2) {
        translate([0, CASTER_OFFSET_Y, -CASTER_SPACER_H]) color("#D7CCC8") caster_spacer();
    }
    drivetrain_ground_mock();
}
