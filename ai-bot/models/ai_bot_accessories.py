"""
AI Bot — 運用快適化オプションパーツ一式 (build123d Parametric Model)

設計要件:
    - 既に印刷済みの ai_bot_top.step / ai_bot_bottom.step を無加工のまま活用し、
      日々の充電とメンテナンス性を大幅に向上させる 2 種類のオプションパーツを生成する。
      1) ai_bot_usb_charge_mount.step（外部 USB-C 充電ポートマウント・上下 2 パーツ）:
         ・天板の既存 22×12mm ケーブル長丸穴へ無加工で装着し、Anker A1257 の空き USB-C ポートに
           繋いだ短尺 USB-C オス–メス延長ケーブルのメス口を天板へ固定するユニバーサルマウント。
         ・市販の主要 USB-C メスコネクタ外寸（幅 11.0〜14.4mm × 厚み 6.0〜8.8mm）に汎用対応。
         ・上パーツの +X 側全高オープン C 字スリット（幅 5.4mm）からケーブル線のみ横通しできるため、
           L 字オスコネクタでも通過不要（下パーツの閉じた O 字カラーが外周から全周保持）。
         ・下パーツ（天板裏カラー）へ M3 ナット×2 を入れ、前後から M3×8mm ボルト×2 を締めることで
           「天板からの抜け止め」と「USB-C メス口のコレットクランプ固定」を同時完了。
      2) ai_bot_lid_thumbscrew_knobs.step（【任意】M3×10mm 用 手回しローレットつまみ × 6個）:
         ・上蓋外周 6 箇所の M3 固定穴（Ø6.2mm × 深さ 1.2mm 座ぐり）を手回しで工具不要開閉できるようにする
           任意装着キャップ（外周すべてまたは対角 2〜3 本だけ付けても可）。
         ・手持ち M3×10mm DIN912 六角穴付ボルト（頭径 Ø5.5×3.0mm）を圧入する設計とし、
           座面オフセット 3.0mm により首下有効長を 7.0mm（天板残肉 3.2mm＋インサート 3.8mm 掛かり）に
           厳密制御してインサート底突き（5.0mm 穴）を 100% 防止。
         ・内周 6 本のクラッシュリブ（最小内径 Ø5.25mm）が DIN912 頭外周ローレットへ食い込み空回りゼロ。
         ・頭上側を開口させているため 2.5mm 六角レンチでの圧入・増し締めにも対応。
    - 全パーツ Z=0 完全フラット配置・サポート材不要（Bambu Lab P2S / 0.4mmノズル / 0.20mm Standard 最適化）。

推奨フィラメント:
    - PETG（通常または半透明 PETG。クラッシュリブ圧入やクランプフラップの靭性確保のため推奨）
    - PLA でも出力可能だが、圧入時の割れにくさから PETG を推奨。

推奨スライサー設定:
    - プリンター (Printer): Bambu Lab P2S
    - ノズル径 (Nozzle diameter): 0.4mm
    - 積層ピッチ (Layer height): 0.20mm (Standard)
    - 壁面生成器 (Wall generator): Arachne
    - ウォールループ数 (Wall loops): 4
    - インフィル (Sparse infill): 100% / 直線 (Rectilinear)
    - サポート材 (Support): 無効 (OFF / 全パーツ Z=0 完全フラット・Bambu Studio 警告ゼロ)

印刷統計（Bambu Studio 実スライス値 — P2S / 0.4mm / 0.20mm Standard / Arachne / 4ウォール / 100% / サポートOFF）:
    [Bambu PETG HF]
    - ai_bot_usb_charge_mount.step: 印刷時間 約30分（純造形 約23分）、フィラメント使用量 5.40g（1.75m / 110層 / 警告なし）
    - ai_bot_lid_thumbscrew_knobs.step (6個一括): 印刷時間 約24分（純造形 約17分）、フィラメント使用量 4.27g（1.39m / 32層 / 警告なし）
    [Bambu PETG Translucent (半透明PETG)]
    - ai_bot_usb_charge_mount.step: 約30分（純造形 約23分）・5.27g（警告なし）
    - ai_bot_lid_thumbscrew_knobs.step (6個一括): 約24分（純造形 約17分）・4.17g（警告なし）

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
    BuildPart,
    BuildSketch,
    Circle,
    Compound,
    Cone,
    Cylinder,
    Location,
    Locations,
    Mode,
    Plane,
    Polygon,
    RectangleRounded,
    RegularPolygon,
    SlotOverall,
    chamfer,
    export_step,
    extrude,
)

from ai_bot_chassis import (
    M3_CLEAR_D,
    M3_HEAD_D,
    PETG_CLEARANCE,
    TOP_H,
)

try:
    from ocp_vscode import show_object
except Exception:  # pragma: no cover
    def show_object(*_args, **_kwargs):
        return None


# ============================================================================
# パラメータ定数（単位: mm / 度）
# ============================================================================
NOZZLE_DIA = 0.40
LAYER_H = 0.20

# --- 案 1: 天板 22×12mm 長丸穴用 ユニバーサル USB-C 充電ポートマウント ---
TOP_SLOT_L = 22.0            # ai_bot_top.step のケーブル長丸穴全長
TOP_SLOT_W = 12.0            # ai_bot_top.step のケーブル長丸穴幅
MOUNT_CLEARANCE = 0.35       # PETG 嵌合クリアランス（片側）
NECK_L = TOP_SLOT_L - 2.0 * MOUNT_CLEARANCE  # 21.30mm
NECK_W = TOP_SLOT_W - 2.0 * MOUNT_CLEARANCE  # 11.30mm

BEZEL_L = 29.0               # 天板上面に載る化粧フランジ全長
BEZEL_W = 18.0               # 天板上面に載る化粧フランジ幅
BEZEL_H = 2.40               # 化粧フランジ厚 (0.20mm × 12層)
BODY_TOTAL_H = 22.00         # Z=0(天板上面) .. 22.0mm (天板厚 4.4mm + 裏側 15.2mm)

# USB-C メスコネクタ汎用ポケット (市販主要製品: 幅 11.0..14.4mm × 厚み 6.0..8.8mm)
USBC_POCKET_L = 14.60        # X 内幅
USBC_POCKET_W = 8.90         # Y 内厚 (ネック 11.30mm に対し前後壁厚各 1.20mm)
USBC_STOP_H = 2.40           # 底面押し込みストッパー厚 (Z = 19.6..22.0mm)
USBC_CABLE_SLIT_W = 5.40     # +X側全高ケーブル通しC字スリット幅 (線径 Ø3.5..5.0mm を横から通し L字オス通過不要!)

# 下パーツ (天板裏ロックカラー: Z = BEZEL_H + TOP_H = 6.80mm から下へ 10.0mm)
COLLAR_H = 10.00             # 0.20mm × 50層
COLLAR_OUT_L = 26.60         # X=-47±13.3=-60.3..-33.7mm (左ホイール壁 -61.6mm に対し +1.3mm クリアランス!)
COLLAR_OUT_W = 22.00         # Y = ±11.0mm (前後壁厚 5.0mm: M3六角ナットポケット収納)
COLLAR_IN_L = NECK_L + 0.50  # 21.80mm (上パーツ胴体 21.30mm に対し片側 0.25mm 余裕)
COLLAR_IN_W = NECK_W + 0.50  # 11.80mm
CLAMP_BOLT_Z_LOCAL = BEZEL_H + TOP_H + COLLAR_H / 2.0  # 上パーツ座標で Z = 11.80mm
M3_NUT_AF = 5.75             # JIS M3 ナット対辺 5.5mm + PETG 余裕 0.25mm
M3_NUT_POCKET_DEPTH = 2.60   # M3 ナット厚 2.4mm を完全収容

# --- 案 2: 【任意】上蓋外周 M3×10mm DIN912 用 手回しローレットつまみ ---
KNOB_OUTER_D = 13.60         # 指でつまみやすい外径 (天板外周ボス R=83mm で縁まで 11mm → 余裕収容)
KNOB_GROOVE_COUNT = 12       # 外周ローレット溝数
KNOB_GROOVE_R = 1.15         # 滑り止め半円溝半径
KNOB_BODY_H = 5.20           # ローレット部高さ (0.20mm × 26層)
KNOB_SKIRT_D = M3_HEAD_D - 0.40  # 5.80mm (天板 Ø6.2mm ザグリ内へ片側 0.20mm 余裕で収まる)
KNOB_SKIRT_H = 1.20          # 天板座ぐり深さ 1.20mm と厳密一致 (総高 6.40mm)
# ボルト座面を Z=3.40mm に配置 -> 座面〜下端 6.40mm のオフセット = 3.00mm
# M3×10mm ボルトの残り有効長 = 10.0 - 3.0 = 7.0mm (天板残肉 3.2mm + インサート 3.8mm 掛かり: 底突きゼロ!)
DIN912_HEAD_POCKET_D = 5.65  # DIN912 頭径 Ø5.5mm 基準ポケット径
DIN912_RIB_MIN_D = 5.25      # 内周 6 本クラッシュリブの最小内径 (頭外周ローレットへ食い込み空回り防止)
DIN912_SEAT_Z = 3.40         # ボルト頭 (高 3.0mm) が 0.4mm 奥に完全収納
KNOB_GRID_COLS = 3
KNOB_GRID_ROWS = 2
KNOB_PITCH = 18.0


def build_usb_charge_upper():
    """案1 上パーツ: 天板 22×12mm 長丸穴へ上から挿す USB-C 充電ポート本体 (Z=0 が天板上の最上面)。"""
    with BuildPart() as part:
        # 1. 天板上の化粧フランジ (Z = 0 .. 2.40mm)
        with BuildSketch(Plane.XY):
            SlotOverall(BEZEL_L, BEZEL_W)
        extrude(amount=BEZEL_H)

        # 2. 天板貫通ネック〜シャーシ内ハウジング (Z = 2.40 .. 22.00mm, ストレート外形 21.3×11.3mm)
        with BuildSketch(Plane(origin=(0.0, 0.0, BEZEL_H))):
            SlotOverall(NECK_L, NECK_W)
        extrude(amount=BODY_TOTAL_H - BEZEL_H)

        # Z=0 外周の安全・意匠 45° 面取り
        z0_outer = [e for e in part.edges() if abs(e.center().Z) < 0.01]
        if z0_outer:
            chamfer(z0_outer, length=0.40)

        # 3. USB-C メスコネクタ汎用ポケット (Z = 0 .. 19.60mm, 角丸矩形 14.6 × 8.9mm R=1.8: 四角系・丸系どちらも対応)
        with BuildSketch(Plane(origin=(0.0, 0.0, -0.5))):
            RectangleRounded(USBC_POCKET_L, USBC_POCKET_W, radius=1.8)
        extrude(amount=BODY_TOTAL_H - USBC_STOP_H + 0.5, mode=Mode.SUBTRACT)

        # 4. +X 側ケーブル通し全高オープン C 字スリット (Z = -0.5 .. 22.5mm, 幅 5.4mm)
        #    細いケーブル線だけ横から通してメス口を上からポケットへ落とせるコレット構造（L字オスも通過不要!）
        with Locations((8.0, 0.0, -0.5)):
            Box(
                16.0,
                USBC_CABLE_SLIT_W,
                BODY_TOTAL_H + 1.0,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 5. 前後 (Y = ±5.65mm) からクランプねじを通す横穴 (Z = CLAMP_BOLT_Z_LOCAL = 11.80mm)
        #    ※ 上パーツ胴体の前後壁を貫通させ、下パーツの M3×8mm ねじ2本で天板裏ロック＋メス口クランプを同時実行
        with BuildSketch(
            Plane(
                origin=(0.0, 0.0, CLAMP_BOLT_Z_LOCAL),
                x_dir=(1, 0, 0),
                z_dir=(0, 1, 0),
            )
        ):
            Circle(radius=M3_CLEAR_D / 2.0)
        extrude(amount=NECK_W + 2.0, both=True, mode=Mode.SUBTRACT)

    part.part.label = "usb_charge_mount_upper"
    return part.part


def build_usb_charge_collar():
    """案1 下パーツ: 天板裏側へ被せて前後 M3×8mm×2＋ナット×2 でロックするクランプカラー (Z=0 完全フラット)。"""
    with BuildPart() as part:
        with BuildSketch(Plane.XY):
            SlotOverall(COLLAR_OUT_L, COLLAR_OUT_W)
            SlotOverall(COLLAR_IN_L, COLLAR_IN_W, mode=Mode.SUBTRACT)
        extrude(amount=COLLAR_H)

        # Z=0 外周のみ 0.2mm 面取り
        z0_outer = [
            e for e in part.edges()
            if abs(e.center().Z) < 0.01 and (abs(e.center().X) > 12.0 or abs(e.center().Y) > 9.0)
        ]
        if z0_outer:
            chamfer(z0_outer, length=0.20)

        # 前後 (Y = ±11.0mm) からの M3×8mm 貫通穴 (Z = COLLAR_H / 2 = 5.0mm)
        with BuildSketch(
            Plane(
                origin=(0.0, 0.0, COLLAR_H / 2.0),
                x_dir=(1, 0, 0),
                z_dir=(0, 1, 0),
            )
        ):
            Circle(radius=M3_CLEAR_D / 2.0)
        extrude(amount=COLLAR_OUT_W + 2.0, both=True, mode=Mode.SUBTRACT)

        # 内側寄りへ差し込む M3 六角ナットポケット (上から Z=COLLAR_H 側へオープン差し込み式 → サポート完全ゼロ!)
        # ナット中心 Y = ±(COLLAR_IN_W / 2 + 1.0 + M3_NUT_POCKET_DEPTH / 2) = ±8.20mm
        # (外側壁厚 = 11.0 - 9.5 = 1.5mm、内側壁厚 = 6.9 - 5.9 = 1.0mm 確保!)
        nut_cy = COLLAR_IN_W / 2.0 + 1.0 + M3_NUT_POCKET_DEPTH / 2.0  # 8.20mm
        nut_slot_z_bot = COLLAR_H / 2.0 - M3_NUT_AF / 2.0             # 5.0 - 2.875 = 2.125mm
        for sy in (-1.0, 1.0):
            with Locations((0.0, sy * nut_cy, nut_slot_z_bot)):
                Box(
                    M3_NUT_AF,
                    M3_NUT_POCKET_DEPTH,
                    COLLAR_H - nut_slot_z_bot + 0.5,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                    mode=Mode.SUBTRACT,
                )

    part.part.label = "usb_charge_mount_collar"
    return part.part


def build_usb_charge_mount_plate():
    """案1 上パーツ＋下パーツ (カラー) を 1 プレートに並べた STEP 用 Compound。"""
    upper = build_usb_charge_upper()
    collar = build_usb_charge_collar()
    # 上下に配置 (Y = +13mm / -13mm) でコンパクトに原点配置
    u_placed = upper.moved(Location((0.0, 13.0, 0.0)))
    c_placed = collar.moved(Location((0.0, -13.0, 0.0)))
    return Compound(label="ai_bot_usb_charge_mount", children=[u_placed, c_placed])


def build_single_thumbscrew_knob():
    """
    案2 単体: M3×10mm DIN912 ボルト圧入用 ローレット手回しつまみキャップ。
    - Z=0 がつまみ上面（広い面がビルドプレート密着 → サポート完全ゼロ）。
    - DIN912 頭を Z=0 側から 2.5mm 六角レンチでグッと押し込むと内周 6 本クラッシュリブが食い込み空回りゼロ。
    """
    total_h = KNOB_BODY_H + KNOB_SKIRT_H  # 6.40mm
    with BuildPart() as part:
        # 1. ローレット外周本体 (Z = 0 .. 5.20mm)
        with BuildSketch(Plane.XY):
            Circle(radius=KNOB_OUTER_D / 2.0)
            for i in range(KNOB_GROOVE_COUNT):
                ang = math.radians(i * 360.0 / KNOB_GROOVE_COUNT)
                gx = (KNOB_OUTER_D / 2.0 + 0.35) * math.cos(ang)
                gy = (KNOB_OUTER_D / 2.0 + 0.35) * math.sin(ang)
                with Locations((gx, gy)):
                    Circle(radius=KNOB_GROOVE_R, mode=Mode.SUBTRACT)
        extrude(amount=KNOB_BODY_H)

        # Z=0 外周に 0.3mm 面取り (指当たりを滑らかに＆象の足防止)
        z0_edges = [e for e in part.edges() if abs(e.center().Z) < 0.01]
        if z0_edges:
            try:
                chamfer(z0_edges, length=0.30)
            except Exception:
                pass

        # 2. 天板 Ø6.2mm 座ぐり嵌合スカート (Z = 5.20 .. 6.40mm, 外径 Ø5.80mm)
        with Locations((0.0, 0.0, KNOB_BODY_H)):
            Cylinder(
                radius=KNOB_SKIRT_D / 2.0,
                height=KNOB_SKIRT_H,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
            )

        # 3. DIN912 頭圧入ポケット (Z = 0 .. 3.40mm, 基準径 Ø5.65mm) ＋ 45°絞りテーパー ＋ M3 貫通穴
        with Locations((0.0, 0.0, -0.2)):
            Cylinder(
                radius=DIN912_HEAD_POCKET_D / 2.0,
                height=DIN912_SEAT_Z + 0.2,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )
        taper_h = (DIN912_HEAD_POCKET_D - M3_CLEAR_D) / 2.0  # 1.125mm (厳密 45°)
        with Locations((0.0, 0.0, DIN912_SEAT_Z)):
            Cone(
                bottom_radius=DIN912_HEAD_POCKET_D / 2.0,
                top_radius=M3_CLEAR_D / 2.0,
                height=taper_h,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )
        with Locations((0.0, 0.0, DIN912_SEAT_Z)):
            Cylinder(
                radius=M3_CLEAR_D / 2.0,
                height=total_h - DIN912_SEAT_Z + 0.5,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

        # 4. 内周 6 本のクラッシュリブ (最小内径 Ø5.25mm: DIN912 外周ギザギザに噛み合い空回りゼロ!)
        #    Z = 0.0 .. DIN912_SEAT_Z まで完全接地造形（オーバーハングゼロ）＋ 入口のみ軽く面取り逃がし
        rib_r_center = DIN912_HEAD_POCKET_D / 2.0 + 0.15
        rib_protrude = (DIN912_HEAD_POCKET_D - DIN912_RIB_MIN_D) / 2.0  # 0.20mm
        rib_cyl_r = rib_protrude + 0.15  # 0.35mm (円弧リブでノズルパス滑らか)
        for i in range(6):
            ang = math.radians(i * 60.0)
            rx = rib_r_center * math.cos(ang)
            ry = rib_r_center * math.sin(ang)
            with Locations((rx, ry, 0.0)):
                Cylinder(
                    radius=rib_cyl_r,
                    height=DIN912_SEAT_Z,
                    align=(Align.CENTER, Align.CENTER, Align.MIN),
                )
        # 入口 (Z=0..0.4mm) を 45° 呼び込みテーパーで面取り（DIN912 頭を挿しやすく）
        with Locations((0.0, 0.0, -0.05)):
            Cone(
                bottom_radius=DIN912_HEAD_POCKET_D / 2.0 + 0.35,
                top_radius=DIN912_RIB_MIN_D / 2.0,
                height=0.55,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
                mode=Mode.SUBTRACT,
            )

    part.part.label = "lid_thumbscrew_knob"
    return part.part


def build_thumbscrew_knobs_plate():
    """案2: 上蓋外周 6 箇所分 (3×2 = 6個一括・任意本数で使用可) の STEP 用 Compound。"""
    unit = build_single_thumbscrew_knob()
    knobs = []
    for r in range(KNOB_GRID_ROWS):
        for c in range(KNOB_GRID_COLS):
            px = (c - (KNOB_GRID_COLS - 1) / 2.0) * KNOB_PITCH
            py = (r - (KNOB_GRID_ROWS - 1) / 2.0) * KNOB_PITCH
            k = unit.moved(Location((px, py, 0.0)))
            k.label = f"knob_{r * KNOB_GRID_COLS + c + 1}"
            knobs.append(k)
    return Compound(label="ai_bot_lid_thumbscrew_knobs_6pcs", children=knobs)


def export_accessory_steps(out_dir: str | None = None) -> dict[str, str]:
    """オプションパーツ 2 STEP を構築・出力する。"""
    target_dir = out_dir or os.path.dirname(os.path.abspath(__file__))
    os.makedirs(target_dir, exist_ok=True)

    parts = {
        "ai_bot_usb_charge_mount.step": build_usb_charge_mount_plate(),
        "ai_bot_lid_thumbscrew_knobs.step": build_thumbscrew_knobs_plate(),
    }
    exported = {}
    for filename, shape in parts.items():
        path = os.path.join(target_dir, filename)
        export_step(shape, path)
        exported[filename] = path
        bb = shape.bounding_box()
        print(f"Exported: {filename} (bbox: {bb.size.X:.1f}×{bb.size.Y:.1f}×{bb.size.Z:.2f} mm)")

    if os.environ.get("TERM_PROGRAM") == "vscode":
        show_object(parts["ai_bot_usb_charge_mount.step"], name="usb_charge_mount")
        show_object(parts["ai_bot_lid_thumbscrew_knobs.step"], name="lid_thumbscrew_knobs")
    return exported


if __name__ == "__main__":
    export_accessory_steps()
