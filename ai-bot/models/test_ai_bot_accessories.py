"""
AI Bot オプションパーツ (ai_bot_accessories.py) 自動幾何・嵌合検証テスト
実行: PYTHONPATH=ai-bot/models conda run -n cq-conda-env python -m unittest ai-bot/models/test_ai_bot_accessories.py -v
"""

import math
import os
import tempfile
import unittest

from build123d import Align, Axis, Box, Cylinder, Location, Plane

from ai_bot_accessories import (
    BEZEL_H,
    CLAMP_BOLT_Z_LOCAL,
    COLLAR_H,
    COLLAR_OUT_W,
    DIN912_SEAT_Z,
    KNOB_BODY_H,
    KNOB_SKIRT_H,
    USBC_POCKET_L,
    USBC_POCKET_W,
    build_single_thumbscrew_knob,
    build_thumbscrew_knobs_plate,
    build_usb_charge_collar,
    build_usb_charge_mount_plate,
    build_usb_charge_upper,
    export_accessory_steps,
)
from ai_bot_chassis import (
    BASE_H,
    LID_BOLT_ANGLES,
    LID_BOLT_R,
    M3_INSERT_DEPTH,
    TOP_H,
    build_bottom_chassis,
    build_top_cover,
)


def _vol(shape) -> float:
    if shape is None:
        return 0.0
    sols = shape.solids() if hasattr(shape, "solids") else [shape]
    return sum(s.volume for s in sols)


