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
    CRADLE_END_WALL_H,
    CRADLE_END_WALL_T,
    CRADLE_TILT_ORIGIN,
    CRADLE_TRAY_W,
    FLOOR_T,
    GROUND_DROP,
    HORIZ_TOF_PCB_Y,
    IPHONE_TILT_DEG,
    IPHONE_W,
    LID_LIP_H,
    PCB_SHELF_Z,
    RADIUS,
    SKID_H,
    TOF_WIN_Z,
    TOP_H,
    TT_BOLT_COUNTERBORE_DEPTH,
    TT_MOUNT_Y,
    TT_MOUNT_Z_PITCH,
    TT_SHAFT_Z,
    WALL_T,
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
            "cradle": build_iphone_cradle(),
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
        self.assertAlmostEqual(
            bb_cradle.size.X,
            CRADLE_TRAY_W,
            delta=0.6,
            msg="12 Pro cradle width must include left/right X-axis end stoppers",
        )
        self.assertLess(
            bb_cradle.size.X,
            CHASSIS_DIA - 20.0,
            "Cradle must remain safely inside the 188mm round bumper",
        )

    def test_04_no_internal_collisions(self) -> None:
        bottom = self.parts["bottom"]
        top = self.parts["top"]
        cradle = self.parts["cradle"]

        # 1. Anker A1257 (114x71x16mm) 実寸バッテリー
        batt = Box(71.2, 114.2, 16.0, align=(Align.CENTER, Align.CENTER, Align.MIN)).translate(
            (0, 0, FLOOR_T + 0.1)
        )
        self.assertLess(_intersect_vol(bottom, batt), 1.0, "Battery collides with bottom chassis")

        # 2. 秋月 100518 Bタイプユニバーサル基板 (72x95x1.6mm) ＋ 実装パーツ縦スタック検証
        #    ESP32+ソケット(17.4mm), 1000µF電解(16mm), 垂直ピンヘッダ+メスDuPont+配線曲げ(30.5mm)
        pcb = Box(72.0, 95.0, 1.6, align=(Align.CENTER, Align.CENTER, Align.MIN)).translate(
            (0, 0, PCB_SHELF_Z + 0.1)
        )
        self.assertLess(_intersect_vol(bottom, pcb), 1.0, "PCB collides with bottom chassis")
        pcb_stack_mock = Box(
            68.0, 90.0, 30.5, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).translate((0, 0, PCB_SHELF_Z + 0.1))
        self.assertLess(
            _intersect_vol(bottom, pcb_stack_mock),
            1.0,
            "Internal electronics stack collides with bottom chassis",
        )

        # 3. 左右 65mm タイヤ (TIR-65BTT) ＋ TTモーターM3なべねじ頭(高さ2.0mm, 1.4mm座ぐり収納)
        for sx in (-1.0, 1.0):
            wheel = Cylinder(
                radius=WHEEL_DIA / 2.0,
                height=WHEEL_W,
                rotation=(0, 90, 0),
                align=(Align.CENTER, Align.CENTER, Align.CENTER),
            ).translate((sx * (WHEEL_OUTER_WALL + WHEEL_W / 2.0 + 1.5), 0.0, TT_SHAFT_Z))
            self.assertLess(_intersect_vol(bottom, wheel), 1.0, f"Wheel sx={sx} collides")

            for sz in (-1.0, 1.0):
                bolt_z = TT_SHAFT_Z + sz * (TT_MOUNT_Z_PITCH / 2.0)
                pan_head_h = 2.0
                head_cx = sx * (WHEEL_OUTER_WALL - TT_BOLT_COUNTERBORE_DEPTH + pan_head_h / 2.0)
                bolt_head_mock = Cylinder(
                    radius=5.6 / 2.0,
                    height=pan_head_h,
                    rotation=(0, 90, 0),
                    align=(Align.CENTER, Align.CENTER, Align.CENTER),
                ).translate((head_cx, TT_MOUNT_Y, bolt_z))
                self.assertLess(
                    _intersect_vol(wheel, bolt_head_mock),
                    0.01,
                    f"TT motor M3 pan-head collides with wheel (sx={sx}, sz={sz})",
                )

        # 4. 上部カバー組立姿勢 (X軸180°反転 -> Z=BASE_H..BASE_H+TOP_H) ＋ 基板縦スタック無干渉
        top_assembled = top.moved(
            Plane.XY.location * Rot(X=180) * Plane(origin=(0, 0, -(BASE_H + TOP_H))).location
        )
        self.assertLess(_intersect_vol(bottom, top_assembled), 1.0, "Top cover lip collides")
        self.assertLess(
            _intersect_vol(top_assembled, pcb_stack_mock),
            0.1,
            "Internal electronics stack (30.5mm) collides with top cover",
        )

        # 4a. 水平前後 VL53L0X 基板モック (13.3×2.5×10.5mm) が落とし込みポケットに無干渉で収まる
        wall_inner_r = RADIUS - WALL_T
        for sy in (1.0, -1.0):
            horiz_pcb = Box(
                13.3, 2.5, 10.5, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((0.0, sy * (wall_inner_r - HORIZ_TOF_PCB_Y / 2.0), TOF_WIN_Z))
            self.assertLess(
                _intersect_vol(bottom, horiz_pcb),
                0.1,
                f"Horizontal ToF PCB sy={sy} collides with U-pocket",
            )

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

        # 5. iPhone 12 Pro 本体・背面3眼+LiDARバンプ・サイドボタン・音量ボタンが無干渉で収まる
        tilt_12pro = Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG)
        iphone_12pro_mock = Box(
            146.7, 7.4, 71.5, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(tilt_12pro * Pos(0.0, 0.0, 2.1))
        self.assertLess(
            _intersect_vol(cradle, iphone_12pro_mock),
            1.0,
            "iPhone 12 Pro mock collides with cradle",
        )

        # 背面3眼+LiDARカメラバンプ (X=+38..+71mm, Y=-Y側へ3.2mm突出, 上端付近)
        cam_bump_mock = Box(
            33.0, 3.2, 35.0, align=(Align.CENTER, Align.MAX, Align.MAX)
        ).moved(tilt_12pro * Pos(54.5, -7.4 / 2.0, 2.1 + 71.5 - 2.0))
        self.assertLess(
            _intersect_vol(cradle, cam_bump_mock),
            0.1,
            "iPhone 12 Pro camera bump collides with cradle",
        )

        # 上辺サイドボタン (X=+15.3..+31.3mm, 上辺から+1.0mm突出)
        side_btn_mock = Box(
            16.0, 3.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(tilt_12pro * Pos(23.3, 0.0, 2.1 + 71.5))
        self.assertLess(
            _intersect_vol(cradle, side_btn_mock),
            0.1,
            "iPhone 12 Pro side button collides with top hook",
        )

        # 下辺マナー/音量ボタン帯 (X=+9..+48mm, 下辺から-1.0mm突出)
        vol_btn_mock = Box(
            39.0, 3.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.MAX)
        ).moved(tilt_12pro * Pos(28.5, 0.0, 2.1))
        self.assertLess(
            _intersect_vol(cradle, vol_btn_mock),
            0.1,
            "iPhone 12 Pro volume/mute buttons collide with tray",
        )

        # 左右 X 方向脱落防止エンドストッパー壁が両端に実在し、L字Lightningプラグを邪魔しない
        for sx in (-1.0, 1.0):
            end_probe = Box(
                CRADLE_END_WALL_T - 0.4, 8.0, CRADLE_END_WALL_H - 6.0,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
            ).moved(tilt_12pro * Pos(sx * (IPHONE_W / 2.0 + CRADLE_END_WALL_T / 2.0), 0.0, 4.0))
            self.assertGreater(
                _intersect_vol(cradle, end_probe),
                200.0,
                f"Cradle lateral X-retention end wall missing on sx={sx}",
            )
        lightning_plug_mock = Box(
            14.0, 8.0, 14.0, align=(Align.MAX, Align.CENTER, Align.CENTER)
        ).moved(tilt_12pro * Pos(-IPHONE_W / 2.0, 0.0, 2.1 + 71.5 / 2.0))
        self.assertLess(
            _intersect_vol(cradle, lightning_plug_mock),
            0.1,
            "L-shaped Lightning plug collides with -X end stopper",
        )

    def test_05_step_files_exported(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            exported = export_all_steps(tmpdir)
            expected = {
                "ai_bot_bottom.step",
                "ai_bot_top.step",
                "ai_bot_cradle.step",
                "ai_bot_hardware.step",
            }
            self.assertEqual(set(exported.keys()), expected)
            for fname, path in exported.items():
                self.assertTrue(os.path.isfile(path) and os.path.getsize(path) > 5000, fname)


if __name__ == "__main__":
    unittest.main()
