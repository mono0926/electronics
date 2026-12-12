"""
AI Bot 3Dモデル (build123d) 自動幾何・干渉検証テスト
実行: conda run -n cq-conda-env python -m unittest ai-bot/models/test_ai_bot_chassis.py -v
"""

import math
import os
import tempfile
import unittest
from build123d import Align, Box, Cone, Cylinder, Plane, Pos, Rot

from ai_bot_chassis import (
    BASE_H,
    CASTER_H,
    CHASSIS_DIA,
    CLIFF_TOF_X,
    CLIFF_TOF_Y,
    CLIFF_TOF_Z,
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
            "cradle": build_iphone_cradle("iphone11"),
            "cradle_12pro": build_iphone_cradle("iphone12pro"),
            "hardware": build_bottom_hardware(),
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

        bb_cradle_12pro = self.parts["cradle_12pro"].bounding_box()
        self.assertLessEqual(bb_cradle_12pro.size.X, 114.5, "12 Pro cradle width exceeds tray 114mm")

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

        # 4b. 前後下向き VL53L0X 基板モック (13.3×10.5×2.5mm) と 25°光学FoV錐体が無干渉で収まる
        for sy in (1.0, -1.0):
            cy = sy * CLIFF_TOF_Y
            cliff_pcb = Box(
                13.3, 10.5, 2.5, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).translate((CLIFF_TOF_X, cy, CLIFF_TOF_Z + 0.1))
            self.assertLess(
                _intersect_vol(bottom, cliff_pcb),
                0.1,
                f"Cliff ToF PCB sy={sy} collides with bottom chassis",
            )
            fov_cone = Cone(
                bottom_radius=6.4,
                top_radius=1.0,
                height=CLIFF_TOF_Z,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
            ).translate((CLIFF_TOF_X, cy, 0.0))
            self.assertLess(
                _intersect_vol(bottom, fov_cone),
                0.1,
                f"Cliff ToF 25-deg FoV cone sy={sy} occluded by bottom chassis",
            )

        # 5. iPhone 11 モック (150.9x8.3x75.7mm) がクレードル内に無干渉で収まる
        iphone_mock = Box(
            151.0, 8.4, 75.8, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG) * Pos(0.0, 0.0, 2.2))
        self.assertLess(_intersect_vol(cradle, iphone_mock), 1.0, "iPhone 11 mock collides with cradle")

        # 6. iPhone 12 Pro 本体・背面3眼+LiDARバンプ・サイドボタン・音量ボタンが無干渉で収まる
        cradle_12pro = self.parts["cradle_12pro"]
        tilt_12pro = Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG)
        iphone_12pro_mock = Box(
            146.7, 7.4, 71.5, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(tilt_12pro * Pos(0.0, 0.0, 2.1))
        self.assertLess(
            _intersect_vol(cradle_12pro, iphone_12pro_mock),
            1.0,
            "iPhone 12 Pro mock collides with cradle",
        )

        # 背面3眼+LiDARカメラバンプ (X=+38..+71mm, Y=-Y側へ3.2mm突出, 上端付近)
        cam_bump_mock = Box(
            33.0, 3.2, 35.0, align=(Align.CENTER, Align.MAX, Align.MAX)
        ).moved(tilt_12pro * Pos(54.5, -7.4 / 2.0, 2.1 + 71.5 - 2.0))
        self.assertLess(
            _intersect_vol(cradle_12pro, cam_bump_mock),
            0.1,
            "iPhone 12 Pro camera bump collides with cradle",
        )

        # 上辺サイドボタン (X=+15.3..+31.3mm, 上辺から+1.0mm突出)
        side_btn_mock = Box(
            16.0, 3.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(tilt_12pro * Pos(23.3, 0.0, 2.1 + 71.5))
        self.assertLess(
            _intersect_vol(cradle_12pro, side_btn_mock),
            0.1,
            "iPhone 12 Pro side button collides with top hook",
        )

        # 下辺マナー/音量ボタン帯 (X=+9..+48mm, 下辺から-1.0mm突出)
        vol_btn_mock = Box(
            39.0, 3.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.MAX)
        ).moved(tilt_12pro * Pos(28.5, 0.0, 2.1))
        self.assertLess(
            _intersect_vol(cradle_12pro, vol_btn_mock),
            0.1,
            "iPhone 12 Pro volume/mute buttons collide with tray",
        )

    def test_05_step_files_exported(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            exported = export_all_steps(tmpdir)
            expected = {
                "ai_bot_bottom.step",
                "ai_bot_top.step",
                "ai_bot_cradle.step",
                "ai_bot_cradle_iphone12pro.step",
                "ai_bot_hardware.step",
            }
            self.assertEqual(set(exported.keys()), expected)
            for fname, path in exported.items():
                self.assertTrue(os.path.isfile(path) and os.path.getsize(path) > 5000, fname)


if __name__ == "__main__":
    unittest.main()
