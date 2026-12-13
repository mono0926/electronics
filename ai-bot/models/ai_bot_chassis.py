"""
AI Bot — iPhone 12 Pro × 2WD Round Chassis (build123d Parametric Model)

設計要件:
    - iPhone 12 Pro を顔兼マルチセンサー（前面カメラ=顔認識 / 背面3眼+LiDAR=周囲認識・深度）として
      搭載する直径188mmの安全丸型バンパー 2WD 自律コンパニオンロボット用シャーシ一式。
    - 下部シャーシ・上部カバー・専用クレードル・底面スキッドの 4 パーツを生成する
      (ai_bot_bottom.step, ai_bot_top.step, ai_bot_cradle.step, ai_bot_hardware.step)。
    - iPhone 12 Pro クレードルは左右 X 方向脱落防止エンドストッパー（幅 154.4mm / 壁厚 3.2mm /
      高さ Z=24mm: 背面3眼+LiDARバンプ Z>=36.6・L字Lightning Z≈30..45 を完全回避）・
      上辺サイドボタン非接触フック・下辺マナー/音量ボタン逃げ溝（1.6mm深さ、溝下肉厚2.0mm確保）を備える。
    - 下部シャーシは BASE_H=58mm（基板棚上 35.5mm 確保）・TTモーター M3 ボルト頭 1.4mm 逃げ座ぐり・
      水平前後 VL53L0X 45°セルフサポート落とし込み U ポケット・下向き段差防止 VL53L0X ホルダ×2 を一体化。
    - 座標系（右手系・組立時基準）:
        +X : ロボット右側（画面側から見て左＝ノッチ側）
        -X : ロボット左側（画面側から見て右＝L字Lightning側）
        +Y : ロボット前面（画面側 / Front VL53L0X / 前部1mm浮きスキッド）
        -Y : ロボット背面（背面超広角カメラ側 / Rear VL53L0X / タミヤ70144キャスター / 電源SW）
        +Z : 上方向
    - 全4パーツを Bambu Lab P2S（256×256mm ビルドプレート）で単一印刷でき、
      下部シャーシ・上部カバー・底面スキッドは Z=0 完全フラット配置によりサポート不要。
      上部カバーは天面を Z=0（テクスチャードPEIプレート密着側）へ事前反転済みで、
      外周M3固定穴にもブリッジ不要の45°セルフサポート座ぐりを採用。
    - OpenSCAD v1.0 からの全面刷新点:
      1) build123d による B-Rep STEP 出力（Bambu Studio / Autodesk Fusion へ無劣化取込）。
      2) ホイールハウス上部開放＆前後泥除け隔壁により 73mm 宙浮きブリッジを撤廃し、防塵性と剛性を両立。
      3) MERCURY TT ギヤードモーター (118271) の実測準拠マウント（上下17.5mmピッチ M3長穴＋位置決めボス逃げ）。
      4) 上部カバー内縁嵌合リップ（PETGクリアランス 0.35mm）のホイールハウス・ボス干渉逃がし。
      5) クレードル下部の 45° 補強ガセット＋45° 面取り放熱窓＋背面3眼・LiDARバンプ完全回避クランプ。
      6) 玄関段差防止・下向き VL53L0X ホルダ×2（前: +70mm / 後: -70mm, X=+28mm, Z=24mm受光面で床距離40mm）。
         底面 Z=0 完全フラット・45°セルフサポート絞り込み棚によりサポート完全不要を維持。
    - 詳細は同ディレクトリの README.md を参照。

推奨フィラメント:
    - PETG（耐熱性・靭性に優れ、内蔵モバイルバッテリーやESP32の発熱・子ども向けの衝撃に強いため推奨）
    - 室内試作のみなら PLA でも出力可能だが、熱変形・フック靭性の観点から PETG を推奨。

推奨スライサー設定:
    - プリンター (Printer): Bambu Lab P2S
    - ノズル径 (Nozzle diameter): 0.4mm
    - 積層ピッチ (Layer height): 0.20mm (Standard)
    - ウォールループ数 (Wall loops): 4（約1.6mm厚、インサート圧入部・モーターマウントの高強度確保）
    - トップ / ボトムシェル層数 (Top / Bottom shell layers): 各 5層（1.0mm）
    - インフィル (Sparse infill): 20% / ジャイロイド (Gyroid)（軽量・等方性強度）
    - サポート材 (Support):
        ・bottom / top / hardware : 無効 (なし / Z=0 完全フラット造形)
        ・cradle : ツリーサポート (自動 / tree(auto)) ※ 上部フック等の最小限部分のみ

印刷統計（Bambu Studio 02.09.02.65 実スライス値 — P2S / 0.4mmノズル / 0.20mmピッチ / Bambu PETG HF）:
    - ai_bot_bottom.step: 印刷時間 約5時間24分（開始準備込 / 純造形 約5時間17分）、フィラメント使用量 240.32g（78.06m / 290層 / サポートなし）
    - ai_bot_top.step: 印刷時間 約2時間20分（開始準備込 / 純造形 約2時間13分）、フィラメント使用量 90.24g（29.31m / 34層 / サポートなし）
    - ai_bot_cradle.step: 印刷時間 約2時間37分（開始準備込 / 純造形 約2時間29分）、フィラメント使用量 60.59g（19.68m / 439層 / ツリーサポート有効）
    - ai_bot_hardware.step: 印刷時間 約21分（開始準備込 / 純造形 約14分）、フィラメント使用量 3.59g（1.16m / 75層 / サポートなし）
    - 4パーツ合計: 印刷時間 約10時間43分（開始準備込 / 純造形 約10時間13分）、フィラメント使用量 394.74g（128.21m）

履歴とプロンプト経緯:
    - 詳細は同ディレクトリの history.md を参照。
"""

from __future__ import annotations