class TestAiBotAccessories(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.bottom = build_bottom_chassis()
        cls.top = build_top_cover()
        cls.top_asm = cls.top.rotate(Axis.X, 180).translate((0, 0, BASE_H + TOP_H))
        cls.usb_upper = build_usb_charge_upper()
        cls.usb_collar = build_usb_charge_collar()
        cls.knob = build_single_thumbscrew_knob()

    def test_01_valid_solids_and_flat_on_z0(self) -> None:
        for name, solid in [
            ("usb_upper", self.usb_upper),
            ("usb_collar", self.usb_collar),
            ("knob", self.knob),
        ]:
            with self.subTest(part=name):
                self.assertTrue(solid.is_valid, f"{name} invalid")
                self.assertEqual(len(solid.solids()), 1, f"{name} disjoint")
                bb = solid.bounding_box()
                self.assertAlmostEqual(bb.min.Z, 0.0, delta=0.05)

    def test_02_usb_charge_mount_fits_top_slot_and_chassis(self) -> None:
        """案1: 天板 22×12mm 長丸穴への無加工装着・下カラー同軸・USB-C メス口収容を検証する。"""
        # 組立時: 天板上面は Z = BASE_H + TOP_H = 62.4mm。
        # 上パーツの Z=BEZEL_H (2.4mm) が天板上面に密着し、Z軸が下向き (-Z) になるよう X 180°反転
        # すると上パーツの Z=0 は Z_world = 62.4 + 2.4 = 64.8mm、Z=6.8 (天板下面) は Z_world = 58.0mm!
        upper_asm = (
            self.usb_upper.rotate(Axis.X, 180)
            .translate((-47.0, -10.0, BASE_H + TOP_H + BEZEL_H))
        )
        # 天板・下部シャーシと干渉ゼロ
        self.assertLess(_vol(self.top_asm.intersect(upper_asm)), 1e-3, "USB mount upper collides with top cover")
        self.assertLess(_vol(self.bottom.intersect(upper_asm)), 1e-3, "USB mount upper collides with bottom chassis")

        # 下カラー: オープン面 (Z_collar=COLLAR_H) を天板裏面 (Z_world = BASE_H = 58.0mm) へ密着配置
        collar_asm = (
            self.usb_collar.translate((-47.0, -10.0, BASE_H - COLLAR_H))
        )
        self.assertLess(_vol(self.top_asm.intersect(collar_asm)), 1e-3, "USB collar collides with top cover")
        self.assertLess(_vol(self.bottom.intersect(collar_asm)), 1e-3, "USB collar collides with bottom chassis")
        self.assertLess(_vol(upper_asm.intersect(collar_asm)), 1e-3, "USB collar collides with upper body")

        # 前後クランプボルト (Ø3.0mm) が下カラー＆上パーツを同軸貫通し、USB-C メス口 (14.0×8.2mm) へ到達すること
        bolt_z_world = BASE_H + TOP_H + BEZEL_H - CLAMP_BOLT_Z_LOCAL  # 64.8 - 11.8 = 53.0mm
        self.assertAlmostEqual(bolt_z_world, BASE_H - COLLAR_H / 2.0, places=4)
        for sy in (-1.0, 1.0):
            # 外端 Y = -10 + sy*11.0 から内側へ 8.0mm 伸びる M3×8mm シャフト (Y = -10 + sy*3.0 まで届く!)
            bolt_probe = Cylinder(
                radius=1.5, height=7.5, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).moved(
                Plane(
                    origin=(-47.0, -10.0 + sy * (COLLAR_OUT_W / 2.0 + 0.1), bolt_z_world),
                    x_dir=(1, 0, 0),
                    z_dir=(0, -sy, 0),
                ).location
            )
            self.assertLess(
                _vol(collar_asm.intersect(bolt_probe)),
                1e-3,
                f"M3 clamp bolt blocked in collar sy={sy}",
            )
            self.assertLess(
                _vol(upper_asm.intersect(bolt_probe)),
                1e-3,
                f"M3 clamp bolt blocked in upper sy={sy}",
            )

        # 汎用 USB-C メスコネクタモック (14.0 × 8.4 × 18.0mm, 角丸 R=1.5mm) が上から無干渉で収まること
        from build123d import BuildPart as _BP, BuildSketch as _BS, RectangleRounded as _RR, extrude as _ex
        with _BP() as _mp:
            with _BS(Plane.XY):
                _RR(14.0, 8.4, radius=1.5)
            _ex(amount=18.0)
        usbc_mock = _mp.part.translate((-47.0, -10.0, BASE_H + TOP_H + BEZEL_H - 18.2))
        self.assertLess(_vol(upper_asm.intersect(usbc_mock)), 1e-3, "Standard USB-C female plug collides with pocket")

    def test_03_thumbscrew_knob_fits_lid_counterbore_and_no_bottoming(self) -> None:
        """案2: 上蓋外周 6 穴の Ø6.2×1.2mm 座ぐり嵌合と M3×10mm ボルト底突きゼロを検証する。"""
        # 1. M3×10mm 有効首下長の厳密計算
        seat_to_bottom = (KNOB_BODY_H + KNOB_SKIRT_H) - DIN912_SEAT_Z  # 6.4 - 3.4 = 3.0mm
        effective_len = 10.0 - seat_to_bottom  # 7.0mm
        lid_residual = TOP_H - KNOB_SKIRT_H    # 4.4 - 1.2 = 3.2mm
        insert_engage = effective_len - lid_residual  # 3.8mm
        self.assertGreaterEqual(insert_engage, 3.2, "Too shallow thread engagement")
        self.assertLessEqual(insert_engage, M3_INSERT_DEPTH - 0.8, "Risk of bottoming out in 5.0mm insert hole")

        # 2. 外周 6 箇所すべてで天板座ぐりと無干渉で着座すること
        for ang in LID_BOLT_ANGLES:
            bx = LID_BOLT_R * math.cos(math.radians(ang))
            by = LID_BOLT_R * math.sin(math.radians(ang))
            # Z=0 がつまみ上端、Z=6.4 が座ぐり底着座面 -> X 180°反転して Z_world = BASE_H + TOP_H + KNOB_BODY_H へ配置
            knob_asm = (
                self.knob.rotate(Axis.X, 180)
                .translate((bx, by, BASE_H + TOP_H + KNOB_BODY_H))
            )
            self.assertLess(
                _vol(self.top_asm.intersect(knob_asm)),
                1e-3,
                f"Thumbscrew knob collides with top cover at ang={ang}",
            )

    def test_04_step_files_exported(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            exported = export_accessory_steps(tmpdir)
            self.assertEqual(
                set(exported.keys()),
                {"ai_bot_usb_charge_mount.step", "ai_bot_lid_thumbscrew_knobs.step"},
            )
            for fname, path in exported.items():
                self.assertTrue(os.path.isfile(path) and os.path.getsize(path) > 5000, fname)


if __name__ == "__main__":
    unittest.main()
