"""
AI Bot 3Dモデル (build123d) 自動幾何・干渉検証テスト
実行: conda run -n cq-conda-env python -m unittest ai-bot/models/test_ai_bot_chassis.py -v
"""

import math
import os
import tempfile
import unittest
from build123d import Align, Box, Cylinder, Plane, Pos, Rot

from ai_bot_chassis import (
    BASE_H,
    CASTER_H,
    CHASSIS_DIA,
    CRADLE_TILT_ORIGIN,
    FLOOR_T,
    GROUND_DROP,
    IPHONE_TILT_DEG,
    LID_LIP_H,
    PCB_SHELF_Z,
    RADIUS,
    SKID_H,
    TOP_H,
    TT_SHAFT_Z,
    WHEEL_DIA,
    WHEEL_OUTER_WALL,
    WHEEL_W,
    WHEEL_WELL_HALF_Y,
    build_bottom_chassis,
    build_bottom_hardware,
    build_iphone_cradle,
    build_kawaii_ears,
    build_top_cover,
    export_all_steps,
)


def _intersect_vol(a, b) -> float:
    common = a & b
    return sum(s.volume for s in common.solids()) if common else 0.0


class TestAiBotChassis(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.parts = {
            "bottom": build_bottom_chassis(),
            "top": build_top_cover(),
            "cradle": build_iphone_cradle(),
            "hardware": build_bottom_hardware(),
            "kawaii_ears": build_kawaii_ears(),
        }

    def test_01_ground_coplanarity_math(self) -> None:
        self.assertAlmostEqual(GROUND_DROP, 16.0, places=5)
        self.assertGreaterEqual(GROUND_DROP, CASTER_H)
        self.assertAlmostEqual(SKID_H, GROUND_DROP - 1.0, places=5)

    def test_02_parts_valid_watertight_and_on_z0(self) -> None:
        for name, part in self.parts.items():
            with self.subTest(part=name):
                self.assertTrue(part.is_valid, f"{name} is not a valid solid")
                self.assertGreater(part.volume, 1000.0)
                solids = part.solids()
                self.assertEqual(len(solids), 1, f"{name} has {len(solids)} disjoint solids")
                bb = part.bounding_box()
                self.assertAlmostEqual(bb.min.Z, 0.0, delta=0.05)
                self.assertLess(abs(bb.center().X), 5.0)
                self.assertLess(abs(bb.center().Y), 10.0)

    def test_03_bounding_boxes_match_spec(self) -> None:
        bb_bot = self.parts["bottom"].bounding_box()
        expected_bot_x = 2.0 * math.sqrt(RADIUS**2 - WHEEL_WELL_HALF_Y**2)
        self.assertAlmostEqual(bb_bot.size.X, expected_bot_x, delta=0.3)
        self.assertAlmostEqual(bb_bot.size.Y, CHASSIS_DIA, delta=0.2)
        self.assertAlmostEqual(bb_bot.max.Z, BASE_H, delta=0.05)

        bb_top = self.parts["top"].bounding_box()
        self.assertAlmostEqual(bb_top.size.X, CHASSIS_DIA, delta=0.2)
        self.assertAlmostEqual(bb_top.size.Y, CHASSIS_DIA, delta=0.2)
        self.assertAlmostEqual(bb_top.max.Z, TOP_H + LID_LIP_H, delta=0.05)

        bb_hw = self.parts["hardware"].bounding_box()
        self.assertAlmostEqual(bb_hw.max.Z, SKID_H, delta=0.05)

        bb_cradle = self.parts["cradle"].bounding_box()
        self.assertLessEqual(bb_cradle.size.X, 100.5, "Cradle width unexpectedly exceeds tray 100mm")

    def test_04_no_internal_collisions(self) -> None:
        bottom = self.parts["bottom"]
        top = self.parts["top"]
        cradle = self.parts["cradle"]

        # 1. Anker A1257 (114x71x16mm) 実寸バッテリー
        batt = Box(71.2, 114.2, 16.0, align=(Align.CENTER, Align.CENTER, Align.MIN)).translate(
            (0, 0, FLOOR_T + 0.1)
        )
        self.assertLess(_intersect_vol(bottom, batt), 1.0, "Battery collides with bottom chassis")

        # 2. 秋月 100518 Bタイプユニバーサル基板 (72x95x1.6mm)
        pcb = Box(72.0, 95.0, 1.6, align=(Align.CENTER, Align.CENTER, Align.MIN)).translate(
            (0, 0, PCB_SHELF_Z + 0.1)
        )
        self.assertLess(_intersect_vol(bottom, pcb), 1.0, "PCB collides with bottom chassis")

        # 3. 左右 65mm タイヤ (TIR-65BTT)
        for sx in (-1.0, 1.0):
            wheel = Cylinder(
                radius=WHEEL_DIA / 2.0,
                height=WHEEL_W,
                rotation=(0, 90, 0),
                align=(Align.CENTER, Align.CENTER, Align.CENTER),
            ).translate((sx * (WHEEL_OUTER_WALL + WHEEL_W / 2.0 + 1.5), 0.0, TT_SHAFT_Z))
            self.assertLess(_intersect_vol(bottom, wheel), 1.0, f"Wheel sx={sx} collides")

        # 4. 上部カバー組立姿勢 (X軸180°反転 -> Z=BASE_H..BASE_H+TOP_H)
        top_assembled = top.moved(
            Plane.XY.location * Rot(X=180) * Plane(origin=(0, 0, -(BASE_H + TOP_H))).location
        )
        self.assertLess(_intersect_vol(bottom, top_assembled), 1.0, "Top cover lip collides")

        # 5. iPhone 11 モック (150.9x8.3x75.7mm) がクレードル内に無干渉で収まる
        iphone_mock = Box(
            151.0, 8.4, 75.8, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG) * Pos(0.0, 0.0, 2.2))
        self.assertLess(_intersect_vol(cradle, iphone_mock), 1.0, "iPhone 11 mock collides with cradle")

        # 6. ゆめかわうさ耳パーツ装着姿勢でクレードル・iPhone 11 と無干渉
        kawaii_assembled = self.parts["kawaii_ears"].moved(
            Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG) * Pos(0.0, 0.0, 78.5)
        )
        self.assertLess(_intersect_vol(cradle, kawaii_assembled), 1.0, "Kawaii ears collide with cradle")
        self.assertLess(_intersect_vol(iphone_mock, kawaii_assembled), 1.0, "Kawaii ears collide with iPhone 11")

    def test_05_step_files_exported(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            exported = export_all_steps(tmpdir)
            expected = {
                "ai_bot_bottom.step",
                "ai_bot_top.step",
                "ai_bot_cradle.step",
                "ai_bot_hardware.step",
                "ai_bot_kawaii_ears.step",
            }
            self.assertEqual(set(exported.keys()), expected)
            for fname, path in exported.items():
                self.assertTrue(os.path.isfile(path) and os.path.getsize(path) > 5000, fname)


if __name__ == "__main__":
    unittest.main()
