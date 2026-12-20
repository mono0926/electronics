"""
AI Bot — ハメ合い検証用 最小限フィッティングテストパーツ生成スクリプト (build123d)

設計要件:
    - 本体シャーシ (`ai_bot_chassis.py`) との寸法・形状の乖離を原理的にゼロにするため、
      形状コードの複製は一切行わず、`build_bottom_chassis()` が生成した実 B-Rep ソリッドと
      共通パラメータ定数を直接 import し、検証したいハメ合い箇所だけをブーリアン交差 (`&`) で切り出す。
    - 以下の 4 種の最小限テストピース（すべてサポート不要・Z=0 フラット・XY 原点中心化済）を
      `fit_tests/` ディレクトリへ STEP 出力する:
        1. `ai_bot_fit_wheel_mount.step` : TTモーター・M3座ぐり(1.2mm)・内壁(2.8mm)・タイヤ嵌合確認用
        2. `ai_bot_fit_cliff_tof.step`    : 下向き崖 ToF (20.0mmピッチ低背スタンドオフ×2・Z=8.0mm・M3インサート穴・Ø11.0mmストレート光学窓) 確認用
        3. `ai_bot_fit_horiz_tof.step`    : 水平前 ToF (20.0mmピッチ2穴M3ネジ止めボス・45°ペンタゴン窓＋90°M3ボス) 確認用
        4. `ai_bot_fit_switch_usbc.step`  : 背面電源SW穴 (13.0×19.9mm・内側1.8mm爪逃げ付)＋背面USB-C充電クレードル嵌合＆隣接クリアランス確認用
    - すべて Bambu Lab P2S（0.4mm ノズル / 0.20mm Standard / Arachne / 4ウォール）での出力を前提とする。

推奨フィラメント:
    - PETG（本番印刷で使う Bambu PETG HF または 半透明 PETG と同一フィラメントでの試刷を推奨）

推奨スライサー設定:
    - プリンター (Printer): Bambu Lab P2S
    - ノズル径 / 積層ピッチ: 0.4mm / 0.20mm Standard
    - 壁面生成器 / ウォール数: Arachne / 4層
    - インフィル: 20% Gyroid
    - サポート材: 無効（全 4 パーツともサポート不要・Bambu Studio 警告ゼロ）

印刷統計（Bambu Studio 実スライス値 — P2S / 0.4mm / 0.20mm Standard / Arachne / 4ウォール / サポートなし）:
    [Bambu PETG HF / 20% Gyroid]
    - ai_bot_fit_wheel_mount.step : 印刷時間 約41分（開始準備込 / 純造形 約34分）、フィラメント使用量 8.97g（2.91m / 158層 / 警告ゼロ）
    - ai_bot_fit_cliff_tof.step   : 印刷時間 約16分（開始準備込 / 純造形 約8分）、フィラメント使用量 1.43g（0.46m / 40層 / 警告ゼロ）
    - ai_bot_fit_horiz_tof.step   : 印刷時間 約59分（開始準備込 / 純造形 約52分）、フィラメント使用量 8.14g（2.64m / 290層 / 警告ゼロ）
    - ai_bot_fit_switch_usbc.step : 印刷時間 約1時間8分（開始準備込 / 純造形 約1時間1分）、フィラメント使用量 17.63g（5.73m / 290層 / 警告ゼロ）

履歴とプロンプト経緯:
    - 詳細は同ディレクトリの history.md を参照。
"""

from __future__ import annotations

import math
import os
from pathlib import Path

from build123d import (
    Align,
    Box,
    BuildPart,
    BuildSketch,
    Plane,
    Polygon,
    export_step,
    extrude,
)

from ai_bot_chassis import (
    BASE_H,
    CLIFF_APERTURE_R,
    CLIFF_POST_R,
    CLIFF_TOF_X,
    CLIFF_TOF_Y,
    CLIFF_TOF_Z,
    HORIZ_TOF_BOSS_X_OUT,
    RADIUS,
    TOF_HOLE_PITCH,
    WHEEL_INNER_X,
    build_bottom_chassis,
)

try:
    from ocp_vscode import show_object
except Exception:  # pragma: no cover
    def show_object(*_args, **_kwargs):
        return None


def _center_xy_on_z0(part):
    """切り出した B-Rep ソリッドを XY 原点中心・min.Z=0.0 へ移動する。"""
    bb = part.bounding_box()
    return part.translate(
        (
            -(bb.min.X + bb.max.X) / 2.0,
            -(bb.min.Y + bb.max.Y) / 2.0,
            -bb.min.Z,
        )
    )


def _crop_and_center(bottom, crop_solid):
    """本体ソリッドから対象領域を B-Rep 交差で切り出し、原点・Z=0 へ配置する。"""
    cropped = bottom & crop_solid
    return _center_xy_on_z0(cropped)


