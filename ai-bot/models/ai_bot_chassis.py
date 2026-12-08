"""
AI Bot — iPhone 11 × 2WD Round Chassis (build123d Parametric Model)

設計要件:
    - iPhone 11（無印）を顔兼デュアルカメラ（前=顔認識 / 後=周囲認識）として搭載する
      直径188mmの安全丸型バンパー 2WD 自律コンパニオンロボット用シャーシ一式。
    - 座標系（右手系・組立時基準）:
        +X : ロボット右側（画面側から見て左＝ノッチ側）
        -X : ロボット左側（画面側から見て右＝L字Lightning側）
        +Y : ロボット前面（画面側 / Front VL53L0X / 前部1mm浮きスキッド）
        -Y : ロボット背面（背面超広角カメラ側 / Rear VL53L0X / タミヤ70144キャスター / 電源SW）
        +Z : 上方向
    - 全5パーツ（オプションのゆめかわうさ耳含む）を Bambu Lab P2S（256×256mm ビルドプレート）で単一印刷でき、
      下部シャーシ・上部カバー・底面スキッド・ゆめかわうさ耳はサポート不要で造形可能。
      上部カバーは天面を Z=0（テクスチャードPEIプレート密着側）へ事前反転済みで、
      外周M3固定穴にもブリッジ不要の45°セルフサポート座ぐりを採用。
    - OpenSCAD v1.0 からの全面刷新点:
      1) build123d による B-Rep STEP 出力（Bambu Studio / Autodesk Fusion へ無劣化取込）。
      2) ホイールハウス上部開放＆前後泥除け隔壁により 73mm 宙浮きブリッジを撤廃し、防塵性と剛性を両立。
      3) MERCURY TT ギヤードモーター (118271) の実測準拠マウント（上下17.5mmピッチ M3長穴＋位置決めボス逃げ）。
      4) 上部カバー内縁嵌合リップ（PETGクリアランス 0.35mm）のホイールハウス・ボス干渉逃がし。
      5) iPhone 11 クレードル下部の 45° 補強ガセット＋45° 面取り放熱窓。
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
        ・bottom / top / hardware / kawaii_ears : 無効 (なし / サポート不要造形)
        ・cradle : ツリーサポート (自動 / tree(auto)) ※ 上部フック等の最小限部分のみ

印刷統計（Bambu Studio 実スライス値 — P2S / 0.4mmノズル / 0.20mmピッチ / Bambu PETG HF）:
    - ai_bot_bottom.step: 印刷時間 約4時間39分（開始準備込 / 純造形 約4時間32分）、フィラメント使用量 213.81g（270層 / サポートなし）
    - ai_bot_top.step: 印刷時間 約2時間20分（開始準備込 / 純造形 約2時間13分）、フィラメント使用量 90.28g（34層 / サポートなし）
    - ai_bot_cradle.step: 印刷時間 約2時間24分（開始準備込 / 純造形 約2時間16分）、フィラメント使用量 54.33g（460層 / ツリーサポート有効）
    - ai_bot_hardware.step: 印刷時間 約21分（開始準備込 / 純造形 約14分）、フィラメント使用量 3.58g（75層 / サポートなし）
    - ai_bot_kawaii_ears.step: 印刷時間 約1時間2分（開始準備込 / 純造形 約55分）、フィラメント使用量 15.08g（272層 / サポートなし）
    - 5パーツ合計: 印刷時間 約10時間47分（開始準備込 / 純造形 約10時間10分）、フィラメント使用量 377.08g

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
BASE_H = 54.0                # 下部シャーシ高さ (270層)
TOP_H = 4.4                  # 上部カバー板厚 (22層)
WALL_T = 2.8                 # 外周壁厚 (7ライン)
FLOOR_T = 3.0                # 底板厚 (15層)
WHEEL_WALL_T = 3.2           # ホイールハウス内壁厚 (8ライン)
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
WHEEL_INNER_X = 61.0
WHEEL_OUTER_WALL = WHEEL_INNER_X + WHEEL_WALL_T   # 64.2mm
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

# iPhone 11 無印 (150.9 x 75.7 x 8.3 mm + 余裕)
IPHONE_W = 152.2
IPHONE_H = 77.0
IPHONE_T = 9.2
IPHONE_TILT_DEG = 18.0
CRADLE_TILT_ORIGIN = (0.0, -2.0, 7.5)

# ToF センサー (GY-VL53L0XV2) 窓サイズ & スイッチ (115740)
TOF_WIN_W = 14.0
TOF_WIN_H = 10.0
TOF_WIN_Z = 26.0
SW_CUT_W = 13.4
SW_CUT_H = 19.4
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
                for sz in (-1.0, 1.0):
                    slot_z = TT_SHAFT_Z + sz * (TT_MOUNT_Z_PITCH / 2.0)
                    with Locations(Plane(origin=(sx * wall_cx, TT_MOUNT_Y, slot_z),
                                         x_dir=(0, 1, 0), z_dir=(1, 0, 0))):
                        with BuildSketch():
                            SlotOverall(8.0, M3_CLEAR_D)
                        extrude(amount=WHEEL_WALL_T + 4.0, both=True, mode=Mode.SUBTRACT)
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
        post_t = 3.0
        post_h = 11.0
        shelf_len = 9.0
        shelf_in = 3.2
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                cx = sx * (BATTERY_W / 2.0)
                cy = BATTERY_OFFSET_Y + sy * (BATTERY_L / 2.0)
                # X側コーナー壁 (高さ PCB_SHELF_Z + 3.0)
                with Locations((cx + sx * post_t / 2.0, cy - sy * (post_w / 2.0 - post_t), FLOOR_T)):
                    Box(
                        post_t,
                        post_w,
                        PCB_SHELF_Z - FLOOR_T + 3.0,
                        align=(Align.CENTER, Align.CENTER, Align.MIN),
                    )
                # Y側コーナー爪
                with Locations((cx - sx * (post_w / 2.0 - post_t), cy + sy * post_t / 2.0, FLOOR_T)):
                    Box(post_w, post_t, post_h, align=(Align.CENTER, Align.CENTER, Align.MIN))

                # 45°サポート不要の基板受け棚 (断面 Polygon -> extrude でクリーン造形)
                shelf_y = cy - sy * 12.0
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

        # 7. 前後 VL53L0X ToF センサー窓くり抜き & 垂直ガイドレール
        for sy in (1.0, -1.0):
            with Locations((0.0, sy * (RADIUS - WALL_T / 2.0), TOF_WIN_Z)):
                Box(
                    TOF_WIN_W,
                    WALL_T + 10.0,
                    TOF_WIN_H,
                    align=(Align.CENTER, Align.CENTER, Align.CENTER),
                    mode=Mode.SUBTRACT,
                )
            inner_y = sy * (RADIUS - WALL_T - 2.3)
            for sx in (-1.0, 1.0):
                with Locations((sx * 12.2, inner_y, FLOOR_T)):
                    Box(3.0, 4.8, 28.0, align=(Align.CENTER, Align.CENTER, Align.MIN))

        # 8. 背面電源ロッカースイッチ穴 (ミヤマ DS-850K-S-ON-K: 13.4 x 19.4mm)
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
    """iPhone 11 クレードル（18°上向き傾斜・背面カメラ完全露出・45°補強ガセット）を生成する。"""
    clamp_w = 56.0
    back_t = 5.2
    rail_h = IPHONE_H + 8.0
    flange_h = 8.0
    tilt_loc = Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG)

    # 18° 傾斜ヘッド部は親 BuildPart の外で組み上げ、二重追加を防ぐ
    with BuildPart() as head:
        # 背面支柱 (local Y = -IPHONE_T/2 - back_t .. -IPHONE_T/2, Z = 0..rail_h)
        with BuildSketch(Plane.XZ.offset(-(-IPHONE_T / 2.0 - back_t / 2.0))):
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
        with BuildSketch(Plane.XZ.offset(-(-IPHONE_T / 2.0 - back_t / 2.0))):
            with Locations((0.0, rail_h / 2.0 + 4.0)):
                Polygon(*win_pts)
        extrude(amount=back_t + 2.0, both=True, mode=Mode.SUBTRACT)

        # 下受けトレイ U字断面 (local Z = -1..+9, Y = -(IPHONE_T+10)/2..+(IPHONE_T+10)/2)
        with Locations((0.0, 0.0, 4.0)):
            Box(100.0, IPHONE_T + 10.0, 10.0, align=(Align.CENTER, Align.CENTER, Align.CENTER))
        with Locations((0.0, 0.0, 2.0)):
            Box(104.0, IPHONE_T, 12.0, align=(Align.CENTER, Align.CENTER, Align.MIN), mode=Mode.SUBTRACT)

        # 前面保持リップ（下部）
        with Locations((0.0, IPHONE_T / 2.0 + 2.1, 8.0)):
            Box(74.0, 4.2, 12.0, align=(Align.CENTER, Align.CENTER, Align.CENTER))

        # 上部脱落防止スナップフック（背面支柱 top Z=rail_h と確実にオーバーラップ接合）
        with Locations((0.0, 0.0, rail_h - 1.5)):
            Box(46.0, IPHONE_T + back_t + 4.0, 5.0, align=(Align.CENTER, Align.CENTER, Align.CENTER))
        with Locations((0.0, IPHONE_T / 2.0 + 2.4, rail_h - 4.5)):
            Box(46.0, 3.6, 7.0, align=(Align.CENTER, Align.CENTER, Align.CENTER))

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

        # 4. iPhone 11 挿入空間のクリアランス確保（フランジ/ガセットとの干渉を完全に除去）
        with Locations(tilt_loc * Pos(0.0, 0.0, 2.0)):
            Box(
                160.0,
                IPHONE_T,
                IPHONE_H,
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


def build_kawaii_ears():
    """クレードル上部にスナップ装着できる「ゆめかわ」うさ耳＆リボンアタッチメントを生成する。

    設計方針:
        - クレードル上部バー (幅46mm / Y=-9.8..+9.2 / Z=81.0..86.0) にツールレスで
          上からカチッと差し込めるU字サドル構造（PETGクリアランス片側0.25mm）。
        - 前面(+Y)脚は Z_mounted=78.5mm までで止め、iPhone 11 (Z_max=78.0mm) や画面に一切干渉しない。
        - 前面リボン下部は45°テーパーで支えるため、Z=0 正立配置のままサポート材不要で造形可能。
    """
    saddle_w = 44.0
    back_y_in = -10.05
    front_y_in = 9.45
    wall_y = 3.3
    back_y_out = back_y_in - wall_y    # -13.35
    front_y_out = front_y_in + wall_y  # +12.75
    saddle_y_depth = front_y_out - back_y_out  # 26.1
    saddle_y_mid = (back_y_out + front_y_out) / 2.0  # -0.3

    clip_drop_h = 7.85   # Z_mounted = 78.5 .. 86.35 (クレードル天面との勘合部)
    crown_h = 4.6        # Z_print = 7.85 .. 12.45 (天板厚)
    saddle_total_h = clip_drop_h + crown_h  # 12.45

    ear_len = 46.0
    ear_w = 16.5
    ear_t = 6.4
    ear_tilt_deg = 14.0
    ear_base_x = 14.5
    ear_base_z = 9.5

    with BuildPart() as part:
        # 1. ヘッドバンドU字サドル本体（Z=0 接地面: 脚底面）
        with BuildSketch(Plane.XY.offset(0.0)):
            with Locations((0.0, saddle_y_mid)):
                RectangleRounded(saddle_w, saddle_y_depth, radius=3.0)
        extrude(amount=saddle_total_h)

        # 外周底面 0.5mm 面取り（象の足防止）
        bottom_edges = part.edges().filter_by(lambda e: abs(e.center().Z) < 0.05)
        if bottom_edges:
            chamfer(bottom_edges, length=0.5)

        # クレードル上部バー挿入口（Z=0 .. clip_drop_h）を切り抜く
        pocket_y_mid = (back_y_in + front_y_in) / 2.0
        pocket_y_depth = front_y_in - back_y_in  # 19.5
        with Locations((0.0, pocket_y_mid, -0.5)):
            Box(
                saddle_w + 2.0,
                pocket_y_depth,
                clip_drop_h + 0.5,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 2. うさ耳（左右対称・先端丸型・内側くぼみ付き）
        for sx in (-1.0, 1.0):
            ear_loc = Pos(sx * ear_base_x, 0.0, ear_base_z) * Rot(Y=sx * ear_tilt_deg)
            with BuildPart(mode=Mode.PRIVATE) as ear:
                with BuildSketch(Plane.XZ):
                    with Locations((0.0, ear_len / 2.0)):
                        SlotOverall(ear_len, ear_w, rotation=90.0)
                extrude(amount=ear_t / 2.0, both=True)
                # 前面(+Y)の内耳くぼみ
                with BuildSketch(Plane.XZ.offset(-(ear_t / 2.0 + 0.5))):
                    with Locations((0.0, ear_len / 2.0 + 1.0)):
                        SlotOverall(ear_len - 13.0, ear_w - 7.5, rotation=90.0)
                extrude(amount=2.1, both=False, mode=Mode.SUBTRACT)
            add(ear.part.moved(ear_loc))

        # 3. フロントリボン（45°下部テーパー付き・サポート不要）
        bow_z = 9.0
        bow_y = front_y_out - 0.6
        with BuildPart(mode=Mode.PRIVATE) as bow:
            # 45°サポートレス受け台（Z=4.8 .. 8.8）
            with BuildSketch(Plane.YZ):
                Polygon(
                    (bow_y - 1.5, 4.8),
                    (bow_y + 3.2, 8.8),
                    (bow_y + 3.2, 11.4),
                    (bow_y - 1.5, 11.4),
                )
            extrude(amount=9.0, both=True)
            # 左右リボン羽根
            for sx in (-1.0, 1.0):
                with BuildSketch(Plane.XZ.offset(-(bow_y + 1.4))):
                    with Locations((sx * 6.5, bow_z)):
                        SlotOverall(11.0, 7.6, rotation=sx * 10.0)
                extrude(amount=2.8, both=True)
            # 中央結び目
            with BuildSketch(Plane.XZ.offset(-(bow_y + 2.0))):
                with Locations((0.0, bow_z)):
                    RectangleRounded(5.2, 5.4, radius=1.8)
            extrude(amount=2.6, both=True)
        add(bow.part)

        # 天面・耳外周の角を触り心地よく丸める
        top_sharp_edges = part.edges().filter_by(
            lambda e: e.center().Z > clip_drop_h + 1.5 and e.length > 10.0
        )
        if top_sharp_edges:
            try:
                fillet(top_sharp_edges, radius=1.0)
            except Exception:
                pass

    return part.part


def export_all_steps(out_dir: str | None = None) -> dict[str, str]:
    """全5パーツを構築し、STEP ファイルとして保存する。"""
    target_dir = out_dir or os.path.dirname(os.path.abspath(__file__))
    os.makedirs(target_dir, exist_ok=True)

    parts = {
        "ai_bot_bottom.step": build_bottom_chassis(),
        "ai_bot_top.step": build_top_cover(),
        "ai_bot_cradle.step": build_iphone_cradle(),
        "ai_bot_hardware.step": build_bottom_hardware(),
        "ai_bot_kawaii_ears.step": build_kawaii_ears(),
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