import math
import os
from build123d import (
    Align,
    Axis,
    Box,
    BuildLine,
    BuildPart,
    BuildSketch,
    Circle,
    Cone,
    Cylinder,
    Locations,
    Mode,
    Plane,
    Polygon,
    Polyline,
    Pos,
    Rectangle,
    RectangleRounded,
    Rot,
    Rotation,
    SlotOverall,
    Sphere,
    add,
    chamfer,
    export_step,
    extrude,
    fillet,
    loft,
    make_face,
)

try:
    from ocp_vscode import show_object
except Exception:  # pragma: no cover
    def show_object(*_args, **_kwargs):
        return None


# ============================================================================
# パラメータ定数（単位: mm / 度 — 実物パーツの実測値に合わせて調整）
# ============================================================================
NOZZLE_DIA = 0.40
LAYER_H = 0.20

# シャーシ基本外形（0.4mmノズル・0.20mmピッチの整数倍に最適化）
CHASSIS_DIA = 188.0          # 丸型バンパー外径
RADIUS = CHASSIS_DIA / 2.0   # 94.0mm
BASE_H = 58.0                # 下部シャーシ高さ (290層: 基板棚上 35.5mm の縦クリアランス確保)
TOP_H = 4.4                  # 上部カバー板厚 (22層)
WALL_T = 2.8                 # 外周壁厚 (7ライン)
FLOOR_T = 3.0                # 底板厚 (15層)
WHEEL_WALL_T = 4.0           # ホイールハウス内壁厚 (10ライン: M3ボルト頭 1.4mm 座ぐり込)
RIM_CHAMFER = 1.2            # Z=0外周の45°面取り（象の足防止＋ラグ引っ掛かり防止）

# PETG 嵌合クリアランス＆蓋リップ
PETG_CLEARANCE = 0.35
LID_LIP_T = 2.4              # 6ライン
LID_LIP_H = 2.4              # 12層

# モバイルバッテリー収納ポケット (Anker A1257: 114x71x16mm + 余裕)
BATTERY_L = 116.0
BATTERY_W = 73.0
BATTERY_H = 16.5
BATTERY_OFFSET_Y = 0.0

# TT ギヤードモーター (秋月 118271: MERCURY TTY1120D-06100) + 65mmタイヤ (131524)
TT_L = 70.5                  # 本体全長 (69.72mm + 余裕)
TT_FRONT_OVERHANG = 11.5     # 出力軸中心から前端までの距離
TT_REAR_OVERHANG = 59.0      # 出力軸中心から後端までの距離 (TT_FRONT + TT_REAR = 70.5)
TT_T = 19.5                  # モーター厚み / 車軸方向 (18.75mm + 余裕)
TT_H = 23.0                  # モーター高さ (22.4mm + 余裕)
TT_SHAFT_Z = 16.5            # 底面 Z=0 からモーター出力軸中心までの高さ
TT_MOUNT_Y = -20.6           # 出力軸から M3 固定穴列までの後方距離
TT_MOUNT_Z_PITCH = 17.5      # 固定穴2箇所の上下ピッチ (SHAFT_Z ± 8.75mm)
TT_MOUNT_NUB_Y = -11.0       # ギヤボックス側面の位置決め丸ボス位置
TT_MOUNT_NUB_D = 5.4         # 位置決め丸ボス逃げ穴径
WHEEL_DIA = 65.0
WHEEL_W = 25.0
WHEEL_INNER_X = 60.4
WHEEL_OUTER_WALL = WHEEL_INNER_X + WHEEL_WALL_T   # 64.4mm
TT_BOLT_COUNTERBORE_D = 6.6  # M3なべねじ(5.5mm)/DIN912(5.5mm)頭逃げ長穴幅
TT_BOLT_COUNTERBORE_DEPTH = 1.4  # タイヤ側壁からの座ぐり深さ (残肉厚 2.6mm)
WHEEL_WELL_HALF_Y = 36.5     # ホイールハウスY半長 (開口Y長 73.0mm)
BULKHEAD_T = 2.8             # ホイールハウス前後泥除け隔壁厚

# タミヤ ボールキャスター ITEM 70144 (20x20mm 4穴, 16mm組立) & 前部スキッド (1mm浮かせ)
CASTER_H = 16.0
CASTER_DIA = 26.0
CASTER_OFFSET_Y = -73.0
SKID_OFFSET_Y = 74.0

# 接地計算: タイヤ最下端は Z = -(WHEEL_DIA/2 - TT_SHAFT_Z)
GROUND_DROP = WHEEL_DIA / 2.0 - TT_SHAFT_Z        # 16.0mm
CASTER_SPACER_H = max(0.0, GROUND_DROP - CASTER_H)
SKID_H = max(4.0, GROUND_DROP - 1.0)              # 15.0mm (床から1.0mm浮き)

# iPhone 12 Pro クレードル寸法 (実寸 146.7 x 71.5 x 7.4 mm + 保護ガラス余裕)
# landscapeRight固定: 画面側左=ノッチ/+X、下辺=音量/-Z、上辺=サイド/+Z
IPHONE_W = 148.0             # 実寸 146.7 + 1.3mm
IPHONE_H = 72.8              # 実寸 71.5 + 1.3mm
IPHONE_T = 8.3               # 実寸 7.4 + 0.9mm (保護ガラス余裕込)
IPHONE_TILT_DEG = 18.0
CRADLE_TILT_ORIGIN = (0.0, -2.0, 7.5)
CRADLE_CLAMP_W = 52.0        # 背面3眼+LiDARバンプ (X≈+38..+71mm) から12mm以上離隔
CRADLE_END_WALL_T = 3.2      # 左右X方向脱落防止エンドストッパー肉厚 (0.4mm×8ライン)
CRADLE_END_WALL_H = 24.0     # エンドストッパー上端Z (カメラバンプZ≥36.6 / Lightning Z≈30..45を完全回避)
CRADLE_TRAY_W = IPHONE_W + 2.0 * CRADLE_END_WALL_T  # 154.4mm (X=-77.2..+77.2mm, 左右エンド壁一体)
CRADLE_TRAY_BOTTOM_Z = -1.6  # ボタン逃げ溝下も2.0mm(10層)肉厚を確保
CRADLE_FRONT_LIP_W = 70.0
CRADLE_HOOK_W = 34.0         # X=-23..+11mm (上辺サイドボタン X≈+15.3..+31.3mm と完全非接触)
CRADLE_HOOK_X = -6.0
CRADLE_BUTTON_RELIEF = (6.0, 50.0, 1.6)  # 下辺マナー/音量ボタン帯 (X≈+9..+48mm) に1.6mm逃げ溝

