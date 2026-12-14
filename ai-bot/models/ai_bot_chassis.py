"""
AI Bot — iPhone 12 Pro × 2WD Round Chassis (build123d Parametric Model)

設計要件:
    - iPhone 12 Pro を顔兼マルチセンサー（前面カメラ=顔認識 / 背面3眼+LiDAR=周囲認識・深度）として
      搭載する直径188mmの安全丸型バンパー 2WD 自律コンパニオンロボット用シャーシ一式。
    - 下部シャーシ・上部カバー・ドロップイン式クレードル・任意後付けやわらかトップクリップ・底面スキッドの 5 パーツを生成する
      (ai_bot_bottom.step, ai_bot_top.step, ai_bot_cradle.step, ai_bot_cradle_clip.step, ai_bot_hardware.step)。
    - iPhone 12 Pro クレードルは実測 (147.0×72.4×8.3mm 保護ガラス貼付) 準拠のドロップイン式（一体上フックを撤去し、
      横幅 148.0mm 維持・厚み内寸 9.4mm・左右エンドストッパー＋前面 L 字ガイド [高さ 26mm: 背面3眼+LiDARバンプ
      Z>=36.6・L字Lightning Z≈30..45・OLED表示領域を完全回避]・背面ソフト板バネ・下辺マナー/音量ボタン逃げ溝 1.6mm）。
      任意で横向き印刷の別体やわらかトップクリップ (ai_bot_cradle_clip.step) を背面 M3 ネジ 1 本で高さ調整後付け可能。
    - 下部シャーシは BASE_H=58mm（基板棚上 35.5mm 確保）・TTモーター実物ノギス計測準拠（前部突起込み 20.4mm /
      後部シリコンバンド＋左右フック込み 22.1mm 逃げ凹み＆45°ティアドロップ穴）・丸耳付き実物 GY-VL53L0XV2
      (25.0×11.8mm) 4個対応カードスロット＆耳受けホルダ・45°上部ガセットM3ボスを一体化し、Bambu Studio警告ゼロ。
    - 座標系（右手系・組立時基準）:
        +X : ロボット右側（画面側から見て左＝ノッチ側）
        -X : ロボット左側（画面側から見て右＝L字Lightning側）
        +Y : ロボット前面（画面側 / Front VL53L0X / 前部1mm浮きスキッド）
        -Y : ロボット背面（背面超広角カメラ側 / Rear VL53L0X / タミヤ70144キャスター / 電源SW）
        +Z : 上方向
    - 全4パーツを Bambu Lab P2S（256×256mm ビルドプレート）で単一印刷でき、
      下部シャーシ・上部カバー・底面スキッドは Z=0 完全フラット配置によりサポート不要（スライサー警告ゼロ）。
      上部カバーは天面を Z=0（テクスチャードPEIプレート密着側）へ事前反転済みで、
      外周M3固定穴にもブリッジ不要の45°セルフサポート座ぐりを採用。
    - OpenSCAD v1.0 からの全面刷新点:
      1) build123d による B-Rep STEP 出力（Bambu Studio / Autodesk Fusion へ無劣化取込）。
      2) ホイールハウス上部開放＆前後泥除け隔壁により 73mm 宙浮きブリッジを撤廃し、防塵性と剛性を両立。
      3) MERCURY TT ギヤードモーター (118271) の実物ノギス計測準拠マウント（上下17.5mmピッチ M3ティアドロップ長穴＋
         位置決めボス逃げ＋後部 22.1mm シリコンバンド＆フック 2.0mm 逃げ凹み＋赤黒配線干渉回避上部ガセットボス）。
      4) 上部カバー内縁嵌合リップ（PETGクリアランス 0.35mm）のホイールハウス・ボス干渉逃がし。
      5) クレードル下部の 45° 補強ガセット＋上下 45° 尖頭六角放熱窓＋導入スロープ付きフック＋背面3眼・LiDAR完全露出。
      6) 左右丸耳付き GY-VL53L0XV2 (25.0×11.8mm) ×4 対応の前後水平カードスロット（45°ペンタゴン窓）および
         下向き段差防止耳受けホルダ×2（前: +70.5mm / 後: -70.5mm, X=+31mm, Z=24mm受光面で床距離40mm）。
    - 詳細は同ディレクトリの README.md を参照。

推奨フィラメント:
    - PETG（通常または半透明 PETG。耐熱性・靭性に優れ、内蔵バッテリーやESP32の発熱・子ども向けの衝撃に強いため推奨）
    - 室内試作のみなら PLA でも出力可能だが、熱変形・フック靭性の観点から PETG を推奨。

推奨スライサー設定:
    - プリンター (Printer): Bambu Lab P2S
    - ノズル径 (Nozzle diameter): 0.4mm
    - 積層ピッチ (Layer height): 0.20mm (Standard)
    - 壁面生成器 (Wall generator): Arachne
    - ウォールループ数 (Wall loops): 4（約1.6mm厚、インサート圧入部・モーターマウントの高強度確保）
    - トップ / ボトムシェル層数 (Top / Bottom shell layers): 各 5層（1.0mm）
    - インフィル (Sparse infill): 15〜20% / ジャイロイド (Gyroid)（軽量・等方性強度）
    - サポート材 (Support):
        ・bottom / top / cradle_clip / hardware : 無効 (なし / Z=0 完全フラット造形・Bambu Studio 警告ゼロ)
        ・cradle : ツリーサポート (自動 / tree(auto)) ※ 左右張り出しトレイ底面のみ

印刷統計（Bambu Studio 実スライス値 — P2S / 0.4mmノズル / 0.20mmピッチ / Arachne / 4ウォール）:
    [Bambu PETG HF / 20% Gyroid (clip は 100% 直線)]
    - ai_bot_bottom.step: 印刷時間 約5時間27分（開始準備込 / 純造形 約5時間19分）、フィラメント使用量 225.01g（73.09m / 290層 / サポートなし）
    - ai_bot_top.step: 印刷時間 約2時間21分（開始準備込 / 純造形 約2時間14分）、フィラメント使用量 90.28g（29.32m / 34層 / サポートなし）
    - ai_bot_cradle.step: 印刷時間 約2時間19分（開始準備込 / 純造形 約2時間12分）、フィラメント使用量 53.11g（17.25m / 382層 / ツリーサポート有効）
    - ai_bot_hardware.step: 印刷時間 約21分（開始準備込 / 純造形 約14分）、フィラメント使用量 3.49g（1.13m / 75層 / サポートなし）
    - 必須4パーツ合計: 印刷時間 約10時間28分（開始準備込 / 純造形 約9時間59分）、フィラメント使用量 371.89g（120.79m）
    - [任意] ai_bot_cradle_clip.step: 印刷時間 約21分（純造形 約14分）、フィラメント使用量 2.11g（0.69m / 80層 / サポートなし）
    [Bambu PETG Translucent (半透明PETG) / 15% Gyroid (clip は 100% 直線)]
    - ai_bot_bottom.step: 約10時間2分（純造形 約9時間54分）・217.83g / ai_bot_top.step: 約3時間41分・84.69g /
      ai_bot_cradle.step: 約2時間50分・50.87g (tree(auto)) / ai_bot_hardware.step: 約19分・3.25g（必須4パーツ合計 356.64g）
    - [任意] ai_bot_cradle_clip.step: 約19分（純造形 約11分）・2.06g（サポートなし）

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
# ※ 実物ノギス計測:
#   - ギヤボックス前部: 本体幅 18.75mm / 白い副軸突起・位置決め丸ボス込み 20.4mm
#   - 後部モーター缶部 (Y≈-25..-60mm): 左右バンド掛けフック＋透明シリコンバンド込み最大幅 22.1mm (両側へ各約1.7mm突出＋外側赤黒配線)
TT_L = 70.5                  # 筐体本体長 (69.72mm + 余裕; 前端凸タブ +2.5mm は前方開放空間へ逃がす)
TT_FRONT_OVERHANG = 11.5     # 出力軸中心から筐体前端までの距離 (凸タブ先端は約 14.0mm)
TT_REAR_OVERHANG = 59.0      # 出力軸中心から後端までの距離 (シリコンバンド後端は約 -60.5mm)
TT_T = 20.8                  # 前部ギヤボックスガイド幅 (前部突起込み実測 20.4mm + 0.4mm余裕)
TT_REAR_STRAP_W = 22.1       # 後部フック＋透明シリコンバンド実測最大幅 (外側壁に2.0mm逃げ凹み＋上部ボス化で余裕確保)
TT_H = 23.0                  # モーター高さ (22.4mm + 余裕)
TT_SHAFT_Z = 16.5            # 底面 Z=0 からモーター出力軸中心までの高さ
TT_MOUNT_Y = -20.6           # 出力軸から M3 固定穴列までの後方距離
TT_MOUNT_Z_PITCH = 17.5      # 固定穴2箇所の上下ピッチ (SHAFT_Z ± 8.75mm)
TT_MOUNT_NUB_Y = -11.0       # ギヤボックス側面の位置決め丸ボス位置
TT_MOUNT_NUB_D = 5.4         # 位置決め丸ボス逃げ穴径
WHEEL_DIA = 65.0
WHEEL_W = 25.0
WHEEL_INNER_X = 61.6         # タイヤ外端 65.6+1.5+25=92.1mm < R=94.0mm でバンパー保護維持しつつ内側に22.9mm空間確保
WHEEL_OUTER_WALL = WHEEL_INNER_X + WHEEL_WALL_T   # 65.6mm
TT_BOLT_COUNTERBORE_D = 6.6  # M3なべねじ(5.5mm)/DIN912(5.5mm)頭逃げ長穴幅
TT_BOLT_COUNTERBORE_DEPTH = 1.4  # タイヤ側壁からの座ぐり深さ (残肉厚 2.6mm)
WHEEL_WELL_HALF_Y = 36.5     # ホイールハウスY半長 (開口Y長 73.0mm)
BULKHEAD_T = 2.8             # ホイールハウス前後泥除け隔壁厚

# タミヤ ボールキャスター ITEM 70144 (高さ16mm構成 = H2+H3: 正三角形3穴 ノギス実測 R=9.50mm / PCD 19.0mm / 1辺16.45mm) & 前部スキッド (1mm浮かせ)
CASTER_H = 16.0
CASTER_DIA = 26.0
CASTER_OFFSET_Y = -73.0
CASTER_BOLT_R = 9.50         # ノギス実測確定値 (2穴外端19.6mm / 内端13.3mm -> 1辺16.45mm, PCD 19.0mm, 120°等間隔)
CASTER_BOLT_ANGLES = (90.0, 210.0, 330.0)  # 前頂点(+Y)配置でリアToF下から離隔
CASTER_HOLE_D = 3.5          # M3通し穴 (実穴Ø3.15mmに対しPETG収縮＋3穴同時組付け余裕込)
SKID_OFFSET_Y = 74.0

# 接地計算: タイヤ最下端は Z = -(WHEEL_DIA/2 - TT_SHAFT_Z)
GROUND_DROP = WHEEL_DIA / 2.0 - TT_SHAFT_Z        # 16.0mm
CASTER_SPACER_H = max(0.0, GROUND_DROP - CASTER_H)
SKID_H = max(4.0, GROUND_DROP - 1.0)              # 15.0mm (床から1.0mm浮き)

# iPhone 12 Pro クレードル寸法 (monoさん実測: 147.0 x 72.4 x 8.3 mm [保護ガラス貼付] / 裸厚 7.4mm)
# landscapeRight固定: 画面側左=ノッチ/+X、下辺=音量/-Z、上辺=サイド/+Z
# ドロップイン式（一体上フック撤去＋左右L字ガイド＋背面ソフト板バネ＋任意後付け横向きクリップ）
IPHONE_W = 148.0             # 実測 147.0 + 1.0mm (左右各0.5mm余裕: 実機確認済のジャスト幅)
IPHONE_H = 72.4              # 実測 72.4mm (ドロップイン本体は上端開放・別体クリップは縦長穴で70.5..75.0mm対応)
IPHONE_T = 9.4               # 保護ガラス貼付実測 8.3 + 1.1mm 余裕 (裸7.4mm〜保護ガラス8.3mm〜薄ケース9.0mm対応)
IPHONE_TILT_DEG = 18.0
CRADLE_TILT_ORIGIN = (0.0, -2.0, 7.5)
CRADLE_CLAMP_W = 52.0        # 背面3眼+LiDARバンプ (X≈+38..+71mm) から12mm以上離隔
CRADLE_END_WALL_T = 3.2      # 左右X方向脱落防止エンドストッパー肉厚 (0.4mm×8ライン)
CRADLE_END_WALL_H = 26.0     # エンドストッパー＆前面L字ガイド上端Z (カメラバンプZ≥36.6 / Lightning Z≈30..45を完全回避)
CRADLE_SIDE_LIP_IN = 2.8     # 左右前面L字ガイドの内側回り込み幅 (iPhone左右ベゼル~3.5mm内、画面表示に非干渉)
CRADLE_TRAY_W = IPHONE_W + 2.0 * CRADLE_END_WALL_T  # 154.4mm (X=-77.2..+77.2mm, 左右エンド壁一体)
CRADLE_TRAY_BOTTOM_Z = -1.6  # ボタン逃げ溝下も2.0mm(10層)肉厚を確保
CRADLE_FRONT_LIP_W = 70.0
CRADLE_FRONT_LIP_T = 3.6     # 前面保持リップ・左右L字ガイド前壁厚
CRADLE_BACK_T = 5.2          # 背面支柱厚
CRADLE_RAIL_H = 74.0         # 背面支柱高さ (iPhone上端 Z=2.0+72.4=74.4mm 付近まで背面をフル支持)
CRADLE_CLIP_BOSS_Z = 63.0    # 任意後付けクリップ用 M3インサート中心 (ローカルZ, 背面側 -Y)
CRADLE_CLIP_W = 16.0         # 別体やわらかトップクリップ幅 (X=-8..+8mm: サイドボタン X=+15.3..+31.3 から7.3mm以上離隔)
CRADLE_SPRING_W = 11.0       # 背面一体ソフト板バネ幅 (厚さ1.6mm, 長さ32mm, 先端せり出し2.3mm -> 裸〜ガラスを~1Nで優しく保持)
CRADLE_SPRING_T = 1.6
CRADLE_SPRING_PROTRUDE = 2.3 # 背面壁 -pt/2 からの前方せり出し量 (自然有効幅 9.4-2.3=7.1mm < 裸7.4mm)
CRADLE_BUTTON_RELIEF = (6.0, 50.0, 1.6)  # 下辺マナー/音量ボタン帯 (X≈+9..+48mm) に1.6mm逃げ溝

# 水平 ToF センサー (Amazon購入実物 GY-VL53L0XV2 / CJVL53L0XV2: 左右取付丸耳付き全幅 25.0×縦 11.8mm, 中央部 15.7mm)
TOF_WIN_W = 14.0
TOF_WIN_H = 10.0
TOF_WIN_Z = 26.0
HORIZ_TOF_PCB_X = 25.8       # 左右丸耳込み基板落とし込みポケット X 内幅 (25.0mm + 0.8mm余裕)
HORIZ_TOF_BODY_X = 16.6      # 中央矩形部 (15.7mm + はんだランド幅) の前後逃げ幅
HORIZ_TOF_PCB_Y = 3.8        # 基板落とし込みポケット Y 内厚 (基板1.6mm＋表はんだ山/裏配線余裕)
HORIZ_TOF_WALL_T = 2.4       # ポケット側壁・背壁厚 (0.4mm×6ライン)
HORIZ_TOF_POCKET_H = 12.6    # ポケット高さ (Z=20.0..32.6mm)

# 玄関段差防止・下向き ToF センサー (GY-VL53L0XV2 × 2: 左右丸耳付き全幅 25.0×縦 11.8mm)
# ※ 中央 16.6×12.6mm は完全貫通でピン列はんだ山・チップに非接触、左右の丸耳のみを 45° セルフサポート棚で水平支持
CLIFF_TOF_X = 31.0           # +X 側配置（前部スキッド X<=16・後部キャスター・TTモーター後端 Y=-59と完全非干渉）
CLIFF_TOF_Y = 70.5           # 前(+70.5) / 後(-70.5): ホルダ内端 |Y|=62.2mm でモーター後端から+3.2mm離隔
CLIFF_TOF_Z = 24.0           # センサー受光面高さ（床まで 24.0 + 16.0 = 40.0mm）
CLIFF_PCB_X = 25.8           # 左右丸耳込み落とし込みポケット X 幅 (25.0mm + 0.8mm余裕)
CLIFF_PCB_Y = 12.6           # 基板落とし込みポケット Y 幅 (11.8mm + 0.8mm余裕)
CLIFF_APERTURE = 16.6        # 底面 Z=0 光学貫通窓 X幅（中央矩形＋はんだ山を完全開放し 25° FoV 錐体も余裕包含）
CLIFF_SHELF_X = 16.6         # 左右丸耳受け棚間の X 開口幅（片側 4.6mm ずつ丸耳のみを支持）
CLIFF_WALL_T = 2.0           # ホルダ外壁厚 (0.4mm × 5ライン; 外寸 29.8×16.6mm)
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
assert WHEEL_INNER_X - TT_T > BATTERY_W / 2.0 + 2.2, "TT motor collides with battery retainer"
assert (WHEEL_INNER_X + 2.0) - (BATTERY_W / 2.0 + 2.2) >= TT_REAR_STRAP_W + 2.0, "TT rear strap clearance insufficient"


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

        # 4. 前後ホイールハウス泥除け隔壁 (内端は内壁外面寄りの WHEEL_INNER_X+2.2mm に留め後部フック逃げとも非干渉化)
        bh_inner_x = WHEEL_INNER_X + 2.2
        bh_w = RADIUS - bh_inner_x
        bh_cx = bh_inner_x + bh_w / 2.0
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                bh_y = sy * (WHEEL_WELL_HALF_Y + BULKHEAD_T / 2.0)
                with BuildPart(mode=Mode.PRIVATE) as bh:
                    with Locations((sx * bh_cx, bh_y, FLOOR_T)):
                        Box(bh_w, BULKHEAD_T, BASE_H - FLOOR_T,
                            align=(Align.CENTER, Align.CENTER, Align.MIN))
                    Cylinder(radius=RADIUS - 0.2, height=BASE_H,
                             align=(Align.CENTER, Align.CENTER, Align.MIN),
                             mode=Mode.INTERSECT)
                add(bh.part)

        # 5. 左右ホイールハウス内壁 (|X| = 61.6..65.6mm) ＋ 45°ティアドロップ穴群 ＋ 後部22.1mmバンド/フック逃げ凹み
        wall_len = WHEEL_WELL_HALF_Y * 2.0 + BULKHEAD_T * 2.0
        wall_cx = WHEEL_INNER_X + WHEEL_WALL_T / 2.0

        def _add_teardrop_circle(r: float) -> None:
            """丸穴上部の90°オーバーハングを解消する45°ティアドロップ断面を描く (Sketch +Y = World +Z)。"""
            Circle(r)
            s = r * math.sqrt(0.5)
            Polygon((-s, s), (0.0, r * math.sqrt(2.0)), (s, s), (0.0, 0.0))

        for sx in (-1.0, 1.0):
            with BuildPart(mode=Mode.PRIVATE) as w_wall:
                with Locations((sx * wall_cx, 0.0, 0.0)):
                    Box(WHEEL_WALL_T, wall_len, BASE_H,
                        align=(Align.CENTER, Align.CENTER, Align.MIN))
                # 車軸貫通穴 (Y=0, Z=TT_SHAFT_Z, 45°ティアドロップ)
                with BuildSketch(Plane(origin=(sx * wall_cx, 0.0, TT_SHAFT_Z),
                                       x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                    _add_teardrop_circle(6.0)
                extrude(amount=WHEEL_WALL_T + 4.0, both=True, mode=Mode.SUBTRACT)

                # TT モーター側面位置決めボス逃げ穴 (Y = -11.0, Z = TT_SHAFT_Z, 45°ティアドロップ)
                with BuildSketch(Plane(origin=(sx * wall_cx, TT_MOUNT_NUB_Y, TT_SHAFT_Z),
                                       x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                    _add_teardrop_circle(TT_MOUNT_NUB_D / 2.0)
                extrude(amount=WHEEL_WALL_T + 4.0, both=True, mode=Mode.SUBTRACT)

                # TT モーター M3 縦2穴長穴 (4.8×3.4mm: ±0.7mm調整, 縦3.4mm固定でØ5.5mmネジ頭が確実に座る)
                # ＋ タイヤ側 1.4mm 座ぐり (8.0×6.6mm: 直線部1.4mmのみでサポート不要)
                for sz in (-1.0, 1.0):
                    slot_z = TT_SHAFT_Z + sz * (TT_MOUNT_Z_PITCH / 2.0)
                    with BuildSketch(Plane(origin=(sx * wall_cx, TT_MOUNT_Y, slot_z),
                                           x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                        SlotOverall(4.8, M3_CLEAR_D)
                    extrude(amount=WHEEL_WALL_T + 4.0, both=True, mode=Mode.SUBTRACT)

                    cb_cx = sx * (WHEEL_OUTER_WALL - TT_BOLT_COUNTERBORE_DEPTH / 2.0 + 0.2)
                    with BuildSketch(Plane(origin=(cb_cx, TT_MOUNT_Y, slot_z),
                                           x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                        SlotOverall(8.0, TT_BOLT_COUNTERBORE_D)
                    extrude(amount=(TT_BOLT_COUNTERBORE_DEPTH + 0.4) / 2.0, both=True, mode=Mode.SUBTRACT)

                # 後部モーター缶の黄色バンド掛けフック＋透明シリコンバンド (実測幅22.1mm → 外側突出約1.7mm) 逃げ凹み
                # M3固定穴 (Y=-20.6mm) より後ろの Y=-25.5..-40.5mm 区間を内面から深さ2.0mm逃がし、上端は45°テーパーで抜く
                recess_depth = 2.0
                x_in_face = sx * (WHEEL_INNER_X - 0.4)
                x_rec_end = sx * (WHEEL_INNER_X + recess_depth)
                with BuildSketch(Plane(origin=(0, -33.0, 0), x_dir=(1, 0, 0), z_dir=(0, -1, 0))):
                    Polygon(
                        (x_in_face, FLOOR_T),
                        (x_rec_end, FLOOR_T),
                        (x_rec_end, 28.5),
                        (x_in_face, 28.5 + recess_depth + 0.4),
                    )
                extrude(amount=7.5, both=True, mode=Mode.SUBTRACT)
            add(w_wall.part)

            # TT モーター底面サドル（前部ギヤボックス長方形部 Y=-24..+11.5mm のみを支え、後部シリコンバンド底面も干渉回避）
            if tt_bottom_z > FLOOR_T:
                front_box_len = TT_FRONT_OVERHANG + 24.5  # Y = -24.5 .. +11.5mm
                front_box_cy = (TT_FRONT_OVERHANG - 24.5) / 2.0
                with Locations((sx * (WHEEL_INNER_X - 19.2 / 2.0), front_box_cy, FLOOR_T)):
                    Box(
                        19.6,
                        front_box_len,
                        tt_bottom_z - FLOOR_T,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )
            # 前部下部フラット部専用ガイドリブ (Y=-7..+3mm, Z=3.0..10.5mm: 白い副軸突起 Z>=12.5・後部22.1mmバンド Y<=-25 と完全分離)
            with Locations((sx * (WHEEL_INNER_X - TT_T - 1.0), -2.0, FLOOR_T)):
                Box(2.0, 10.0, 7.5, align=(Align.CENTER, Align.CENTER, Align.MIN))

        # 6. モバイルバッテリー保持 L字ポスト ＋ 95×72mm 基板受け 真45°面取り棚
        post_y_tab = 8.5             # 短辺中央 60.8mm を開放し Anker A1257 の全USBポート干渉を回避
        post_x_len = 20.0            # X側壁を |Y|=40.2..60.2mm まで延ばし基板受け棚を100%支持
        post_t = 2.2                 # 外側面 |X|=38.7mm: 後部22.1mmモーターバンドに対し 63.6-38.7 = 24.9mm (+2.8mm余裕) を確保
        post_h = 11.0
        shelf_len = 10.0             # |Y|=41.5..51.5mm（ストッパー突起 48..51mm も100%着地）
        shelf_in = 3.2
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                cx = sx * (BATTERY_W / 2.0)
                cy = BATTERY_OFFSET_Y + sy * (BATTERY_L / 2.0)
                # X側コーナー壁 (高さ PCB_SHELF_Z + 3.0, |Y|=40.4..60.4mm)
                with Locations((cx + sx * post_t / 2.0, cy - sy * (post_x_len / 2.0 - post_t), FLOOR_T)):
                    Box(
                        post_t,
                        post_x_len,
                        PCB_SHELF_Z - FLOOR_T + 3.0,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )
                # Y側コーナー爪 (端のみ優しく保持し中央USBポート群をフルオープン化)
                with Locations((cx - sx * (post_y_tab / 2.0 - post_t), cy + sy * post_t / 2.0, FLOOR_T)):
                    Box(post_y_tab, post_t, post_h, align=(Align.CENTER, Align.CENTER, Align.MIN))

                # 真45°サポート不要の基板受け棚 (ΔX=3.6mm, ΔZ=3.6mm)
                shelf_y = cy - sy * 11.5
                x_wall = cx + sx * 0.4
                x_tip = cx - sx * shelf_in
                taper_h = abs(x_wall - x_tip)  # 3.6mm (きっちり45.0°)
                pts = [
                    (x_wall, PCB_SHELF_Z - 0.8 - taper_h),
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

        # 7. 前後 水平 VL53L0X (耳付き実寸 25.0×11.8mm) 45°ペンタゴン窓 & 45°セルフサポートカードスロット
        pocket_outer_w = HORIZ_TOF_PCB_X + 2.0 * HORIZ_TOF_WALL_T  # 30.6mm
        pocket_bottom_z = TOF_WIN_Z - 6.0                          # 20.0mm
        pocket_top_z = pocket_bottom_z + HORIZ_TOF_POCKET_H        # 32.6mm
        wall_inner_r = RADIUS - WALL_T                             # 91.2mm
        # X=±12.9mm における円筒内壁 Y = sqrt(91.2^2 - 12.9^2) = 90.28mm の内側にフラットスロット前面を配置
        slot_front_abs_y = 90.2
        slot_ear_depth_y = 2.4                                     # 丸耳(板厚1.6mm)を保持するカード溝幅
        slot_back_abs_y = slot_front_abs_y - slot_ear_depth_y      # 87.8mm
        pocket_inner_abs_y = slot_back_abs_y - HORIZ_TOF_WALL_T    # 85.4mm
        for sy in (1.0, -1.0):
            # 内壁から 45° テーパーで立ち上がるサポート不要ポケット本体 (先に追加してから窓と溝をくり抜く！)
            y_wall = sy * (wall_inner_r + 1.0)
            y_in = sy * pocket_inner_abs_y
            dy_taper = abs(y_wall - y_in)
            pts = [
                (y_wall, pocket_bottom_z - 1.6 - dy_taper),
                (y_in, pocket_bottom_z - 1.6),
                (y_in, pocket_top_z),
                (y_wall, pocket_top_z),
            ]
            with BuildPart(mode=Mode.PRIVATE) as h_pocket:
                with BuildSketch(Plane(origin=(0, 0, 0), x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                    Polygon(*pts)
                extrude(amount=pocket_outer_w / 2.0, both=True)
                Cylinder(
                    radius=RADIUS - 0.2,
                    height=BASE_H,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.INTERSECT,
                )
            add(h_pocket.part)

            # 外壁側 14mm幅 光学窓くり抜き（上辺を45°切妻屋根ペンタゴンにして円筒曲面の水平ブリッジを完全撤廃）
            # ※ 右手系: x_dir=(1,0,0), z_dir=(0,-1,0) -> y_dir = z_dir × x_dir = (0,0,+1) = World +Z!
            hw = TOF_WIN_W / 2.0
            z_bot = TOF_WIN_Z - TOF_WIN_H / 2.0
            z_eave = TOF_WIN_Z + 3.5
            z_peak = z_eave + hw  # ΔZ = ΔX = 7.0mm (厳密45.0°, 頂点 Z=36.5mm)
            with BuildSketch(Plane(origin=(0.0, sy * (RADIUS - WALL_T / 2.0), 0.0),
                                   x_dir=(1, 0, 0), z_dir=(0, -1, 0))):
                Polygon(
                    (-hw, z_bot),
                    (hw, z_bot),
                    (hw, z_eave),
                    (0.0, z_peak),
                    (-hw, z_eave),
                )
            extrude(amount=WALL_T + 10.0, both=True, mode=Mode.SUBTRACT)

            # 左右丸耳込み基板スロット溝 (25.8 × 2.4mm, 外筒内壁 90.28mm を削らないため上抜き不要・段差ゼロ)
            slot_cy = sy * ((slot_front_abs_y + slot_back_abs_y) / 2.0)
            with Locations((0.0, slot_cy, pocket_bottom_z)):
                Box(
                    HORIZ_TOF_PCB_X,
                    slot_ear_depth_y,
                    HORIZ_TOF_POCKET_H + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )
            # 中央部 (16.6mm幅: 表6ピンはんだ山＋裏5線リボン配線) の前後開放スリット
            center_clear_cy = sy * ((slot_front_abs_y + pocket_inner_abs_y) / 2.0 - 0.2)
            with Locations((0.0, center_clear_cy, pocket_bottom_z + 1.4)):
                Box(
                    HORIZ_TOF_BODY_X,
                    (slot_front_abs_y - pocket_inner_abs_y) + 1.2,
                    HORIZ_TOF_POCKET_H + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

        # 8. 背面電源ロッカースイッチ穴 (ミヤマ DS-850K-S-ON-K: 13.4×19.6mm)
        with Locations((SW_OFFSET_X, -(RADIUS - WALL_T / 2.0), SW_CENTER_Z)):
            Box(
                SW_CUT_W,
                WALL_T + 10.0,
                SW_CUT_H,
                align=(Align.CENTER, Align.CENTER, Align.CENTER),
                mode=Mode.SUBTRACT,
            )

        # 9. 底面: タミヤ ボールキャスター 70144 (高さ16mm: 正三角形3穴 R=9.50mm / PCD 19.0mm) & 前部スキッド M3 貫通穴
        caster_pts = [
            (
                CASTER_BOLT_R * math.cos(math.radians(ang)),
                CASTER_OFFSET_Y + CASTER_BOLT_R * math.sin(math.radians(ang)),
            )
            for ang in CASTER_BOLT_ANGLES
        ]
        skid_pts = [(dx, SKID_OFFSET_Y) for dx in (-10.0, 10.0)]
        with Locations(*[(px, py, -0.5) for px, py in caster_pts]):
            Cylinder(
                radius=CASTER_HOLE_D / 2.0,
                height=FLOOR_T + 1.0,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )
        with Locations(*[(px, py, -0.5) for px, py in skid_pts]):
            Cylinder(
                radius=M3_CLEAR_D / 2.0,
                height=FLOOR_T + 1.0,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 10. 上蓋固定用 M3 インサートボス (外周6箇所)
        # ※ 90°/270° (前後水平ToF真後ろ) 及び 215°/325° (左右TTモーター後部シリコンバンド&赤黒配線真横) の4箇所は
        #    Z=36.2mm から外筒内壁より半径方向へ 45° セルフサポートでせり出す上部ガセットボスとし、
        #    下層の ToF 配線経路と TT モーター後部 22.1mm バンド＋赤黒リード線空間を 100% 開放する
        lip_groove_r = RADIUS - WALL_T - PETG_CLEARANCE - LID_LIP_T - 0.4
        for ang in LID_BOLT_ANGLES:
            rad = math.radians(ang)
            bx = LID_BOLT_R * math.cos(rad)
            by = LID_BOLT_R * math.sin(rad)
            if ang in (90.0, 215.0, 270.0, 325.0):
                z_top_solid = BASE_H
                z_wall_start = 36.4  # X_local=91.6 (外筒壁肉内) での開始高さ -> 内壁91.2でZ=36.8、内端78.2でZ=49.8
                # 半径方向 (ang) のローカル座標系でボス円柱＋外壁接続リブを一体構築し、単一の厳密45°平面で下部を切除
                with BuildPart(mode=Mode.PRIVATE) as local_boss:
                    with Locations((LID_BOLT_R, 0.0, 35.0)):
                        Cylinder(radius=4.8, height=z_top_solid - 35.0,
                                 align=(Align.CENTER, Align.CENTER, Align.MIN))
                    with Locations(((LID_BOLT_R + 92.2) / 2.0, 0.0, 35.0)):
                        Box(92.2 - LID_BOLT_R, 9.6, z_top_solid - 35.0,
                            align=(Align.CENTER, Align.CENTER, Align.MIN))
                    # 斜辺 Z = z_wall_start + (91.6 - X) より下を全て切除 (厳密45.0°、壁内から連続成長で浮島ゼロ)
                    with BuildSketch(Plane.XZ):
                        Polygon(
                            (93.0, 34.0),
                            (75.0, 34.0),
                            (75.0, z_wall_start + (91.6 - 75.0)),
                            (93.0, z_wall_start + (91.6 - 93.0)),
                        )
                    extrude(amount=6.0, both=True, mode=Mode.SUBTRACT)
                placed_boss = local_boss.part.rotate(Axis.Z, ang)
                with BuildPart(mode=Mode.PRIVATE) as top_boss:
                    add(placed_boss)
                    Cylinder(radius=RADIUS - 0.2, height=BASE_H,
                             align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.INTERSECT)
                    with BuildPart(mode=Mode.PRIVATE) as groove_ring:
                        with Locations((0, 0, BASE_H - LID_LIP_H - 0.4)):
                            Cylinder(radius=RADIUS, height=LID_LIP_H + 1.0,
                                     align=(Align.CENTER, Align.CENTER, Align.MIN))
                            Cylinder(radius=lip_groove_r, height=LID_LIP_H + 2.0,
                                     align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
                    add(groove_ring.part, mode=Mode.SUBTRACT)
                add(top_boss.part)
            else:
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

        # 11. 玄関段差防止・下向き VL53L0X ホルダ (耳付き 25.0×11.8mm 対応・単一XZ断面で段差ゼロの45°セルフサポート)
        holder_outer_x = CLIFF_PCB_X + 2.0 * CLIFF_WALL_T   # 29.8mm
        holder_outer_y = CLIFF_PCB_Y + 2.0 * CLIFF_WALL_T   # 16.6mm
        hx_full = CLIFF_PCB_X / 2.0                         # 12.9mm
        hx_ap = CLIFF_SHELF_X / 2.0                         # 8.3mm
        shelf_t = 1.6                                       # 受け棚先端の垂直肉厚 (8層)
        taper_dz = hx_full - hx_ap                          # 4.6mm (厳密45.0°)
        z_taper_top = CLIFF_TOF_Z - shelf_t                 # 22.4mm
        z_taper_bot = z_taper_top - taper_dz                # 17.8mm
        with BuildPart(mode=Mode.PRIVATE) as cliff_cut_part:
            with BuildSketch(Plane.XZ):
                Polygon(
                    (-hx_full, -0.5),
                    (hx_full, -0.5),
                    (hx_full, z_taper_bot),
                    (hx_ap, z_taper_top),
                    (hx_ap, CLIFF_TOF_Z),
                    (hx_full, CLIFF_TOF_Z),
                    (hx_full, CLIFF_HOLDER_H + 1.0),
                    (-hx_full, CLIFF_HOLDER_H + 1.0),
                    (-hx_full, CLIFF_TOF_Z),
                    (-hx_ap, CLIFF_TOF_Z),
                    (-hx_ap, z_taper_top),
                    (-hx_full, z_taper_bot),
                )
            extrude(amount=CLIFF_PCB_Y / 2.0, both=True)
        cliff_cut_solid = cliff_cut_part.part

        for sy in (1.0, -1.0):
            cy = sy * CLIFF_TOF_Y
            with BuildPart(mode=Mode.PRIVATE) as c_holder:
                with Locations((CLIFF_TOF_X, cy, FLOOR_T)):
                    Box(
                        holder_outer_x,
                        holder_outer_y,
                        CLIFF_HOLDER_H - FLOOR_T,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )
                Cylinder(
                    radius=RADIUS - 0.2,
                    height=BASE_H,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.INTERSECT,
                )
            add(c_holder.part)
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
    """
    iPhone 12 Pro ドロップイン・クレードルを生成する。
    - 一体上フックを撤去し、上から18°に沿って1秒で傷ゼロ着脱できるオープン構造。
    - 横幅148.0mm維持・厚み内寸9.4mm（保護ガラス8.3mm+1.1mm余裕）＋左右前面L字ガイド＋背面ソフト板バネで
      裸(7.4mm)〜保護ガラス(8.3mm)を優しくガタゼロ保持。
    - 背面支柱上端に任意後付けやわらかクリップ用の M3インサート穴×1＋回り止めガイド溝を内蔵。
    """
    pt = IPHONE_T
    clamp_w = CRADLE_CLAMP_W
    tray_w = CRADLE_TRAY_W
    tray_bottom_z = CRADLE_TRAY_BOTTOM_Z
    front_lip_w = CRADLE_FRONT_LIP_W
    front_lip_t = CRADLE_FRONT_LIP_T
    back_t = CRADLE_BACK_T
    rail_h = CRADLE_RAIL_H
    x_min, x_max, relief_depth = CRADLE_BUTTON_RELIEF

    flange_h = 8.0
    tilt_loc = Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG)

    y_back_in = -pt / 2.0                 # -4.7mm (iPhone 背面基準壁)
    y_back_out = y_back_in - back_t       # -9.9mm
    y_front_in = pt / 2.0                 # +4.7mm (iPhone 前面基準壁)
    y_front_out = y_front_in + front_lip_t  # +8.3mm

    # 18° 傾斜ヘッド部は親 BuildPart の外で組み上げ、二重追加を防ぐ
    with BuildPart() as head:
        # 1. 背面支柱 (local Y = y_back_out .. y_back_in, Z = 0..rail_h)
        with BuildSketch(Plane.XZ.offset(-((y_back_in + y_back_out) / 2.0))):
            with Locations((0.0, rail_h / 2.0)):
                RectangleRounded(clamp_w, rail_h, radius=3.0)
        extrude(amount=back_t / 2.0, both=True)

        # 2. 冷却窓兼ソフト板バネ開放窓 (X = -13..+13mm, Z = 15..56.5mm, 上下45°尖頭六角形でサポート不要)
        w_half = 13.0
        win_z_bot = 15.0
        win_z_top = 56.5
        win_pts = [
            (0.0, win_z_top),
            (w_half, win_z_top - w_half),
            (w_half, win_z_bot + w_half),
            (0.0, win_z_bot),
            (-w_half, win_z_bot + w_half),
            (-w_half, win_z_top - w_half),
        ]
        with BuildSketch(Plane.XZ.offset(-((y_back_in + y_back_out) / 2.0))):
            Polygon(*win_pts)
        extrude(amount=back_t + 2.0, both=True, mode=Mode.SUBTRACT)

        # 3. 任意後付けクリップ用 背面インサートボス (Z=57.5..72.0mm, 後ろへ+2.0mm増厚し総厚7.2mm確保, 下端45°テーパー)
        boss_extra = 2.0
        boss_w = 22.0
        boss_z_top = CRADLE_CLIP_BOSS_Z + 9.0   # 72.0mm
        boss_z_bot = CRADLE_CLIP_BOSS_Z - 5.5   # 57.5mm
        with BuildSketch(Plane.YZ):
            Polygon(
                (y_back_out + 0.5, boss_z_bot - boss_extra - 0.5),
                (y_back_out + 0.5, boss_z_top),
                (y_back_out - boss_extra, boss_z_top),
                (y_back_out - boss_extra, boss_z_bot),
            )
        extrude(amount=boss_w / 2.0, both=True)

        # クリップ回り止め用 縦ガイドリブ×2 (幅16.4mmの溝を挟む X=±(8.2..11.0), 後ろへ+1.2mm, 下端45°テーパー)
        rib_extra = 1.2
        rib_w = 2.8
        for sx in (-1.0, 1.0):
            with BuildSketch(Plane.YZ.offset(sx * (CRADLE_CLIP_W / 2.0 + 0.2 + rib_w / 2.0))):
                Polygon(
                    (y_back_out - boss_extra + 0.2, boss_z_bot - rib_extra - 0.2),
                    (y_back_out - boss_extra + 0.2, boss_z_top),
                    (y_back_out - boss_extra - rib_extra, boss_z_top),
                    (y_back_out - boss_extra - rib_extra, boss_z_bot),
                )
            extrude(amount=rib_w / 2.0, both=True)

        # クリップ固定用 M3 ヒートセットインサート穴 (背面 -Y 側から深さ 5.0mm, 前面残肉 2.2mm で非貫通)
        with Locations(
            Plane(
                origin=(0.0, y_back_out - boss_extra - 0.5, CRADLE_CLIP_BOSS_Z),
                x_dir=(1, 0, 0),
                z_dir=(0, 1, 0),
            )
        ):
            Cylinder(
                radius=M3_INSERT_D / 2.0,
                height=M3_INSERT_DEPTH + 0.5,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 4. 下受けトレイ (Z = tray_bottom_z..+9.0, Y = y_back_out .. y_front_out)
        tray_h = 9.0 - tray_bottom_z
        tray_cy = (y_back_out + y_front_out) / 2.0
        tray_depth_y = y_front_out - y_back_out
        with Locations((0.0, tray_cy, (tray_bottom_z + 9.0) / 2.0)):
            Box(tray_w, tray_depth_y, tray_h, align=(Align.CENTER, Align.CENTER, Align.CENTER))

        # 5. 左右エンドストッパー壁 ＋ 前面 L 字ガイド爪 (Z = tray_bottom_z .. CRADLE_END_WALL_H=26.0mm)
        #    +X側: カメラバンプ (Z≥36.6) を完全回避 / -X側: L字Lightning (Z≈30..45) を完全回避
        end_wall_cx = IPHONE_W / 2.0 + CRADLE_END_WALL_T / 2.0
        end_wall_h = CRADLE_END_WALL_H - tray_bottom_z
        for sx in (-1.0, 1.0):
            # 側面壁
            with Locations((sx * end_wall_cx, tray_cy, tray_bottom_z)):
                Box(
                    CRADLE_END_WALL_T,
                    tray_depth_y,
                    end_wall_h,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
            # 前面 L 字ガイド (端から内側へ CRADLE_SIDE_LIP_IN=2.8mm 回り込み、画面ベゼルのみを優しく抱える)
            lip_total_x = CRADLE_END_WALL_T + CRADLE_SIDE_LIP_IN
            lip_cx = sx * (IPHONE_W / 2.0 + CRADLE_END_WALL_T - lip_total_x / 2.0)
            with Locations((lip_cx, (y_front_in + y_front_out) / 2.0, tray_bottom_z)):
                Box(
                    lip_total_x,
                    front_lip_t,
                    end_wall_h,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
            # 前面 L 字ガイド上端内側に 45° 導入面取り (上からスーッと吸い込まれる)
            with BuildSketch(Plane.YZ.offset(lip_cx)):
                Polygon(
                    (y_front_in - 0.2, CRADLE_END_WALL_H - 1.6),
                    (y_front_in + 1.6, CRADLE_END_WALL_H + 0.2),
                    (y_front_in - 0.2, CRADLE_END_WALL_H + 0.2),
                )
            extrude(amount=lip_total_x / 2.0 + 0.2, both=True, mode=Mode.SUBTRACT)

        # 6. 下部前面保持リップ (中央幅 70mm, Z = tray_bottom_z .. 14.0mm + 上端内側 45° 導入面取り)
        front_lip_top_z = 14.0
        with Locations((0.0, (y_front_in + y_front_out) / 2.0, (tray_bottom_z + front_lip_top_z) / 2.0)):
            Box(front_lip_w, front_lip_t, front_lip_top_z - tray_bottom_z, align=(Align.CENTER, Align.CENTER, Align.CENTER))
        with BuildSketch(Plane.YZ):
            Polygon(
                (y_front_in - 0.2, front_lip_top_z - 1.4),
                (y_front_in + 1.4, front_lip_top_z + 0.2),
                (y_front_in - 0.2, front_lip_top_z + 0.2),
            )
        extrude(amount=front_lip_w / 2.0 + 0.2, both=True, mode=Mode.SUBTRACT)

        # 7. iPhone ドロップイン溝 (幅 IPHONE_W=148.0, 厚み pt=9.4) と下辺ボタン逃げ溝をくり抜き
        with Locations((0.0, 0.0, 2.0)):
            Box(IPHONE_W, pt, 30.0, align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)
        with Locations(((x_min + x_max) / 2.0, 0.0, 2.0 - relief_depth)):
            Box(
                x_max - x_min,
                pt,
                relief_depth + 0.4,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

    # 8. 背面一体ソフト板バネ (冷却窓の下端 Z=14mm から上向き片持ち、上端 Z=47.0mm は窓天井 50.0mm から 3.0mm 解放)
    #    ※ iPhone 溝くり抜きとは独立に後から結合することで、先端 +2.3mm の柔らかな押さえ山を保持
    y_sp_root = y_back_in - 2.6                       # -7.3mm (背面支柱中央から起立、後ろへ 2.6mm 逃げ空間あり)
    y_sp_peak = y_back_in + CRADLE_SPRING_PROTRUDE    # -2.4mm (有効自然幅 4.7-(-2.4)=7.1mm -> 裸7.4/ガラス8.3を優しく保持)
    sp_t = CRADLE_SPRING_T
    with BuildPart() as leaf_spring:
        with BuildSketch(Plane.YZ):
            Polygon(
                (y_sp_root - sp_t, 14.0),
                (y_sp_root, 14.0),
                (y_sp_peak, 40.5),
                (y_sp_peak, 43.5),
                (y_back_in - 0.5, 47.0),              # 上端は背面壁より奥へ 35° 導入スロープ（窓天井と 3.0mm 完全分離！）
                (y_back_in - 0.5 - sp_t, 47.0),
                (y_sp_peak - sp_t, 43.2),
                (y_sp_peak - sp_t, 40.8),
            )
        extrude(amount=CRADLE_SPRING_W / 2.0, both=True)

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
                    (-18.5, 5.0),
                    (11.0, 5.0),
                    (8.5, 8.2),
                    (-13.0, 22.0),
                    (-18.0, 22.0),
                )
            extrude(amount=24.0, both=True)
        add(gusset.part)

        # 4. iPhone ドロップイン空間（フランジ/ガセットのはみ出しのみ完全除去、左右エンド壁・L字ガイドは保持）
        with Locations(tilt_loc * Pos(0.0, 0.0, 2.0)):
            Box(
                IPHONE_W,
                pt,
                rail_h + 10.0,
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

        # 5. 背面ソフト板バネをクリアランス切り抜き後に結合（窓内で自由に後方へたわむ）
        add(leaf_spring.part.moved(tilt_loc))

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


def build_cradle_clip():
    """
    任意後付け・横向き印刷（Z=0 側面密着・サポート不要）の「やわらかトップクリップ」を生成する。
    - 積層線が U 字バネの弧に完全に沿うため、厚さ 1.8mm の PETG でも折れず指 1 本でフワッと開閉できる。
    - 背面 8.0×3.4mm 縦長穴＋M3×8mm ねじ 1 本で、実測 iPhone 高さ 70.5〜75.0mm へ隙間ゼロで位置合わせ可能。
    - 普段不要と感じたら取り付けずドロップイン運用のみで完結できる完全オプションパーツ。
    """
    pt = IPHONE_T
    back_t = CRADLE_BACK_T
    boss_extra = 2.0
    # クレードルローカル座標系 (Y=前後, Z=上下) の断面をそのまま XY 平面 (X=Y, Y=Z) として Z=0..CRADLE_CLIP_W へ押し出す
    y_boss_out = -pt / 2.0 - back_t - boss_extra  # -11.9mm (クリップ内面の当接面)
    plate_t = 3.2                                  # 背面固定プレート厚 (M3×8mm: 3.2 + 5.0インサート = 8.2mm 底突きゼロ)
    arm_t = 1.8                                    # しなやか板バネ厚 (0.4mm×4.5ライン完全ソリッド)
    y_front_lip_in = pt / 2.0 + 0.2                # +4.9mm (iPhone 前面基準 +4.7mm より +0.2mm 逃がして画面ガラス非接触)
    z_top_nom = 2.0 + IPHONE_H + 0.2               # 74.6mm (基準位置での iPhone 上端 +0.2mm)

    # 断面ポリゴン (X = クレードル local Y, Y = クレードル local Z)
    # 背面プレート: X = [y_boss_out - plate_t, y_boss_out], Y = [55.0 .. z_top_nom + arm_t]
    # 上アーム: Y = [z_top_nom .. z_top_nom + arm_t], X = [y_boss_out - plate_t .. y_front_lip_in + arm_t]
    # 前ツメ: X = [y_front_lip_in .. y_front_lip_in + arm_t], Y = [z_top_nom - 2.2 .. z_top_nom + arm_t]
    # 摘みレバー: 上前方から斜め後ろ上へ 6mm 伸びる指掛けタブ
    x_outer_back = y_boss_out - plate_t            # -15.1mm
    x_inner_back = y_boss_out                      # -11.9mm
    x_inner_front = y_front_lip_in                 # +4.9mm
    x_outer_front = y_front_lip_in + arm_t         # +6.7mm
    z_plate_bot = CRADLE_CLIP_BOSS_Z - 8.5         # 54.5mm
    z_arm_in = z_top_nom                           # 74.6mm
    z_arm_out = z_top_nom + arm_t                  # 76.4mm
    z_claw_tip = z_top_nom - 2.2                   # 72.4mm (2.2mm だけ優しく引っ掛ける)

    # XY 原点中心へシフトして配置
    cx_shift = (x_outer_back + x_outer_front) / 2.0
    cy_shift = (z_plate_bot + z_arm_out + 4.0) / 2.0

    profile_pts = [
        (x_outer_back, z_plate_bot),
        (x_inner_back, z_plate_bot),
        (x_inner_back, z_arm_in - 2.0),            # 付け根の応力集中を逃がす 45° 内側フィレット相当
        (x_inner_back + 2.0, z_arm_in),
        (x_inner_front - 0.8, z_arm_in),
        (x_inner_front, z_arm_in - 0.6),
        (x_inner_front, z_claw_tip + 0.8),
        (x_inner_front + 0.8, z_claw_tip),         # 45° 導入スロープ（下から押してもスッと逃げる）
        (x_outer_front, z_claw_tip + 0.6),
        (x_outer_front, z_arm_out + 4.5),          # 指 1 本で後ろへ倒せる摘みタブ
        (x_outer_front - arm_t, z_arm_out + 4.5),
        (x_outer_front - arm_t, z_arm_out),
        (x_outer_back + 2.0, z_arm_out),
        (x_outer_back, z_arm_out - 2.0),
    ]
    shifted_pts = [(x - cx_shift, y - cy_shift) for x, y in profile_pts]

    with BuildPart() as part:
        with BuildSketch(Plane.XY):
            Polygon(*shifted_pts)
        extrude(amount=CRADLE_CLIP_W)

        # 背面固定用 縦長穴 (長さ 8.0mm × 幅 3.4mm: 上下 ±2.3mm 調整して iPhone 70.5..75.0mm へ隙間ゼロ合わせ)
        slot_x = (x_outer_back + x_inner_back) / 2.0 - cx_shift
        slot_y = CRADLE_CLIP_BOSS_Z - cy_shift
        with BuildSketch(
            Plane(
                origin=(slot_x, slot_y, CRADLE_CLIP_W / 2.0),
                x_dir=(0, 1, 0),
                z_dir=(1, 0, 0),
            )
        ):
            SlotOverall(8.0, M3_CLEAR_D)
        extrude(amount=plate_t + 2.0, both=True, mode=Mode.SUBTRACT)

    part.part.label = "ai_bot_cradle_clip"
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

        # キャスター高さ調整が必要な場合のみスペーサーも隣に配置 (高さ16mm系 正三角形3穴)
        if CASTER_SPACER_H > 0.2:
            with BuildSketch(Plane(origin=(0.0, -30.0, 0.0))):
                RectangleRounded(28.0, 28.0, radius=4.0)
            extrude(amount=CASTER_SPACER_H)
            spacer_pts = [
                (
                    CASTER_BOLT_R * math.cos(math.radians(ang)),
                    -30.0 + CASTER_BOLT_R * math.sin(math.radians(ang)),
                    -0.5,
                )
                for ang in CASTER_BOLT_ANGLES
            ]
            with Locations(*spacer_pts):
                Cylinder(
                    radius=CASTER_HOLE_D / 2.0,
                    height=CASTER_SPACER_H + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

    return part.part


def export_all_steps(out_dir: str | None = None) -> dict[str, str]:
    """全パーツ（5 STEP: 必須4パーツ＋任意後付けクレードルクリップ）を構築し、STEP ファイルとして保存する。"""
    target_dir = out_dir or os.path.dirname(os.path.abspath(__file__))
    os.makedirs(target_dir, exist_ok=True)

    parts = {
        "ai_bot_bottom.step": build_bottom_chassis(),
        "ai_bot_top.step": build_top_cover(),
        "ai_bot_cradle.step": build_iphone_cradle(),
        "ai_bot_cradle_clip.step": build_cradle_clip(),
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