def build_fit_wheel_mount(bottom=None):
    """TT モーター固定・1.2mm 座ぐり・2.8mm ホイール内壁＆タイヤ嵌合検証用ピース。"""
    src = bottom if bottom is not None else build_bottom_chassis()
    crop = Box(28.0, 60.0, 32.0, align=(Align.MIN, Align.CENTER, Align.MIN)).translate(
        (WHEEL_INNER_X - 23.0, -14.0, -0.5)
    )
    return _crop_and_center(src, crop)


def build_fit_cliff_tof(bottom=None):
    """下向き崖 ToF マウント（20.0mmピッチ低背スタンドオフ×2・Z=8.0mm＋M3インサート穴・Ø11.0mm光学窓）検証用ピース。"""
    src = bottom if bottom is not None else build_bottom_chassis()
    ox = TOF_HOLE_PITCH + 2.0 * CLIFF_POST_R + 2.0  # 30.2mm (外周壁 r=91.2mm 非接触)
    oy = 2.0 * CLIFF_APERTURE_R + 2.4               # 13.4mm (底板リング 1.2mm で2本スタンドオフを連結)
    crop = Box(ox, oy, CLIFF_TOF_Z + 1.0, align=(Align.CENTER, Align.CENTER, Align.MIN)).translate(
        (CLIFF_TOF_X, -CLIFF_TOF_Y, -0.5)
    )
    return _crop_and_center(src, crop)


def build_fit_horiz_tof(bottom=None):
    """水平前 ToF 2穴M3ネジ止めボス＆45°ペンタゴン窓＋90°上蓋 M3 ボス（+4.0mm 退避）検証用ピース。"""
    src = bottom if bottom is not None else build_bottom_chassis()
    hw = 2.0 * HORIZ_TOF_BOSS_X_OUT + 4.0  # 32.0mm
    crop = Box(hw, 20.0, BASE_H + 1.0, align=(Align.CENTER, Align.MIN, Align.MIN)).translate(
        (0.0, 76.0, -0.5)
    )
    return _crop_and_center(src, crop)


def build_fit_switch_usbc(bottom=None):
    """背面電源 SW 穴＆背面 USB-C 充電クレードル嵌合・クリアランス検証用セクタピース。"""
    src = bottom if bottom is not None else build_bottom_chassis()
    with BuildPart() as sec:
        a0 = math.radians(219.5)
        a1 = math.radians(258.5)
        r_in = 73.0
        r_out = RADIUS + 2.0
        pts = [(r_in * math.cos(a0), r_in * math.sin(a0))]
        for i in range(17):
            a = a0 + (a1 - a0) * i / 16.0
            pts.append((r_out * math.cos(a), r_out * math.sin(a)))
        pts.append((r_in * math.cos(a1), r_in * math.sin(a1)))
        with BuildSketch(Plane.XY):
            Polygon(*pts)
        extrude(amount=BASE_H + 1.0)
    crop = sec.part.translate((0.0, 0.0, -0.5))
    return _crop_and_center(src, crop)


def export_all_fit_tests(out_dir: str | Path | None = None) -> dict[str, str]:
    """全 4 種のハメ合い検証用テストピース STEP を出力する。"""
    base_dir = Path(__file__).resolve().parent / "fit_tests" if out_dir is None else Path(out_dir)
    base_dir.mkdir(parents=True, exist_ok=True)

    bottom = build_bottom_chassis()
    builders = {
        "ai_bot_fit_wheel_mount.step": build_fit_wheel_mount(bottom),
        "ai_bot_fit_cliff_tof.step": build_fit_cliff_tof(bottom),
        "ai_bot_fit_horiz_tof.step": build_fit_horiz_tof(bottom),
        "ai_bot_fit_switch_usbc.step": build_fit_switch_usbc(bottom),
    }

    exported: dict[str, str] = {}
    for fname, part in builders.items():
        path = str(base_dir / fname)
        export_step(part, path)
        exported[fname] = path
        bb = part.bounding_box()
        print(
            f"Exported: {fname} "
            f"(size: {bb.size.X:.1f}×{bb.size.Y:.1f}×{bb.size.Z:.1f} mm, Z: {bb.min.Z:.2f}..{bb.max.Z:.2f})"
        )
    return exported


if __name__ == "__main__":
    out_paths = export_all_fit_tests()
    bottom_src = build_bottom_chassis()
    items = [
        ("ai_bot_fit_wheel_mount", build_fit_wheel_mount(bottom_src)),
        ("ai_bot_fit_cliff_tof", build_fit_cliff_tof(bottom_src)),
        ("ai_bot_fit_horiz_tof", build_fit_horiz_tof(bottom_src)),
        ("ai_bot_fit_switch_usbc", build_fit_switch_usbc(bottom_src)),
    ]
    for idx, (label, shape) in enumerate(items):
        show_object(shape.translate((idx * 75.0 - 110.0, 0.0, 0.0)), name=label)