# 水平 ToF センサー (GY-VL53L0XV2: 基板実寸 13.3×10.5mm) 窓 & 落とし込みポケット
TOF_WIN_W = 14.0
TOF_WIN_H = 10.0
TOF_WIN_Z = 26.0
HORIZ_TOF_PCB_X = 14.0       # 基板落とし込みポケット X 内幅
HORIZ_TOF_PCB_Y = 3.6        # 基板落とし込みポケット Y 内厚 (2.5mm基板＋裏はんだ余裕)
HORIZ_TOF_WALL_T = 2.4       # ポケット側壁・背壁厚 (0.4mm×6ライン)
HORIZ_TOF_POCKET_H = 12.0    # ポケット高さ (Z=20.4..32.4mm)

# 玄関段差防止・下向き ToF センサー (GY-VL53L0XV2 × 2, 基板実寸 13.3×10.5mm)
CLIFF_TOF_X = 28.0           # +X 側配置（スキッド/キャスター/背面SWと完全非干渉）
CLIFF_TOF_Y = 70.0           # 前(+70) / 後(-70)
CLIFF_TOF_Z = 24.0           # センサー受光面高さ（床まで 24.0 + 16.0 = 40.0mm）
CLIFF_PCB_X = 14.0           # 基板落とし込みポケット X 幅
CLIFF_PCB_Y = 11.4           # 基板落とし込みポケット Y 幅
CLIFF_APERTURE = 14.0        # 底面 Z=0 光学貫通窓（25° FoV 錐体を完全包含）
CLIFF_SHELF_X = 10.8         # 受け棚間の X 開口幅（片側 1.6mm 受け棚・45°セルフサポート）
CLIFF_WALL_T = 2.8           # ホルダ外壁厚 (0.4mm × 7ライン)
CLIFF_HOLDER_H = 29.0        # ホルダ総高さ（ポケット深さ 5.0mm、上蓋リップ非干渉）

# 背面電源スイッチ (ミヤマ DS-850K-S-ON-K: 公称パネル穴 13.0×19.2mm + PETG収縮余裕 0.4mm)
SW_CUT_W = 13.4
SW_CUT_H = 19.6
SW_OFFSET_X = -28.0
SW_CENTER_Z = 26.0

# M3 ネジ / ヒートセットインサート (外径5.0mm × 長さ4.0mm 用)
M3_CLEAR_D = 3.4
M3_INSERT_D = 4.6
M3_INSERT_DEPTH = 5.0
M3_HEAD_D = 6.2

# ボス・基板棚配置
LID_BOLT_ANGLES = (35.0, 90.0, 145.0, 215.0, 270.0, 325.0)
LID_BOLT_R = RADIUS - 11.0                        # 83.0mm
CRADLE_BOLT_POS = ((-22.0, -14.0), (22.0, -14.0), (-22.0, 14.0), (22.0, 14.0))
PCB_SHELF_Z = FLOOR_T + BATTERY_H + 3.0           # 22.5mm

# 設計不変条件チェック
assert GROUND_DROP >= CASTER_H, "CASTER_H exceeds GROUND_DROP"
assert WHEEL_INNER_X - TT_T > BATTERY_W / 2.0 + 3.0, "TT motor collides with battery retainer"


