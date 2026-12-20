"""
AI Bot — iPhone 12 Pro × 2WD Round Chassis (build123d Parametric Model)

設計要件:
    - iPhone 12 Pro を顔兼マルチセンサー（前面カメラ=顔認識 / 背面3眼+LiDAR=周囲認識・深度）として
      搭載する直径188mmの安全丸型バンパー 2WD 自律コンパニオンロボット用シャーシ一式。
    - 下部シャーシ・上部カバー・ドロップイン式クレードル・任意後付けやわらかトップクリップ・背面USB-C充電クランプ・底面スキッドの 6 パーツを生成する
      (ai_bot_bottom.step, ai_bot_top.step, ai_bot_cradle.step, ai_bot_cradle_clip.step, ai_bot_rear_usbc_clamp.step, ai_bot_hardware.step)。
    - 下部シャーシ (v3.2.5 改良版):
      ・背面外部 USB-C 充電クレードル＆押さえクランプを sauyeal Type-C L字延長ケーブル (0.25M) 実測値準拠へ最適化 (v3.2.1〜v3.2.3):
        - メス側実測 (アルミ殻 12.4×6.7×23.0mm ＋ テーパー黒ゴムブーツ 10.0mm ＝ 計 33.0mm / 末端段差 7.0×6.4mm / 網組径 Ø4.6mm / オス L 字前方突出 18.7mm) に合わせ、U 溝内幅を 12.8mm、耳高さを 7.0mm、外壁窓を 12.8×7.4(+3.6mm 45°屋根) へ最適化。
        - 別体クランプ (`ai_bot_rear_usbc_clamp.step`) 先端の物理背当て壁 (r=60.5mm, 壁厚 2.4mm) へ狭い幅 5.0mm U 字スリット（後端両角 1.4mm 45°面取り付）を設け、Ø4.6mm 網組ケーブルを逃がしつつ 7.0×6.4mm の黒ゴム末端段差を左右各 1.0mm の肩で確実にブロック（サポートゼロ・左 TT モーター／基板／上蓋非干渉）。
      ・ToF レーザー測距センサー (GY-VL53L0XV2 × 4) 全 4 箇所を実測値 (25.1×12.9mm / 2穴ピッチ 20.0mm / 穴径 Ø3.1mm) 準拠の 2 穴 M3 ネジ止め固定へ刷新 (v3.2.0 / v3.2.5):
        - 下向き崖 ToF (0x32 / 0x33): 4 面ポケット壁廃止を維持しつつ、光学ケラレ＆半透明 PETG 迷光反射を完全排除するため垂直スタンドオフ高さを Z=24.0mm → Z=8.0mm（床まで 24.0mm、スタンドオフ高 5.0mm / 25層）へ低背化 (v3.2.5)。中央 Ø11.0mm ストレート光学窓により受光窓 4.0mm 基準で全角 47.3° の無遮蔽視野を確保（ST AN4907 35° キープアウト Ø9.04mm を大きく包含し、内側スタンドオフ隙間 11.8mm とも完全非干渉）。上端 M3 インサート穴 Ø4.6×5mm ＋ 45° 無オーバーハング遷移コーン ＋ 底板貫通 Ø3.4mm 逃げ穴で M3×6〜8mm 上止め／底面 M3×10mm＋ナット留め両対応。
        - 水平前後 ToF (0x30 / 0x31): カードスロットを廃止し、外壁フラット座面 (|Y|=92.4mm) からの M3×8mm ボルト＋内側フラットボス (|Y|=89.0mm)＋内側 M3 ナットで 2 点固定（12mm 幅 45° ペンタゴン窓）。
      ・タイヤ軸の嵌合深化 (+1.2mm): ホイールハウス内壁厚を 4.0mm → 2.8mm（TTモーター M3 ボルト頭座ぐり 1.2mm・残肉 1.6mm・後部シリコンバンド逃げ凹み 1.8mm）へ最適化し、タイヤをより奥深く確実に差し込める化。
      ・水平前後 ToF 上の 90°/270° 上蓋ボス退避: M3 インサートボスの 45° ガセット開始高さを Z=36.4mm → Z=40.4mm へ +4.0mm 引き上げ、既印刷 ai_bot_top.step 互換を保ちつつ挿入・取り出し余裕を拡大。
      ・背面 2 極電源スイッチ (uxcell KCD1-104) 穴の放射方向垂直化＆内側爪逃げ追加 (v3.1.4 / v3.2.3 / v3.2.4): 実測（枠 20.8×14.8×t2.1mm / 本体 18.7×12.6×D14.4mm / 階段状ギザギザ爪 22.0mm@段差+3.6mm）に合わせ、円筒法線方向 (SW_ANG_DEG=252.5°) へ 13.0×19.9mm の垂直穴を開口。さらに内側爪係合部のみ 45° セルフサポート屋根付きで壁厚 2.8mm → 1.8mm へ段落としし、斜め抜きしやすい硬さに調整。
      ・(v3.0継承) 前方下向き段差 ToF ホルダ (0x32) を前右斜め外寄り (ang=+53°, r=80mm 接線配置) へ移設し、
        モバイルバッテリー (Anker A1257) を USB ポート＝前方 (+Y) 向きで収めることで全 3 ポート
        (USB-C1 基板電源 / USB-A iPhone 給電 / USB-C2 外部 20W 充電) 前方に 33.5〜35.7mm の障害物ゼロ空間を確保。
      ・(v3.0継承) 背面パネル左後ろ (ang=231.5°: Z=39.6..53.6mm) に 45° セルフサポートの外部 USB-C 充電ポートクレードルを内蔵し、
        別体クランプ (ai_bot_rear_usbc_clamp.step) ＋ M3×10mm×2 で延長ケーブルを固定。基板受け棚せり出し量は 2.4mm。
    - iPhone 12 Pro クレードルは実測 (147.0×72.4×8.3mm 保護ガラス貼付) 準拠のドロップイン式（一体上フックを撤去し、
      横幅 148.0mm 維持・厚み内寸 9.4mm・左右エンドストッパー＋前面 L 字ガイド [高さ 26mm: 背面3眼+LiDARバンプ
      Z>=36.6・L字Lightning Z≈30..45・OLED表示領域を完全回避]・中央前面リップ撤去＋下受けトレイ前面低背化 Z=5.8mm
      [iPhone下端+3.8mm=ベゼル幅相当でOLED/ホームバー非干渉]・背面ソフト板バネ・下辺マナー/音量ボタン逃げ溝 1.6mm）。
      任意で横向き印刷の別体やわらかトップクリップ (ai_bot_cradle_clip.step) を背面 M3 ネジ 1 本で高さ調整後付け可能。
    - 下部シャーシは BASE_H=58mm（基板棚上 35.5mm 確保）・TTモーター実物ノギス計測準拠（前部突起込み 20.4mm /
      後部シリコンバンド＋左右フック込み 22.1mm 逃げ凹み＆45°ティアドロップ穴）・丸耳付き実物 GY-VL53L0XV2
      (25.0×11.8mm) 4個対応カードスロット＆耳受けホルダ・45°上部ガセットM3ボスを一体化し、Bambu Studio警告ゼロ。
    - 座標系（右手系・組立時基準）:
        +X : ロボット右側（画面側から見て左＝ノッチ側）
        -X : ロボット左側（画面側から見て右＝L字Lightning側）
        +Y : ロボット前面（画面側 / Front VL53L0X / 前部3mm浮きスキッド）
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
         下向き段差防止スタンドオフマウント×2（前: (+48.1, +63.9) 外寄り接線配置 / 後: (+31.0, -70.5), Z=8.0mm受光面で床距離24.0mm・Ø11.0mmストレート窓）。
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
        ・bottom / top / cradle_clip / rear_usbc_clamp / hardware : 無効 (なし / Z=0 完全フラット造形・Bambu Studio 警告ゼロ)
        ・cradle : ツリーサポート (自動 / tree(auto)) ※ 左右張り出しトレイ底面のみ

印刷統計（Bambu Studio 実スライス値 — P2S / 0.4mmノズル / 0.20mmピッチ / Arachne / 4ウォール）:
    [Bambu PETG HF / 20% Gyroid (clip・rear_usbc_clamp は 100% 直線)]
    - ai_bot_bottom.step: 印刷時間 約4時間34分（開始準備込 / 純造形 約4時間27分）、フィラメント使用量 198.38g（64.43m / 290層 / サポートなし・警告ゼロ）
    - ai_bot_top.step: 印刷時間 約2時間21分（開始準備込 / 純造形 約2時間14分）、フィラメント使用量 90.28g（29.32m / 34層 / サポートなし）
    - ai_bot_cradle.step: 印刷時間 約2時間13分（開始準備込 / 純造形 約2時間6分）、フィラメント使用量 46.69g（15.17m / 382層 / ツリーサポート有効・警告ゼロ）
    - ai_bot_rear_usbc_clamp.step: 印刷時間 約14分（開始準備込 / 純造形 約6分）、フィラメント使用量 2.31g（0.75m / 51層 / サポートなし・警告ゼロ）
    - ai_bot_hardware.step: 印刷時間 約19分（開始準備込 / 純造形 約12分）、フィラメント使用量 3.06g（0.99m / 65層 / サポートなし・警告ゼロ）
    - 必須5パーツ合計: 印刷時間 約9時間41分（開始準備込 / 純造形 約9時間5分）、フィラメント使用量 340.72g（110.66m）
    - [任意] ai_bot_cradle_clip.step: 印刷時間 約21分（純造形 約14分）、フィラメント使用量 2.11g（0.69m / 80層 / サポートなし）
    [Bambu PETG Translucent (半透明PETG) / 15% Gyroid (clip・rear_usbc_clamp は 100% 直線)]
    - ai_bot_bottom.step: 約8時間28分（純造形 約8時間21分）・191.43g / ai_bot_top.step: 約3時間41分・84.69g /
      ai_bot_cradle.step: 約2時間34分（純造形 約2時間26分）・44.54g (tree(auto)・警告ゼロ) / ai_bot_rear_usbc_clamp.step: 約17分（純造形 約9分）・2.25g /
      ai_bot_hardware.step: 約18分（純造形 約10分）・2.90g（必須5パーツ合計 約15時間18分・325.81g）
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
WHEEL_WALL_T = 2.8           # ホイールハウス内壁厚 (7ライン: M3ボルト頭 1.2mm 座ぐり込・タイヤ軸嵌合+1.2mm深化)
RIM_CHAMFER = 1.2            # Z=0外周の45°面取り（象の足防止＋ラグ引っ掛かり防止）

# PETG 嵌合クリアランス＆蓋リップ
PETG_CLEARANCE = 0.35
LID_LIP_T = 2.4              # 6ライン
LID_LIP_H = 2.4              # 12層

# モバイルバッテリー収納ポケット (Anker A1257: 114x71x16mm + 余裕 / USBポート＝前方 +Y 向き)
BATTERY_L = 116.0
BATTERY_W = 73.0
BATTERY_H = 16.5
BATTERY_OFFSET_Y = -1.5      # 後方へ 1.5mm 寄せ、前方 3 ポート空間を 33.5〜35.7mm 確保 (後方段差 ToF に対し +0.5mm 余裕)
PCB_SHELF_IN = 2.4           # 基板受け棚せり出し量 (内幅 68.2mm で着脱しやすく、72mm基板を4隅1.9mm確実支持＋棚下+1.3mm余裕)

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
WHEEL_INNER_X = 61.6         # タイヤ外端 64.4+1.5+25=90.9mm < R=94.0mm でバンパー保護維持＋内側に22.9mm空間確保
WHEEL_OUTER_WALL = WHEEL_INNER_X + WHEEL_WALL_T   # 64.4mm
TT_BOLT_COUNTERBORE_D = 6.6  # M3なべねじ(5.5mm)/DIN912(5.5mm)頭逃げ長穴幅
TT_BOLT_COUNTERBORE_DEPTH = 1.2  # タイヤ側壁からの座ぐり深さ (残肉厚 1.6mm = 4ライン)
WHEEL_WELL_HALF_Y = 36.5     # ホイールハウスY半長 (開口Y長 73.0mm)
BULKHEAD_T = 2.8             # ホイールハウス前後泥除け隔壁厚

# タミヤ ボールキャスター ITEM 70144 (高さ16mm構成 = H2+H3: 正三角形3穴 ノギス実測 R=9.50mm / PCD 19.0mm / 1辺16.45mm) & 前部スキッド (3mm浮かせ)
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
SKID_H = max(4.0, GROUND_DROP - 3.0)              # 13.0mm (床から3.0mm浮き: たわみ・公差・段差継ぎ目で引きずらない余裕設計)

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
CRADLE_TRAY_TOP_Z = 5.8      # 下受けトレイ前面壁上端Z (iPhone下端 Z=2.0mm から +3.8mm = 下辺ベゼル幅相当でOLED/ホームバー非干渉)
CRADLE_FRONT_LIP_T = 3.6     # 前面保持リップ・左右L字ガイド前壁厚
CRADLE_BACK_T = 5.2          # 背面支柱厚
CRADLE_RAIL_H = 74.0         # 背面支柱高さ (iPhone上端 Z=2.0+72.4=74.4mm 付近まで背面をフル支持)
CRADLE_CLIP_BOSS_Z = 63.0    # 任意後付けクリップ用 M3インサート中心 (ローカルZ, 背面側 -Y)
CRADLE_CLIP_W = 16.0         # 別体やわらかトップクリップ幅 (X=-8..+8mm: サイドボタン X=+15.3..+31.3 から7.3mm以上離隔)
CRADLE_SPRING_W = 11.0       # 背面一体ソフト板バネ幅 (厚さ1.6mm, 長さ32mm, 先端せり出し2.3mm -> 裸〜ガラスを~1Nで優しく保持)
CRADLE_SPRING_T = 1.6
CRADLE_SPRING_PROTRUDE = 2.3 # 背面壁 -pt/2 からの前方せり出し量 (自然有効幅 9.4-2.3=7.1mm < 裸7.4mm)
CRADLE_BUTTON_RELIEF = (6.0, 50.0, 1.6)  # 下辺マナー/音量ボタン帯 (X≈+9..+48mm) に1.6mm逃げ溝

# ToF レーザー測距センサー共通実測寸法 (DAOKAI GY-VL53L0XV2 × 4: ノギス実測確定値)
# 全長 25.1mm (中央矩形部 15.9mm) × 短辺 12.9mm / 2穴内縁 16.9mm・外縁 23.1mm -> ピッチ 20.0mm・穴径 Ø3.1mm (M3貫通可)
TOF_PCB_LEN = 25.1
TOF_PCB_BODY_LEN = 15.9
TOF_PCB_W = 12.9
TOF_HOLE_PITCH = 20.0        # 左右2穴中心間ピッチ (±10.0mm)
TOF_HOLE_D = 3.1             # 基板実測穴径 (M3ボルト貫通・M3頭掛かり)

# 水平前後 ToF マウント (0x30 Front / 0x31 Rear: 45°ペンタゴン窓 + 外壁M3×8mm貫通ボルト＆内側M3ナット2点留め)
TOF_WIN_W = 12.0             # 光学窓幅 (25° FoV 錐体 Ø6.6mm に対し約2倍余裕＆M3穴との肉厚 1.9mm 確保)
TOF_WIN_H = 10.0
TOF_WIN_Z = 26.0
HORIZ_TOF_FACE_Y = 89.0      # 基板前面（受光面）が密着する内側ボス平面 |Y| (外壁座ぐり 92.4mm との挟み厚 3.4mm)
HORIZ_TOF_SEAT_Y = 92.4      # 外壁側 M3 ボルト頭フラット座面 |Y| (曲面への片当たり防止、残肉 3.4mm + 基板1.6mm + ナット2.4mm = 7.4mm -> M3×8mm最適)
HORIZ_TOF_BOSS_X_IN = 6.4    # 内側ボス内端 |X| (光学窓 ±6.0mm と非干渉、M3穴内縁 8.3mm に対し 1.9mm 肉厚)
HORIZ_TOF_BOSS_X_OUT = 14.0  # 内側ボス外端 |X| (M3穴外縁 11.7mm に対し 2.3mm 肉厚)
HORIZ_TOF_BOSS_H = 11.0      # 内側ボス高さ (Z = 20.5..31.5mm、短辺12.9mmや配線に一切干渉しないオープン構造)

# 玄関段差防止・下向き ToF マウント (0x32 Front-Right / 0x33 Rear-Right: 垂直スタンドオフ×2 + M3ヒートセットインサート2点留め)
# ※ 4面ポケット壁を完全廃止し、短辺12.9mmの公差・はんだ膨らみ・配線干渉を原理的にゼロ化
# ※ 前方 (0x32) は前右斜め外寄り接線配置 (ang=+53°, r=80mm) を維持し、前方バッテリー 3 ポート帯 (|X|<=28mm) を完全開放
CLIFF_TOF_X = 31.0           # 後方 (0x33) X 座標（後部キャスター・TTモーター後端 Y=-59と完全非干渉）
CLIFF_TOF_Y = 70.5           # 後方 (0x33) |Y| 座標
CLIFF_FRONT_ANG_DEG = 53.0   # 前方 (0x32) 配置角 (+X軸基準: 接線配置で3ポート帯完全開放)
CLIFF_FRONT_R = 80.0         # 前方 (0x32) 中心半径 (最外端 r=84.7mm < 内壁91.2mm)
CLIFF_FRONT_X = CLIFF_FRONT_R * math.cos(math.radians(CLIFF_FRONT_ANG_DEG))   # +48.145mm
CLIFF_FRONT_Y = CLIFF_FRONT_R * math.sin(math.radians(CLIFF_FRONT_ANG_DEG))   # +63.891mm
CLIFF_FRONT_ROT_DEG = CLIFF_FRONT_ANG_DEG - 90.0                              # -37.0° (長辺が外周接線方向)
CLIFF_TOF_Z = 8.0            # センサー受光面高さ (FLOOR_T 3.0 + 5.0mm スタンドオフ = 25層・床まで 24.0mm: 35°キープアウト Ø9.04mm を余裕回避)
CLIFF_POST_R = 4.1           # 垂直スタンドオフ外半径 (Ø8.2mm: Ø4.6mm M3インサート周囲に 1.8mm = 4.5ライン肉厚・内側隙間 11.8mm)
CLIFF_APERTURE_R = 5.5       # 底面ストレート光学窓半径 (Ø11.0mm: 4.0mm受光窓基準で全角47.3°無遮蔽、スタンドオフ内縁 ±5.9mm との間に0.40mmランド確保)

# 背面 2 極電源スイッチ (uxcell KCD1-104 ノギス実測: フランジ 20.8×14.8mm/厚2.1mm, 胴体 18.7×12.6×14.4mm, 階段状ギザギザ爪 22.0mm/段差3.6mm)
# ※ 円筒外壁へ厳密垂直 (SW_ANG_DEG=252.5°) に貫通させ、縦穴 19.9mm (+1.2mm余裕) ＋ 内側爪係合部のみ 2.8->1.8mm 段落としで斜め抜きしやすい硬さに調整
SW_CUT_W = 13.0              # 胴体実測 12.6 + 0.4mm PETG余裕 (フランジ14.8mmで左右各0.9mm被り、実機摩擦ゼロぴったり)
SW_CUT_H = 19.9              # 胴体実測 18.7 + 1.2mm余裕 (フランジ20.8mmで上下各0.45mm被り / 爪22.0mmに対し各1.05mm掛かり / 斜め抜き時の下爪残り噛み軽減)
SW_CLAW_WALL_T = 1.8         # ギザギザ爪係合部の実効壁厚 (r=92.2..94.0mm: 2.8mm壁を内側1.0mm段落としし割れ・固着防止)
SW_RELIEF_H = 23.9           # 内側爪逃げポケット高さ (SW_CUT_H+4.0mm: 22.0mm爪が楽に開閉でき指/工具で安全脱着)
SW_ANG_DEG = 252.5           # 背面左・外壁垂直角 (X ≈ -28.3mm: 背面USB-C 231.5° と リアToF 270° の中間)
SW_OFFSET_X = RADIUS * math.cos(math.radians(SW_ANG_DEG))
SW_CENTER_Z = 26.0

# 背面パネル内蔵・外部 USB-C 充電ポートクレードル (sauyeal 0.25M L字延長ケーブル実測準拠 v3.2.3)
# 実測値: アルミ殻 12.4×6.7×23.0mm ＋ テーパー黒ゴムブーツ 10.0mm (計 33.0mm / 後端段差 7.0×6.4mm) / 網組ケーブル径 Ø4.6mm / オスL字前方突出 18.7mm
REAR_USBC_SHELL_W = 12.4
REAR_USBC_SHELL_H = 6.7
REAR_USBC_SHELL_L = 23.0
REAR_USBC_BOOT_L = 10.0
REAR_USBC_TOTAL_L = REAR_USBC_SHELL_L + REAR_USBC_BOOT_L  # 33.0mm
REAR_USBC_BOOT_END_W = 7.0   # 黒ゴム末端段差部の実測幅
REAR_USBC_BOOT_END_H = 6.4   # 黒ゴム末端段差部の実測厚
REAR_USBC_CABLE_DIA = 4.6    # 網組ケーブル本体の実測外径
A1257_LPLUG_PROTRUSION = 18.7  # Anker A1257 上向き(+Z)挿し時の前方飛び出し実測値

REAR_USBC_ANG_DEG = 231.5    # 215°ボス・KCD1-104電源SW(252.5°)・左TTモーター(22.1mmバンド)すべてと 0.00mm³ 非干渉
REAR_USBC_FLOOR_Z = 39.6     # USB-Cメス底面高さ (底リブ0.4+アルミ6.7+クランプ側リブ0.4+板3.2+M3頭3.0 = 53.3mm < 蓋リップ55.6mm)
REAR_USBC_POCKET_W = 12.8    # U溝内幅 (実測 12.4 + 0.4mm PETG余裕: 左右ガタゼロ)
REAR_USBC_CRADLE_W = 29.6    # クレードル全幅 (左右M3インサート u=±10.4mm 周囲に内壁1.7mm / 外壁2.1mm確保)
REAR_USBC_EAR_H = 7.0        # 耳上面 Z=46.6mm (上面 46.7mm より 0.1mm 低い耳＋0.4mmリブ＝0.5mm無反りプリロード密着)
REAR_USBC_R_IN = 77.4        # クレードル内端半径 (内壁91.2mmから13.8mm＋外壁2.8mm＝16.6mm支持、45°下面ガセットでサポート不要)
REAR_USBC_INSERT_U = 10.4    # M3インサート中心の接線方向オフセット (ピッチ 20.8mm)
REAR_USBC_INSERT_R = 83.8    # M3インサート中心半径 (曲面内壁 u=±14.8 で r=89.99mm に対し余裕確保)
REAR_USBC_CLAMP_T = 3.2      # 別体クランプ押さえ板厚 (0.20mm × 16層)
REAR_USBC_CLAMP_D = 10.4     # クランプ主翼奥行き (r = 78.6..89.0mm: 曲面内壁 89.99mm と +0.99mm 非干渉)
REAR_USBC_CLAMP_RIB_H = 0.4  # クランプ下面のアルミ押さえリブ高 (2層)
REAR_USBC_BACKSTOP_R = 60.5  # 押し込み防止背当て壁の内面半径 (外壁 93.8 - 33.3mm: 先端面一＆33.0mm黒ゴム末端段差を物理受け)
REAR_USBC_BACKSTOP_T = 2.4   # 背当て壁厚 (6ライン: r_out=58.1mm へスリム化し基板上空余裕を拡大)
REAR_USBC_BACKSTOP_H = 7.0   # 背当て壁高さ (クランプ下面 Z=47.1mm から下へ 7.0mm → Z=40.1mm)
REAR_USBC_BACKSTOP_W = 13.0  # 後方延長アーム＆背当て壁幅 (左右肩幅 各4.0mm で 7.0×6.4mm ゴム末端を対称支持)
REAR_USBC_CABLE_SLOT_W = 5.0 # 網組ケーブル逃げ U 字スリット幅 (実測 Ø4.6 + 0.4mm余裕、7.0mmゴム末端を左右各1.0mm物理阻止)
REAR_USBC_CABLE_SLOT_BRIDGE = 0.8  # スリット根元連結ブリッジ増肉 (スリット天井 Z=46.3mm > Ø4.6ケーブル上端 Z=45.65mm)
REAR_USBC_SLOT_CHAMFER = 1.4 # スリット内角後端の 45° 縦面取り（左回廊へのケーブル曲げR確保＆擦れ防止）
REAR_USBC_CLAMP_Y_SHIFT = (
    (REAR_USBC_BACKSTOP_R - REAR_USBC_BACKSTOP_T - REAR_USBC_INSERT_R)
    + (REAR_USBC_CLAMP_D / 2.0)
) / 2.0                      # -10.25mm (XY原点中心化オフセット)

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
                # M3固定穴 (Y=-20.6mm) より後ろの Y=-25.5..-40.5mm 区間を内面から深さ1.8mm逃がし、上端は45°テーパーで抜く
                recess_depth = 1.8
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
        post_y_tab = 8.5             # 短辺中央 60.4mm を開放し Anker A1257 の全 3 USB ポート干渉を回避
        post_t = 2.2                 # 外側面 |X|=38.7mm: 後部22.1mmモーターバンドに対し 63.6-38.7 = 24.9mm (+2.8mm余裕) を確保
        post_h = 11.0
        shelf_len = 10.0             # |Y|=41.5..51.5mm（基板中心 Y=0 基準・ストッパー突起 48..51mm も100%着地）
        shelf_in = PCB_SHELF_IN      # 2.4mm (内幅 68.2mm: PETG 弾性着脱しやすく棚下 +1.3mm 余裕)
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                cx = sx * (BATTERY_W / 2.0)
                cy = BATTERY_OFFSET_Y + sy * (BATTERY_L / 2.0)
                # X側コーナー壁 (内端 |Y|=40.5mm からバッテリー外端 cy+sy*post_t まで連続支持)
                y_inner = sy * 40.5
                y_outer = cy + sy * post_t
                x_wall_len = abs(y_outer - y_inner)
                x_wall_cy = (y_inner + y_outer) / 2.0
                with Locations((cx + sx * post_t / 2.0, x_wall_cy, FLOOR_T)):
                    Box(
                        post_t,
                        x_wall_len,
                        PCB_SHELF_Z - FLOOR_T + 3.0,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )
                # Y側コーナー爪 (端のみ優しく保持し前方 3 USB ポート群をフルオープン化)
                with Locations((cx - sx * (post_y_tab / 2.0 - post_t), cy + sy * post_t / 2.0, FLOOR_T)):
                    Box(post_y_tab, post_t, post_h, align=(Align.CENTER, Align.CENTER, Align.MIN))

                # 真45°サポート不要の基板受け棚 (ΔX=2.8mm, ΔZ=2.8mm, 基板中心 Y=0 対称配置 |Y|=41.5..51.5mm)
                shelf_y = sy * 46.5
                x_wall = cx + sx * 0.4
                x_tip = cx - sx * shelf_in
                taper_h = abs(x_wall - x_tip)  # 2.8mm (きっちり45.0°)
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

                # Y方向 位置決めストッパー突起 (|Y|=48..51mm, 棚先端 |X|=34.1mm と面一)
                with Locations((cx - sx * (shelf_in / 2.0), sy * 49.5, PCB_SHELF_Z)):
                    Box(shelf_in, 3.0, 3.2, align=(Align.CENTER, Align.CENTER, Align.MIN))

        # 7. 前後 水平 VL53L0X (GY-VL53L0XV2: 20.0mmピッチ Ø3.1mm) 45°ペンタゴン窓 & 左右2穴M3ネジ止めボス
        boss_z_bot = TOF_WIN_Z - HORIZ_TOF_BOSS_H / 2.0            # 20.5mm
        boss_z_top = TOF_WIN_Z + HORIZ_TOF_BOSS_H / 2.0            # 31.5mm
        boss_w = HORIZ_TOF_BOSS_X_OUT - HORIZ_TOF_BOSS_X_IN        # 7.6mm
        boss_cx_abs = (HORIZ_TOF_BOSS_X_IN + HORIZ_TOF_BOSS_X_OUT) / 2.0  # 10.2mm
        wall_inner_r = RADIUS - WALL_T                             # 91.2mm
        for sy in (1.0, -1.0):
            # 7a. 内側フラットボス × 2 (X = ±10.0mm 付近, 外壁から厳密45°テーパーで立ち上がるサポート不要形状)
            y_wall = sy * (wall_inner_r + 1.2)
            y_face = sy * HORIZ_TOF_FACE_Y
            dy_taper = abs(y_wall - y_face)
            pts = [
                (y_wall, boss_z_bot - dy_taper),
                (y_face, boss_z_bot),
                (y_face, boss_z_top),
                (y_wall, boss_z_top),
            ]
            for sx in (-1.0, 1.0):
                with BuildPart(mode=Mode.PRIVATE) as h_boss:
                    with BuildSketch(
                        Plane(origin=(sx * boss_cx_abs, 0.0, 0.0), x_dir=(0, 1, 0), z_dir=(1, 0, 0))
                    ):
                        Polygon(*pts)
                    extrude(amount=boss_w / 2.0, both=True)
                    Cylinder(
                        radius=RADIUS - 0.2,
                        height=BASE_H,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                        mode=Mode.INTERSECT,
                    )
                add(h_boss.part)

            # 7b. 外壁側 12mm幅 光学窓くり抜き（上辺45°切妻屋根ペンタゴンで水平ブリッジ完全撤廃）
            # ※ 右手系: x_dir=(1,0,0), z_dir=(0,-1,0) -> y_dir = z_dir × x_dir = (0,0,+1) = World +Z
            hw = TOF_WIN_W / 2.0
            z_bot = TOF_WIN_Z - TOF_WIN_H / 2.0
            z_eave = TOF_WIN_Z + 3.5
            z_peak = z_eave + hw  # ΔZ = ΔX = 6.0mm (厳密45.0°, 頂点 Z=35.5mm)
            with BuildSketch(
                Plane(origin=(0.0, sy * (RADIUS - WALL_T / 2.0), 0.0), x_dir=(1, 0, 0), z_dir=(0, -1, 0))
            ):
                Polygon(
                    (-hw, z_bot),
                    (hw, z_bot),
                    (hw, z_eave),
                    (0.0, z_peak),
                    (-hw, z_eave),
                )
            extrude(amount=WALL_T + 10.0, both=True, mode=Mode.SUBTRACT)

            # 7c. 左右 2 穴 M3 通し穴 (45°ティアドロップ Ø3.4mm) ＋ 外壁側 M3 ボルト頭フラット座面 (45°屋根 Ø6.4mm)
            hole_r = M3_CLEAR_D / 2.0
            seat_r = (M3_HEAD_D + 0.2) / 2.0  # Ø6.4mm
            hole_apex = hole_r * math.sqrt(2.0)
            hole_t = hole_r / math.sqrt(2.0)
            seat_apex = seat_r * math.sqrt(2.0)
            seat_t = seat_r / math.sqrt(2.0)
            for sx in (-1.0, 1.0):
                hx = sx * (TOF_HOLE_PITCH / 2.0)
                # M3 通し穴 (ティアドロップ)
                with BuildSketch(
                    Plane(origin=(hx, sy * HORIZ_TOF_FACE_Y, TOF_WIN_Z), x_dir=(1, 0, 0), z_dir=(0, -1, 0))
                ):
                    Circle(hole_r)
                    Polygon((-hole_t, hole_t), (hole_t, hole_t), (0.0, hole_apex))
                extrude(amount=12.0, both=True, mode=Mode.SUBTRACT)
                # 外壁側フラット座面 (|Y| = HORIZ_TOF_SEAT_Y = 92.4mm より外側を水平カット)
                with BuildSketch(
                    Plane(
                        origin=(hx, sy * HORIZ_TOF_SEAT_Y, TOF_WIN_Z),
                        x_dir=(1, 0, 0),
                        z_dir=(0, sy, 0),
                    )
                ):
                    Circle(seat_r)
                    Polygon((-seat_t, -sy * seat_t), (seat_t, -sy * seat_t), (0.0, -sy * seat_apex))
                extrude(amount=4.0, mode=Mode.SUBTRACT)

        # 8. 背面 2 極電源ロッカースイッチ穴 (uxcell KCD1-104: 13.0×19.9mm・外壁に厳密垂直な放射方向カット ＋ 内側爪逃げ段落とし)
        #    ローカル +X=半径外向き, +Y=接線幅(SW_CUT_W), +Z=高さ(SW_CUT_H)
        with Locations(Rot(Z=SW_ANG_DEG) * Pos(RADIUS - WALL_T / 2.0, 0.0, SW_CENTER_Z)):
            Box(
                WALL_T + 10.0,
                SW_CUT_W,
                SW_CUT_H,
                align=(Align.CENTER, Align.CENTER, Align.CENTER),
                mode=Mode.SUBTRACT,
            )

        # 8b. スイッチ内側 爪係合部段落とし (壁厚 2.8mm -> 1.8mm、上端厳密 45° 屋根でサポート不要)
        sw_r_relief = RADIUS - SW_CLAW_WALL_T           # 92.2mm
        sw_r_in_clear = RADIUS - WALL_T - 3.0           # 88.2mm
        sw_z_bot = SW_CENTER_Z - SW_RELIEF_H / 2.0      # 14.05mm
        sw_z_top = SW_CENTER_Z + SW_RELIEF_H / 2.0      # 37.95mm
        sw_taper_h = 1.4                                # 曲面内壁 (u=±6.5でr=90.97mm) まで厳密45°で抜く高さ
        with BuildPart(mode=Mode.PRIVATE) as local_sw_relief:
            with BuildSketch(Plane.XZ):
                Polygon(
                    (sw_r_in_clear, sw_z_bot),
                    (sw_r_relief, sw_z_bot),
                    (sw_r_relief, sw_z_top),
                    (sw_r_relief - sw_taper_h, sw_z_top + sw_taper_h),
                    (sw_r_in_clear, sw_z_top + sw_taper_h),
                )
            extrude(amount=SW_CUT_W / 2.0, both=True)
        add(local_sw_relief.part.rotate(Axis.Z, SW_ANG_DEG), mode=Mode.SUBTRACT)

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
                # 90°/270° (前後水平ToFスロット真上) は +4.0mm 上げて Z=40.4mm 開始 (r=90.2 で Z=41.8, r=80.7 インサート下残肉 1.7mm)
                z_wall_start = 40.4 if ang in (90.0, 270.0) else 36.4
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

        # 11. 玄関段差防止・下向き VL53L0X マウント (20.0mmピッチ 低背垂直スタンドオフ×2 + M3ヒートセットインサート2点留め)
        #     受光面 Z=8.0mm（床まで 24.0mm）＆ 中央ストレート Ø11.0mm 光学窓により、4.0mm 受光窓基準で全角 47.3° の無遮蔽視野を確保
        #     （ST AN4907 35° キープアウト Ø9.04mm を大きく包含し、半透明 PETG の迷光反射・短辺干渉を原理的にゼロ化）
        cliff_placements = (
            (CLIFF_FRONT_X, CLIFF_FRONT_Y, CLIFF_FRONT_ROT_DEG),
            (CLIFF_TOF_X, -CLIFF_TOF_Y, 0.0),
        )
        for cx, cy, rot_deg in cliff_placements:
            pose = Pos(cx, cy, 0.0) * Rot(Z=rot_deg)
            # 11a. 左右2本の垂直スタンドオフ (X_local = ±10.0mm, Ø8.2mm, Z = FLOOR_T..CLIFF_TOF_Z)
            with BuildPart(mode=Mode.PRIVATE) as c_posts:
                for sx in (-1.0, 1.0):
                    with Locations(pose * Pos(sx * (TOF_HOLE_PITCH / 2.0), 0.0, FLOOR_T)):
                        Cylinder(
                            radius=CLIFF_POST_R,
                            height=CLIFF_TOF_Z - FLOOR_T,
                            align=(Align.CENTER, Align.CENTER, Align.MIN),
                        )
                Cylinder(
                    radius=RADIUS - 0.2,
                    height=BASE_H,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.INTERSECT,
                )
            add(c_posts.part)

            # 11b. 中央ストレート光学貫通窓 (Ø11.0mm: 内側スタンドオフ隙間 11.8mm の内側に 0.40mm ランドを残し削り込みゼロ)
            with Locations(pose * Pos(0.0, 0.0, -0.5)):
                Cylinder(
                    radius=CLIFF_APERTURE_R,
                    height=FLOOR_T + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

            # 11c. 上端 M3 ヒートセットインサート穴 (Ø4.6×5.0mm) ＋ 45°無オーバーハング遷移コーン ＋ 下部貫通逃げ穴 (Ø3.4mm)
            #      M3×6〜8mm 上止め（床側非突出）・底面からの M3×10mm ボルト＋上側ナット留め両対応
            trans_h = (M3_INSERT_D - M3_CLEAR_D) / 2.0  # 0.6mm (厳密45.0°上向きテーパー)
            for sx in (-1.0, 1.0):
                px_loc = pose * Pos(sx * (TOF_HOLE_PITCH / 2.0), 0.0, CLIFF_TOF_Z - M3_INSERT_DEPTH)
                with Locations(px_loc):
                    Cylinder(
                        radius=M3_INSERT_D / 2.0,
                        height=M3_INSERT_DEPTH + 0.5,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                        mode=Mode.SUBTRACT,
                    )
                with Locations(pose * Pos(sx * (TOF_HOLE_PITCH / 2.0), 0.0, FLOOR_T - trans_h)):
                    Cone(
                        bottom_radius=M3_CLEAR_D / 2.0,
                        top_radius=M3_INSERT_D / 2.0,
                        height=trans_h,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                        mode=Mode.SUBTRACT,
                    )
                with Locations(pose * Pos(sx * (TOF_HOLE_PITCH / 2.0), 0.0, -0.5)):
                    Cylinder(
                        radius=M3_CLEAR_D / 2.0,
                        height=FLOOR_T + 0.5,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                        mode=Mode.SUBTRACT,
                    )

        # 12. 背面パネル内蔵・外部 USB-C 充電ポートクレードル (ang=231.5°: sauyeal 0.25M 実測準拠・45°セルフサポート)
        #     ローカル座標: +X=外向き半径方向, +Y=反時計回り接線方向, +Z=上方向
        usbc_r_wall = RADIUS - 0.8  # 93.2mm (外筒肉内へ確実に食い込ませて Cylinder 交差)
        usbc_z_ear = REAR_USBC_FLOOR_Z + REAR_USBC_EAR_H       # 46.6mm
        usbc_z_bot_in = REAR_USBC_FLOOR_Z - 2.6                # 37.0mm (底肉厚 2.6mm)
        usbc_z_bot_wall = usbc_z_bot_in - (usbc_r_wall - REAR_USBC_R_IN)  # 21.2mm (厳密45.0°下面ガセット)
        with BuildPart(mode=Mode.PRIVATE) as local_usbc:
            # 12a. クレードル本体＋厳密45.0°下面ガセット
            with BuildSketch(Plane.XZ):
                Polygon(
                    (REAR_USBC_R_IN, usbc_z_bot_in),
                    (REAR_USBC_R_IN, usbc_z_ear),
                    (usbc_r_wall, usbc_z_ear),
                    (usbc_r_wall, usbc_z_bot_wall),
                )
            extrude(amount=REAR_USBC_CRADLE_W / 2.0, both=True)

            # 12b. 中央 U 字ポケット (幅 12.8mm、上向き開放で sauyeal 12.4mm アルミ殻をガタゼロ収容)
            with Locations(((REAR_USBC_R_IN + usbc_r_wall) / 2.0, 0.0, REAR_USBC_FLOOR_Z)):
                Box(
                    (usbc_r_wall - REAR_USBC_R_IN) + 2.0,
                    REAR_USBC_POCKET_W,
                    usbc_z_ear - REAR_USBC_FLOOR_Z + 4.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

            # 12c. 底面滑り止めリブ × 2本 (高さ 0.4mm × 幅 1.6mm)
            for ridge_r in (REAR_USBC_INSERT_R - 2.6, REAR_USBC_INSERT_R + 2.6):
                with Locations((ridge_r, 0.0, REAR_USBC_FLOOR_Z - 0.1)):
                    Box(
                        1.6,
                        REAR_USBC_POCKET_W - 0.8,
                        0.5,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )

            # 12d. 左右耳 M3 ヒートセットインサート穴 (Ø4.6×5.0mm) ＋ 下部ネジ先端逃げ穴 (Ø3.6×5.0mm)
            #      ※ 深さ計 10.0mm により M3×10mm ボルトが 3.2mm クランプ＋0.5mm 隙間で 6.3mm 掛かり底突きゼロ
            for su in (-1.0, 1.0):
                uy = su * REAR_USBC_INSERT_U
                with Locations((REAR_USBC_INSERT_R, uy, usbc_z_ear - M3_INSERT_DEPTH)):
                    Cylinder(
                        radius=M3_INSERT_D / 2.0,
                        height=M3_INSERT_DEPTH + 0.6,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                        mode=Mode.SUBTRACT,
                    )
                with Locations((REAR_USBC_INSERT_R, uy, usbc_z_ear - M3_INSERT_DEPTH - 5.0)):
                    Cylinder(
                        radius=3.6 / 2.0,
                        height=5.5,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                        mode=Mode.SUBTRACT,
                    )

        placed_usbc = local_usbc.part.rotate(Axis.Z, REAR_USBC_ANG_DEG)
        with BuildPart(mode=Mode.PRIVATE) as rear_usbc_cradle:
            add(placed_usbc)
            Cylinder(
                radius=RADIUS - 0.2,
                height=BASE_H,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.INTERSECT,
            )
        add(rear_usbc_cradle.part)

        # 12e. 外壁 USB-C 挿入口貫通窓 (幅 12.8mm × 下辺 Z=39.6mm〜軒 Z=47.0mm＋厳密 45° 上部面取り頂点 Z=50.6mm)
        #      ※ 上辺マイクロブリッジ幅 5.6mm のみでサポート不要・Bambu Studio 警告ゼロ、蓋リップ (Z=55.6mm) から +5.0mm 離隔
        #      ※ sauyeal メスアルミ殻 (12.4×6.7mm) が底リブ上 (Z=40.0..46.7mm) で四隅まで 0.0mm³ 完全無干渉
        usbc_hw = REAR_USBC_POCKET_W / 2.0      # 6.4mm
        usbc_z_bot = REAR_USBC_FLOOR_Z          # 39.6mm
        usbc_z_eave = REAR_USBC_FLOOR_Z + 7.4   # 47.0mm (シェル上端 46.7mm + 0.3mm余裕)
        usbc_chamfer = 3.6                      # 45° 面取り -> 上辺幅 5.6mm、頂点 Z=50.6mm
        with BuildPart(mode=Mode.PRIVATE) as local_usbc_win:
            with BuildSketch(
                Plane(origin=(RADIUS - WALL_T / 2.0, 0.0, 0.0), x_dir=(0, 1, 0), z_dir=(1, 0, 0))
            ):
                Polygon(
                    (-usbc_hw, usbc_z_bot),
                    (usbc_hw, usbc_z_bot),
                    (usbc_hw, usbc_z_eave),
                    (usbc_hw - usbc_chamfer, usbc_z_eave + usbc_chamfer),
                    (-(usbc_hw - usbc_chamfer), usbc_z_eave + usbc_chamfer),
                    (-usbc_hw, usbc_z_eave),
                )
            extrude(amount=WALL_T + 8.0, both=True)
        add(local_usbc_win.part.rotate(Axis.Z, REAR_USBC_ANG_DEG), mode=Mode.SUBTRACT)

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

        # 4. 下受けトレイ (Z = tray_bottom_z..CRADLE_TRAY_TOP_Z=5.8, Y = y_back_out .. y_front_out)
        #    ※ 中央出っ張り (70mm×Z=14) を撤廃し、下辺ベゼル幅相当 (+3.8mm) のみで前倒れを防止
        tray_h = CRADLE_TRAY_TOP_Z - tray_bottom_z
        tray_cy = (y_back_out + y_front_out) / 2.0
        tray_depth_y = y_front_out - y_back_out
        with Locations((0.0, tray_cy, (tray_bottom_z + CRADLE_TRAY_TOP_Z) / 2.0)):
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

        # 6. iPhone ドロップイン溝 (幅 IPHONE_W=148.0, 厚み pt=9.4) と下辺ボタン逃げ溝をくり抜き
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


def build_rear_usbc_clamp():
    """
    下部シャーシ背面 USB-C 充電ポート用の押さえクランプ＋狭口 5.0mm Uスリット背当て壁を生成する（Z=0 完全フラット・サポート不要）。
    sauyeal 0.25M L字延長ケーブル（アルミ殻 12.4×6.7×23.0mm＋テーパー黒ゴム 10.0mm＝計 33.0mm / 末端段差 7.0×6.4mm / 網組径 Ø4.6mm）を
    背面クレードルへ上から落とし、本パーツ＋M3×10mm ボルト×2 で真上から締め付ける。
    後方ブリッジ先端の背当て壁（r=60.5mm, 壁厚 2.4mm）に設けた幅 5.0mm の狭い U 字スリットが Ø4.6mm 網組ケーブルのみを逃がし、
    7.0×6.4mm の黒ゴム末端段差を左右各 1.0mm の肩で確実にブロックする。スリット後端の両縦角を 45° 面取り (1.4mm) 済み。
    """
    y_stop_in = REAR_USBC_BACKSTOP_R - REAR_USBC_INSERT_R       # -23.3mm (33.0mm黒ゴム末端段差受け面)
    y_stop_out = y_stop_in - REAR_USBC_BACKSTOP_T               # -25.7mm
    wall_top_z = REAR_USBC_CLAMP_T + REAR_USBC_BACKSTOP_H       # 10.2mm

    with BuildPart() as part:
        # 1. 主翼クランプ板 (X=±14.8mm, Y=±5.2mm, Z=0..3.2mm) ＋ 後方延長ブリッジ (X=±6.5mm, Y=-25.7..0.0mm)
        with BuildSketch(Plane.XY):
            RectangleRounded(REAR_USBC_CRADLE_W, REAR_USBC_CLAMP_D, radius=2.0)
        extrude(amount=REAR_USBC_CLAMP_T)

        with Locations((0.0, y_stop_out / 2.0, 0.0)):
            Box(
                REAR_USBC_BACKSTOP_W,
                -y_stop_out,
                REAR_USBC_CLAMP_T,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
            )

        # Z=0 外周面取り（M3穴・リブ追加前に実施）
        z0_edges = part.edges().filter_by(lambda e: abs(e.center().Z) < 0.01)
        if z0_edges:
            chamfer(z0_edges, length=0.4)

        # 2. USB-C アルミ殻上面への食い込み押さえリブ × 2本 (印刷時は上向き Z=3.2..3.6mm → サポート不要！)
        for ry in (-2.6, 2.6):
            with Locations((0.0, ry, REAR_USBC_CLAMP_T - 0.1)):
                Box(
                    REAR_USBC_POCKET_W - 0.8,
                    1.6,
                    REAR_USBC_CLAMP_RIB_H + 0.1,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )

        # 3. 左右対称 5.0mm U字スリット背当て壁 (7.0×6.4mm黒ゴム末端を左右肩各4.0mmで物理阻止、後端両角 1.4mm 45°面取り付)
        with BuildPart(mode=Mode.PRIVATE) as wall:
            with Locations((0.0, (y_stop_out + y_stop_in) / 2.0, REAR_USBC_CLAMP_T - 0.1)):
                Box(
                    REAR_USBC_BACKSTOP_W,
                    REAR_USBC_BACKSTOP_T,
                    REAR_USBC_BACKSTOP_H + 0.1,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
            with Locations((0.0, (y_stop_out + y_stop_in) / 2.0, REAR_USBC_CLAMP_T + REAR_USBC_CABLE_SLOT_BRIDGE)):
                Box(
                    REAR_USBC_CABLE_SLOT_W,
                    REAR_USBC_BACKSTOP_T + 1.0,
                    wall_top_z - (REAR_USBC_CLAMP_T + REAR_USBC_CABLE_SLOT_BRIDGE) + 1.0,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )
            slot_rear_edges = wall.edges().filter_by(
                lambda e: abs(abs(e.center().X) - REAR_USBC_CABLE_SLOT_W / 2.0) < 0.05
                and abs(e.center().Y - y_stop_out) < 0.05
                and e.length > 5.0
            )
            if slot_rear_edges:
                chamfer(slot_rear_edges, length=REAR_USBC_SLOT_CHAMFER)
        add(wall.part)

        # 4. 左右 M3 貫通穴 × 2 (ピッチ 20.8mm)
        for sx in (-1.0, 1.0):
            with Locations((sx * REAR_USBC_INSERT_U, 0.0, -0.5)):
                Cylinder(
                    radius=M3_CLEAR_D / 2.0,
                    height=REAR_USBC_CLAMP_T + 1.5,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

    centered = part.part.translate((0.0, -REAR_USBC_CLAMP_Y_SHIFT, 0.0))
    centered.label = "ai_bot_rear_usbc_clamp"
    return centered


def build_bottom_hardware():
    """底面パーツ（前部 3mm 浮かせスキッド＋必要時キャスタースペーサー）を生成する。"""
    dome_r = 4.0
    body_h = max(1.0, SKID_H - dome_r)  # 9.0mm

    with BuildPart() as part:
        # フランジ＋スキッド柱
        with BuildSketch(Plane.XY):
            SlotOverall(32.0, 12.0)
        extrude(amount=body_h)
        bottom_edges = part.edges().filter_by(lambda e: abs(e.center().Z) < 0.01)
        chamfer(bottom_edges, length=0.8)

        # 滑らかな丸型カプセル先端 (最頂部 Z = body_h + dome_r = SKID_H = 13.0mm)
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
    """全パーツ（6 STEP: 必須5パーツ＋任意後付けクレードルクリップ）を構築し、STEP ファイルとして保存する。"""
    target_dir = out_dir or os.path.dirname(os.path.abspath(__file__))
    os.makedirs(target_dir, exist_ok=True)

    parts = {
        "ai_bot_bottom.step": build_bottom_chassis(),
        "ai_bot_top.step": build_top_cover(),
        "ai_bot_cradle.step": build_iphone_cradle(),
        "ai_bot_cradle_clip.step": build_cradle_clip(),
        "ai_bot_rear_usbc_clamp.step": build_rear_usbc_clamp(),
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