def build_bottom_chassis():
    """下部シャーシ（Z=0 完全フラット・サポート不要）を生成する。"""
    tt_center_x = WHEEL_INNER_X - TT_T / 2.0
    tt_center_y = (TT_FRONT_OVERHANG - TT_REAR_OVERHANG) / 2.0  # -23.75mm
    tt_bottom_z = TT_SHAFT_Z - TT_H / 2.0

    with BuildPart() as part:
        # 1. 外殻シリンダー + Z=0 外周45°面取り（ホイール切り抜き前に面取り）
        Cylinder(radius=RADIUS, height=BASE_H, align=(Align.CENTER, Align.CENTER, Align.MIN))
        bottom_outer_edges = part.edges().filter_by(lambda e: abs(e.center().Z) < 0.01)
        chamfer(bottom_outer_edges, length=RIM_CHAMFER)

        # 2. 内部くり抜き (Z = FLOOR_T .. BASE_H)
        with Locations((0, 0, FLOOR_T)):
            Cylinder(
                radius=RADIUS - WALL_T,
                height=BASE_H - FLOOR_T + 1.0,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 3. オープントップ式・左右ホイールハウス切り抜き (Z=0..BASE_H、宙浮きブリッジなし)
        wheel_cut_w = RADIUS - WHEEL_OUTER_WALL + 2.0
        wheel_cut_cx = WHEEL_OUTER_WALL + wheel_cut_w / 2.0 - 0.1
        for sx in (-1.0, 1.0):
            with Locations((sx * wheel_cut_cx, 0.0, -0.5)):
                Box(
                    wheel_cut_w,
                    WHEEL_WELL_HALF_Y * 2.0,
                    BASE_H + 1.5,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

        # 4. 前後ホイールハウス泥除け隔壁 (外筒 R=RADIUS の内側に収まるよう交差クリップ)
        bh_w = RADIUS - WHEEL_INNER_X
        bh_cx = WHEEL_INNER_X + bh_w / 2.0
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                bh_y = sy * (WHEEL_WELL_HALF_Y + BULKHEAD_T / 2.0)
                with BuildPart(mode=Mode.PRIVATE) as bh:
                    with Locations((sx * bh_cx, bh_y, FLOOR_T)):
                        Box(bh_w + 1.0, BULKHEAD_T, BASE_H - FLOOR_T,
                            align=(Align.CENTER, Align.CENTER, Align.MIN))
                    Cylinder(radius=RADIUS - 0.2, height=BASE_H,
                             align=(Align.CENTER, Align.CENTER, Align.MIN),
                             mode=Mode.INTERSECT)
                add(bh.part)

        # 5. 左右ホイールハウス内壁 (|X| = 61.0..64.2mm) ＋ 各種取付穴
        wall_len = WHEEL_WELL_HALF_Y * 2.0 + BULKHEAD_T * 2.0
        wall_cx = WHEEL_INNER_X + WHEEL_WALL_T / 2.0
        for sx in (-1.0, 1.0):
            with BuildPart(mode=Mode.PRIVATE) as w_wall:
                with Locations((sx * wall_cx, 0.0, 0.0)):
                    Box(WHEEL_WALL_T, wall_len, BASE_H,
                        align=(Align.CENTER, Align.CENTER, Align.MIN))
                # 車軸貫通穴 (Y=0, Z=TT_SHAFT_Z)
                with Locations((sx * wall_cx, 0.0, TT_SHAFT_Z)):
                    Cylinder(
                        radius=6.0,
                        height=WHEEL_WALL_T + 4.0,
                        rotation=(0, 90, 0),
                        align=(Align.CENTER, Align.CENTER, Align.CENTER),
                        mode=Mode.SUBTRACT,
                    )
                # TT モーター側面位置決めボス逃げ穴 (Y = -11.0, Z = TT_SHAFT_Z)
                with Locations((sx * wall_cx, TT_MOUNT_NUB_Y, TT_SHAFT_Z)):
                    Cylinder(
                        radius=TT_MOUNT_NUB_D / 2.0,
                        height=WHEEL_WALL_T + 4.0,
                        rotation=(0, 90, 0),
                        align=(Align.CENTER, Align.CENTER, Align.CENTER),
                        mode=Mode.SUBTRACT,
                    )
                # TT モーター M3 縦2穴長穴 (Y = -20.6 ± 2.5mm, Z = TT_SHAFT_Z ± 8.75mm)
                # タイヤ内面とのボルト頭干渉を防ぐため、ホイール側壁面に 1.4mm 座ぐり逃げを追加
                for sz in (-1.0, 1.0):
                    slot_z = TT_SHAFT_Z + sz * (TT_MOUNT_Z_PITCH / 2.0)
                    with Locations(Plane(origin=(sx * wall_cx, TT_MOUNT_Y, slot_z),
                                         x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                        with BuildSketch():
                            SlotOverall(8.0, M3_CLEAR_D)
                        extrude(amount=WHEEL_WALL_T + 4.0, both=True, mode=Mode.SUBTRACT)
                    cb_x = sx * (WHEEL_OUTER_WALL - TT_BOLT_COUNTERBORE_DEPTH / 2.0 + 0.2)
                    with Locations(Plane(origin=(cb_x, TT_MOUNT_Y, slot_z),
                                         x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                        with BuildSketch():
                            SlotOverall(11.2, TT_BOLT_COUNTERBORE_D)
                        extrude(
                            amount=(TT_BOLT_COUNTERBORE_DEPTH + 0.4) / 2.0,
                            both=True,
                            mode=Mode.SUBTRACT,
                        )
            add(w_wall.part)

            # TT モーター底面サドル（非対称長手配置）＋ 内側ガイドリブ
            if tt_bottom_z > FLOOR_T:
                with Locations((sx * tt_center_x, tt_center_y, FLOOR_T)):
                    Box(
                        TT_T + 0.8,
                        TT_L,
                        tt_bottom_z - FLOOR_T,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )
            for dy in (-28.0, 2.0):
                with Locations((sx * (WHEEL_INNER_X - TT_T - 1.5), dy, FLOOR_T)):
                    Box(3.0, 10.0, 13.0, align=(Align.CENTER, Align.CENTER, Align.MIN))

        # 6. モバイルバッテリー保持 L字ポスト ＋ 95×72mm 基板受け 45°面取り棚
        post_w = 16.0
        post_x_len = 20.0            # X側壁を |Y|=41..61mm まで延ばし基板受け棚を100%支持
        post_t = 3.0
        post_h = 11.0
        shelf_len = 10.0             # |Y|=41.5..51.5mm（ストッパー突起 48..51mm も100%着地）
        shelf_in = 3.2
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                cx = sx * (BATTERY_W / 2.0)
                cy = BATTERY_OFFSET_Y + sy * (BATTERY_L / 2.0)
                # X側コーナー壁 (高さ PCB_SHELF_Z + 3.0, |Y|=41..61mm)
                with Locations((cx + sx * post_t / 2.0, cy - sy * (post_x_len / 2.0 - post_t), FLOOR_T)):
                    Box(
                        post_t,
                        post_x_len,
                        PCB_SHELF_Z - FLOOR_T + 3.0,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )
                # Y側コーナー爪
                with Locations((cx - sx * (post_w / 2.0 - post_t), cy + sy * post_t / 2.0, FLOOR_T)):
                    Box(post_w, post_t, post_h, align=(Align.CENTER, Align.CENTER, Align.MIN))

                # 45°サポート不要の基板受け棚 (断面 Polygon -> extrude でクリーン造形)
                shelf_y = cy - sy * 11.5
                x_wall = cx + sx * 0.4
                x_tip = cx - sx * shelf_in
                pts = [
                    (x_wall, PCB_SHELF_Z - 3.6),
                    (x_tip, PCB_SHELF_Z - 0.8),
                    (x_tip, PCB_SHELF_Z),
                    (x_wall, PCB_SHELF_Z),
                ]
                with BuildPart(mode=Mode.PRIVATE) as shelf:
                    with BuildSketch(Plane(origin=(0, shelf_y, 0), x_dir=(1, 0, 0), z_dir=(0, -1, 0))):
                        Polygon(*pts)
                    extrude(amount=shelf_len / 2.0, both=True)
                add(shelf.part)

                # Y方向 位置決めストッパー突起 (|Y|=48..51mm)
                with Locations((cx - sx * 1.5, sy * 49.5, PCB_SHELF_Z)):
                    Box(3.0, 3.0, 3.2, align=(Align.CENTER, Align.CENTER, Align.MIN))

        # 7. 前後 水平 VL53L0X (13.3×10.5mm) 窓 & 45°セルフサポート落とし込み Uポケット
        pocket_outer_w = HORIZ_TOF_PCB_X + 2.0 * HORIZ_TOF_WALL_T  # 18.8mm
        pocket_depth_y = HORIZ_TOF_PCB_Y + HORIZ_TOF_WALL_T        # 6.0mm
        pocket_bottom_z = TOF_WIN_Z - 5.6                          # 20.4mm
        pocket_top_z = pocket_bottom_z + HORIZ_TOF_POCKET_H        # 32.4mm
        wall_inner_r = RADIUS - WALL_T                             # 91.2mm
        for sy in (1.0, -1.0):
            # 外壁側 14×10mm 光学窓くり抜き
            with Locations((0.0, sy * (RADIUS - WALL_T / 2.0), TOF_WIN_Z)):
                Box(
                    TOF_WIN_W,
                    WALL_T + 10.0,
                    TOF_WIN_H,
                    align=(Align.CENTER, Align.CENTER, Align.CENTER),
                    mode=Mode.SUBTRACT,
                )
            # 内壁から 45° テーパーで立ち上がるサポート不要ポケット本体 (内壁に重ねて一体化)
            y_wall = sy * (wall_inner_r + 0.6)
            y_in = sy * (wall_inner_r - pocket_depth_y)
            pts = [
                (y_wall, pocket_bottom_z - pocket_depth_y - 2.0),
                (y_in, pocket_bottom_z - 2.0),
                (y_in, pocket_top_z),
                (y_wall, pocket_top_z),
            ]
            with BuildPart(mode=Mode.PRIVATE) as h_pocket:
                with BuildSketch(Plane(origin=(0, 0, 0), x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                    Polygon(*pts)
                extrude(amount=pocket_outer_w / 2.0, both=True)
                # 外筒 R=RADIUS-0.2 の内側へクリップ
                Cylinder(
                    radius=RADIUS - 0.2,
                    height=BASE_H,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.INTERSECT,
                )
            add(h_pocket.part)
            # 基板落とし込みキャビティ (14.0 × 3.6mm, Z = pocket_bottom_z .. pocket_top_z + 1)
            cav_y = sy * (wall_inner_r - HORIZ_TOF_PCB_Y / 2.0 + 0.1)
            with Locations((0.0, cav_y, pocket_bottom_z)):
                Box(
                    HORIZ_TOF_PCB_X,
                    HORIZ_TOF_PCB_Y + 0.4,
                    HORIZ_TOF_POCKET_H + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )
            # 背面 5 線リボン引き出しスリット (幅 6.4mm)
            slit_y = sy * (wall_inner_r - HORIZ_TOF_PCB_Y - HORIZ_TOF_WALL_T / 2.0)
            with Locations((0.0, slit_y, pocket_bottom_z + 2.0)):
                Box(
                    6.4,
                    HORIZ_TOF_WALL_T + 2.0,
                    HORIZ_TOF_POCKET_H,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

        # 8. 背面電源ロッカースイッチ穴 (ミヤマ DS-850K-S-ON-K: 公称 13.0×19.2mm + 0.4mm余裕)
        with Locations((SW_OFFSET_X, -(RADIUS - WALL_T / 2.0), SW_CENTER_Z)):
            Box(
                SW_CUT_W,
                WALL_T + 10.0,
                SW_CUT_H,
                align=(Align.CENTER, Align.CENTER, Align.CENTER),
                mode=Mode.SUBTRACT,
            )

        # 9. 底面: タミヤ ボールキャスター 70144 (20×20mm 4穴) & 前部スキッド M3 貫通穴
        caster_pts = [(dx, CASTER_OFFSET_Y + dy) for dx in (-10.0, 10.0) for dy in (-10.0, 10.0)]
        skid_pts = [(dx, SKID_OFFSET_Y) for dx in (-10.0, 10.0)]
        with Locations(*[(px, py, -0.5) for px, py in caster_pts + skid_pts]):
            Cylinder(
                radius=M3_CLEAR_D / 2.0,
                height=FLOOR_T + 1.0,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 10. 上蓋固定用 M3 インサートボス (外周6箇所)
        for ang in LID_BOLT_ANGLES:
            rad = math.radians(ang)
            bx = LID_BOLT_R * math.cos(rad)
            by = LID_BOLT_R * math.sin(rad)
            with Locations((bx, by, FLOOR_T)):
                Cylinder(
                    radius=4.8,
                    height=BASE_H - FLOOR_T,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
            with Locations((bx, by, BASE_H - M3_INSERT_DEPTH)):
                Cylinder(
                    radius=M3_INSERT_D / 2.0,
                    height=M3_INSERT_DEPTH + 0.5,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

        # 11. 玄関段差防止・下向き VL53L0X ホルダ & 45°セルフサポート光学覗き窓 (前・後 2箇所)
        holder_outer = CLIFF_APERTURE + 2.0 * CLIFF_WALL_T
        with BuildPart(mode=Mode.PRIVATE) as cliff_cut_part:
            with Locations((0.0, 0.0, -0.5)):
                Box(
                    CLIFF_APERTURE,
                    CLIFF_APERTURE,
                    (CLIFF_TOF_Z - 1.58) + 0.5,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
            with BuildPart():
                with BuildSketch(Plane.XY.offset(CLIFF_TOF_Z - 1.6)):
                    Rectangle(CLIFF_APERTURE, CLIFF_APERTURE)
                with BuildSketch(Plane.XY.offset(CLIFF_TOF_Z)):
                    Rectangle(CLIFF_SHELF_X, CLIFF_PCB_Y)
                loft()
            with Locations((0.0, 0.0, CLIFF_TOF_Z - 0.02)):
                Box(
                    CLIFF_PCB_X,
                    CLIFF_PCB_Y,
                    CLIFF_HOLDER_H - CLIFF_TOF_Z + 1.02,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
        cliff_cut_solid = cliff_cut_part.part

        for sy in (1.0, -1.0):
            cy = sy * CLIFF_TOF_Y
            with Locations((CLIFF_TOF_X, cy, FLOOR_T)):
                Box(
                    holder_outer,
                    holder_outer,
                    CLIFF_HOLDER_H - FLOOR_T,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
            add(cliff_cut_solid.translate((CLIFF_TOF_X, cy, 0.0)), mode=Mode.SUBTRACT)

    return part.part


def build_top_cover():
    """
    上部カバーを生成する（Z=0 が印刷用のテクスチャードPEI密着天面となる反転姿勢）。
    外周6穴には水平ブリッジ不要の 45° セルフサポート座ぐりを実装。
    """
    lip_outer_r = RADIUS - WALL_T - PETG_CLEARANCE
    lip_inner_r = lip_outer_r - LID_LIP_T
    lip_clear_y = WHEEL_WELL_HALF_Y + BULKHEAD_T + 2.0

    with BuildPart() as part:
        # 1. メイン天板 (Z = 0..TOP_H) + Z=0 天面外周面取り
        Cylinder(radius=RADIUS, height=TOP_H, align=(Align.CENTER, Align.CENTER, Align.MIN))
        bottom_outer_edges = part.edges().filter_by(lambda e: abs(e.center().Z) < 0.01)
        chamfer(bottom_outer_edges, length=RIM_CHAMFER)

        # 2. 内側位置決めリップ (Z = TOP_H .. TOP_H + LID_LIP_H)
        #    タイヤ切り欠き帯 (|Y| <= lip_clear_y) 及びボス位置を切り抜いて完全無干渉化
        with BuildPart(mode=Mode.PRIVATE) as lip:
            with Locations((0, 0, TOP_H)):
                Cylinder(radius=lip_outer_r, height=LID_LIP_H,
                         align=(Align.CENTER, Align.CENTER, Align.MIN))
                Cylinder(radius=lip_inner_r, height=LID_LIP_H + 0.5,
                         align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
            with Locations((0, 0, TOP_H - 0.1)):
                Box(RADIUS * 2.2, lip_clear_y * 2.0, LID_LIP_H + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
            for ang in LID_BOLT_ANGLES:
                rad = math.radians(ang)
                bx = LID_BOLT_R * math.cos(rad)
                by = LID_BOLT_R * math.sin(rad)
                with Locations((bx, by, TOP_H - 0.1)):
                    Cylinder(radius=6.0, height=LID_LIP_H + 1.0,
                             align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
        add(lip.part)

        # 3. 外周 M3 固定穴 6箇所 (Z=0 側から 45° セルフサポート座ぐり)
        #    反転して印刷するため Y座標符号に注意しつつ、組立時 +Z(上側) から見ると
        #    回転軸を X (または Y) まわり180°にしても XY 対称 (90, 270, ±35) の場合は同型だが、
        #    厳密に反転座標 (x, -y) と組立座標が一致するよう X軸180°反転設計とする。
        #    ここでは「印刷時の形状＝X軸180°反転後の姿」として各穴位置も Y を反転定義する。
        for ang in LID_BOLT_ANGLES:
            rad = math.radians(ang)
            bx = LID_BOLT_R * math.cos(rad)
            by = -LID_BOLT_R * math.sin(rad)  # 組立時に Rot(X=180°) で戻すため -Y
            # Z=0..1.2: ネジ頭ポケット (Ø6.2)
            with Locations((bx, by, -0.2)):
                Cylinder(radius=M3_HEAD_D / 2.0, height=1.4,
                         align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
            # Z=1.2..2.6: 45°テーパー円錐 (R=3.1 -> R=1.7, 高さ 1.4mm = ΔR)
            with Locations((bx, by, 1.2)):
                Cone(bottom_radius=M3_HEAD_D / 2.0, top_radius=M3_CLEAR_D / 2.0, height=1.4,
                     align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
            # Z=2.6..TOP_H: 貫通穴 (Ø3.4)
            with Locations((bx, by, 2.5)):
                Cylinder(radius=M3_CLEAR_D / 2.0, height=TOP_H - 2.0,
                         align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)

        # 4. クレードル固定用 M3 貫通穴 4箇所
        with Locations(*[(px, -py, -0.5) for px, py in CRADLE_BOLT_POS]):
            Cylinder(radius=M3_CLEAR_D / 2.0, height=TOP_H + 1.0,
                     align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)

        # 5. L字 Lightning ケーブル配線スリット (組立時 -X 左側, Y=-10 -> 印刷時 Y=+10)
        with BuildSketch(Plane(origin=(-47.0, 10.0, -0.5))):
            SlotOverall(22.0, 12.0)
        extrude(amount=TOP_H + LID_LIP_H + 1.0, mode=Mode.SUBTRACT)

        # 6. 放熱スリット 5本 (組立時 -Y 後方 -> 印刷時 +Y 側, Z=0..TOP_H)
        for dx in (-30.0, -15.0, 0.0, 15.0, 30.0):
            with BuildSketch(Plane(origin=(dx, 44.0, -0.5))):
                SlotOverall(18.0, 4.4, rotation=90)
            extrude(amount=TOP_H + LID_LIP_H + 1.0, mode=Mode.SUBTRACT)

    return part.part


def build_iphone_cradle():
    """iPhone 12 Pro クレードル（18°上向き傾斜・背面3眼+LiDAR完全露出・45°補強ガセット）を生成する。"""
    ph = IPHONE_H
    pt = IPHONE_T
    clamp_w = CRADLE_CLAMP_W
    tray_w = CRADLE_TRAY_W
    tray_bottom_z = CRADLE_TRAY_BOTTOM_Z
    front_lip_w = CRADLE_FRONT_LIP_W
    hook_w = CRADLE_HOOK_W
    hook_x = CRADLE_HOOK_X
    x_min, x_max, relief_depth = CRADLE_BUTTON_RELIEF

    back_t = 5.2
    rail_h = ph + 8.0
    flange_h = 8.0
    tilt_loc = Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG)

    # 18° 傾斜ヘッド部は親 BuildPart の外で組み上げ、二重追加を防ぐ
    with BuildPart() as head:
        # 背面支柱 (local Y = -pt/2 - back_t .. -pt/2, Z = 0..rail_h)
        with BuildSketch(Plane.XZ.offset(-(-pt / 2.0 - back_t / 2.0))):
            with Locations((0.0, rail_h / 2.0)):
                RectangleRounded(clamp_w, rail_h, radius=3.0)
        extrude(amount=back_t / 2.0, both=True)

        # 八角形 (上下45°テーパー) 冷却窓で水平ブリッジ垂れ回避
        w_half = 13.0
        h_half = 16.0
        c_cut = 5.0
        win_pts = [
            (-w_half + c_cut, h_half), (w_half - c_cut, h_half),
            (w_half, h_half - c_cut), (w_half, -h_half + c_cut),
            (w_half - c_cut, -h_half), (-w_half + c_cut, -h_half),
            (-w_half, -h_half + c_cut), (-w_half, h_half - c_cut),
        ]
        with BuildSketch(Plane.XZ.offset(-(-pt / 2.0 - back_t / 2.0))):
            with Locations((0.0, rail_h / 2.0 + 4.0)):
                Polygon(*win_pts)
        extrude(amount=back_t + 2.0, both=True, mode=Mode.SUBTRACT)

        # 下受けトレイ U字断面 (local Z = tray_bottom_z..+9, Y = -(pt+10)/2..+(pt+10)/2)
        # 左右端 (|X| = IPHONE_W/2 .. CRADLE_TRAY_W/2) に X方向脱落防止エンドストッパーを一体造形
        tray_h = 9.0 - tray_bottom_z
        tray_center_z = (tray_bottom_z + 9.0) / 2.0
        with Locations((0.0, 0.0, tray_center_z)):
            Box(tray_w, pt + 10.0, tray_h, align=(Align.CENTER, Align.CENTER, Align.CENTER))
        # 左右エンドストッパー壁 (Z = tray_bottom_z .. CRADLE_END_WALL_H=24.0mm)
        # +X側: 背面カメラバンプ (Z>=36.6) を完全回避 / -X側: L字Lightning (Z≈30..45) を完全回避
        end_wall_cx = IPHONE_W / 2.0 + CRADLE_END_WALL_T / 2.0
        end_wall_depth_y = pt + 7.2
        end_wall_h = CRADLE_END_WALL_H - tray_bottom_z
        for sx in (-1.0, 1.0):
            with Locations((sx * end_wall_cx, 0.0, tray_bottom_z)):
                Box(
                    CRADLE_END_WALL_T,
                    end_wall_depth_y,
                    end_wall_h,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
        # iPhone 本体幅 (IPHONE_W=148.0mm) のみくり抜くことで左右 3.2mm エンド壁を確実に残す
        with Locations((0.0, 0.0, 2.0)):
            Box(IPHONE_W, pt, 24.0, align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
        with Locations(((x_min + x_max) / 2.0, 0.0, 2.0 - relief_depth)):
            Box(
                x_max - x_min,
                pt,
                relief_depth + 0.4,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 前面保持リップ（下部）
        with Locations((0.0, pt / 2.0 + 2.1, 8.0)):
            Box(front_lip_w, 4.2, 12.0, align=(Align.CENTER, Align.CENTER, Align.CENTER))

        # 上部脱落防止スナップフック（背面支柱 top Z=rail_h と確実にオーバーラップ接合）
        with Locations((hook_x, 0.0, rail_h - 1.5)):
            Box(hook_w, pt + back_t + 4.0, 5.0, align=(Align.CENTER, Align.CENTER, Align.CENTER))
        with Locations((hook_x, pt / 2.0 + 2.4, rail_h - 4.5)):
            Box(hook_w, 3.6, 7.0, align=(Align.CENTER, Align.CENTER, Align.CENTER))

    with BuildPart() as part:
        # 1. 台座フランジ (Z = 0..8mm)
        with BuildSketch(Plane.XY):
            RectangleRounded(58.0, 42.0, radius=7.0)
        extrude(amount=flange_h)
        bottom_edges = part.edges().filter_by(lambda e: abs(e.center().Z) < 0.01)
        chamfer(bottom_edges, length=0.8)

        # 2. 18° 傾斜ヘッドを配置
        add(head.part.moved(tilt_loc))

        # 3. 45° 補強ガセット（背面側から支柱下部をフランジへ繋ぎ、前トレイ下も支持）
        with BuildPart(mode=Mode.PRIVATE) as gusset:
            with BuildSketch(Plane.YZ):
                Polygon(
                    (-18.0, 5.0),
                    (10.0, 5.0),
                    (7.5, 8.2),
                    (-12.5, 22.0),
                    (-17.5, 22.0),
                )
            extrude(amount=24.0, both=True)
        add(gusset.part)

        # 4. iPhone 挿入空間のクリアランス確保（フランジ/ガセットとの干渉を完全に除去、左右エンド壁は保持）
        with Locations(tilt_loc * Pos(0.0, 0.0, 2.0)):
            Box(
                IPHONE_W,
                pt,
                ph,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )
        with Locations(tilt_loc * Pos((x_min + x_max) / 2.0, 0.0, 2.0 - relief_depth)):
            Box(
                x_max - x_min,
                pt,
                relief_depth + 0.4,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 5. 外周エッジの安全面取り/フィレット（iPhoneに当たる箇所・角を優しく）
        sharp_top_edges = part.edges().filter_by(
            lambda e: e.center().Z > rail_h - 4.0 and e.length > 8.0
        )
        if sharp_top_edges:
            try:
                fillet(sharp_top_edges, radius=1.0)
            except Exception:
                pass

        # 6. 底面 Z < 0 のはみ出しをフラット切除し、底面 M3 ヒートセットインサート穴 4箇所を開口
        with Locations((0.0, 0.0, 0.0)):
            Box(200.0, 200.0, 20.0, align=(Align.CENTER, Align.CENTER, Align.MAX), mode=Mode.SUBTRACT)
        with Locations(*[(px, py, -0.5) for px, py in CRADLE_BOLT_POS]):
            Cylinder(
                radius=M3_INSERT_D / 2.0,
                height=M3_INSERT_DEPTH + 0.5,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

    return part.part


def build_bottom_hardware():
    """底面パーツ（前部 1mm 浮かせスキッド＋必要時キャスタースペーサー）を生成する。"""
    dome_r = 4.0
    body_h = max(1.0, SKID_H - dome_r)  # 11.0mm

    with BuildPart() as part:
        # フランジ＋スキッド柱
        with BuildSketch(Plane.XY):
            SlotOverall(32.0, 12.0)
        extrude(amount=body_h)
        bottom_edges = part.edges().filter_by(lambda e: abs(e.center().Z) < 0.01)
        chamfer(bottom_edges, length=0.8)

        # 滑らかな丸型カプセル先端 (最頂部 Z = body_h + dome_r = SKID_H = 15.0mm)
        with Locations((0, 0, body_h)):
            Cylinder(
                radius=dome_r,
                height=18.0,
                rotation=(0, 90, 0),
                align=(Align.CENTER, Align.CENTER, Align.CENTER),
            )
            for sx in (-9.0, 9.0):
                with Locations((sx, 0, 0)):
                    Sphere(radius=dome_r)

        # 底面 Z=0 側から M3 インサート穴×2
        with Locations((-10.0, 0.0, -0.5), (10.0, 0.0, -0.5)):
            Cylinder(
                radius=M3_INSERT_D / 2.0,
                height=M3_INSERT_DEPTH + 0.5,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # キャスター高さ調整が必要な場合のみスペーサーも隣に配置
        if CASTER_SPACER_H > 0.2:
            with BuildSketch(Plane(origin=(0.0, -30.0, 0.0))):
                RectangleRounded(28.0, 28.0, radius=4.0)
            extrude(amount=CASTER_SPACER_H)
            with Locations(*[(dx, -30.0 + dy, -0.5) for dx in (-10.0, 10.0) for dy in (-10.0, 10.0)]):
                Cylinder(
                    radius=M3_CLEAR_D / 2.0,
                    height=CASTER_SPACER_H + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

    return part.part


def export_all_steps(out_dir: str | None = None) -> dict[str, str]:
    """全パーツ（4 STEP）を構築し、STEP ファイルとして保存する。"""
    target_dir = out_dir or os.path.dirname(os.path.abspath(__file__))
    os.makedirs(target_dir, exist_ok=True)

    parts = {
        "ai_bot_bottom.step": build_bottom_chassis(),
        "ai_bot_top.step": build_top_cover(),
        "ai_bot_cradle.step": build_iphone_cradle(),
        "ai_bot_hardware.step": build_bottom_hardware(),
    }
    exported = {}
    for filename, solid in parts.items():
        path = os.path.join(target_dir, filename)
        export_step(solid, path)
        exported[filename] = path
        print(f"Exported: {filename} (bbox Z: {solid.bounding_box().min.Z:.2f} .. {solid.bounding_box().max.Z:.2f} mm)")

    # VS Code OCP Viewer 上で実行された場合のみアセンブリ状態を表示
    if os.environ.get("TERM_PROGRAM") == "vscode":
        show_object(parts["ai_bot_bottom.step"], name="bottom_chassis", options={"color": (245, 239, 224)})
        top_assembled = parts["ai_bot_top.step"].moved(Plane.XY.location * Rot(X=180) * Plane(origin=(0, 0, -(BASE_H + TOP_H))).location)
        show_object(top_assembled, name="top_cover", options={"color": (250, 246, 236)})
        cradle_assembled = parts["ai_bot_cradle.step"].translate((0, 0, BASE_H + TOP_H))
        show_object(cradle_assembled, name="iphone_cradle", options={"color": (250, 246, 236)})
    return exported


if __name__ == "__main__":
    export_all_steps()
