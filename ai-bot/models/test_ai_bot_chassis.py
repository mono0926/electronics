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
    A1257_LPLUG_PROTRUSION,
    BASE_H,
    BATTERY_L,
    BATTERY_OFFSET_Y,
    CASTER_BOLT_ANGLES,
    CASTER_BOLT_R,
    CASTER_H,
    CASTER_OFFSET_Y,
    CHASSIS_DIA,
    CLIFF_APERTURE_R,
    CLIFF_FRONT_ROT_DEG,
    CLIFF_FRONT_X,
    CLIFF_FRONT_Y,
    CLIFF_TOF_X,
    CLIFF_TOF_Y,
    CLIFF_TOF_Z,
    CRADLE_CLIP_W,
    CRADLE_END_WALL_H,
    CRADLE_END_WALL_T,
    CRADLE_SIDE_LIP_IN,
    CRADLE_SPRING_W,
    CRADLE_TILT_ORIGIN,
    CRADLE_TRAY_W,
    FLOOR_T,
    GROUND_DROP,
    HORIZ_TOF_FACE_Y,
    HORIZ_TOF_SEAT_Y,
    IPHONE_H,
    IPHONE_T,
    IPHONE_TILT_DEG,
    IPHONE_W,
    LID_LIP_H,
    M3_INSERT_DEPTH,
    PCB_SHELF_Z,
    RADIUS,
    REAR_USBC_ANG_DEG,
    REAR_USBC_BACKSTOP_R,
    REAR_USBC_BACKSTOP_T,
    REAR_USBC_BOOT_END_H,
    REAR_USBC_BOOT_END_W,
    REAR_USBC_CABLE_DIA,
    REAR_USBC_CLAMP_RIB_H,
    REAR_USBC_CLAMP_T,
    REAR_USBC_CLAMP_Y_SHIFT,
    REAR_USBC_EAR_H,
    REAR_USBC_FLOOR_Z,
    REAR_USBC_INSERT_R,
    REAR_USBC_INSERT_U,
    REAR_USBC_SHELL_H,
    REAR_USBC_SHELL_W,
    REAR_USBC_TOTAL_L,
    SKID_H,
    SW_ANG_DEG,
    SW_CENTER_Z,
    SW_CLAW_WALL_T,
    SW_CUT_H,
    SW_CUT_W,
    SW_OFFSET_X,
    TOF_HOLE_PITCH,
    TOF_PCB_LEN,
    TOF_PCB_W,
    TOF_WIN_W,
    TOF_WIN_Z,
    TOP_H,
    TT_BOLT_COUNTERBORE_DEPTH,
    TT_MOUNT_Y,
    TT_MOUNT_Z_PITCH,
    TT_SHAFT_Z,
    WALL_T,
    WHEEL_DIA,
    WHEEL_INNER_X,
    WHEEL_OUTER_WALL,
    WHEEL_W,
    WHEEL_WELL_HALF_Y,
    build_bottom_chassis,
    build_bottom_hardware,
    build_cradle_clip,
    build_iphone_cradle,
    build_rear_usbc_clamp,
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
            "cradle_clip": build_cradle_clip(),
            "rear_usbc_clamp": build_rear_usbc_clamp(),
            "hardware": build_bottom_hardware(),
        }

    def test_01_ground_coplanarity_math(self) -> None:
        self.assertAlmostEqual(GROUND_DROP, 16.0, places=5)
        self.assertGreaterEqual(GROUND_DROP, CASTER_H)
        self.assertAlmostEqual(SKID_H, GROUND_DROP - 3.0, places=5)

    def test_02_parts_valid_watertight_and_on_z0(self) -> None:
        for name, part in self.parts.items():
            with self.subTest(part=name):
                self.assertTrue(part.is_valid, f"{name} is not a valid solid")
                self.assertGreater(part.volume, 500.0)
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

        # 1. Anker A1257 (114x71x16mm, USBポート＝前方 +Y 向き) 実寸バッテリー ＋ 全 3 ポート前方プラグ空間検証
        batt = Box(71.2, 114.2, 16.0, align=(Align.CENTER, Align.CENTER, Align.MIN)).translate(
            (0, BATTERY_OFFSET_Y, FLOOR_T + 0.1)
        )
        self.assertLess(_intersect_vol(bottom, batt), 1.0, "Battery collides with bottom chassis")
        batt_front_y = BATTERY_OFFSET_Y + 114.0 / 2.0  # +55.5mm
        # 全 3 ポート前方クリアランス検証 (USB-C1: X=+17 / USB-A: X=-2 / USB-C2: X=-20)
        for pname, px, pw, plen in (
            ("USB-C1_front", 17.0, 12.5, 31.0),
            ("USB-A_front", -2.0, 15.0, 29.0),
            ("USB-C2_front", -20.0, 12.5, 30.5),
        ):
            plug_corridor = Box(pw, plen, 9.0, align=(Align.CENTER, Align.MIN, Align.CENTER)).translate(
                (px, batt_front_y + 0.2, FLOOR_T + 8.0)
            )
            self.assertLess(
                _intersect_vol(bottom, plug_corridor),
                0.1,
                f"Battery front port {pname} corridor blocked",
            )
        # 両外側 USB-C1/C2 上方 (Z=15..55mm) は水平 ToF からも完全離隔しケーブル立ち上げ自由
        for pname, px in (("USB-C1_rise", 19.0), ("USB-C2_rise", -21.0)):
            rise_corridor = Box(8.0, 24.0, 40.0, align=(Align.CENTER, Align.MIN, Align.MIN)).translate(
                (px, batt_front_y + 2.0, 15.0)
            )
            self.assertLess(
                _intersect_vol(bottom, rise_corridor),
                0.1,
                f"Battery front port {pname} vertical cable rise blocked",
            )
        # sauyeal 0.25M オス L字を Anker A1257 へ上向き(+Z)に挿した際の実測前方突出 18.7mm が全ポートで非干渉
        for pname, px in (("C1", 17.0), ("A", -2.0), ("C2", -20.0)):
            lplug_mock = Box(
                13.0, A1257_LPLUG_PROTRUSION, 30.0, align=(Align.CENTER, Align.MIN, Align.MIN)
            ).translate((px, batt_front_y, FLOOR_T + 1.0))
            self.assertLess(
                _intersect_vol(bottom, lplug_mock),
                0.05,
                f"Anker A1257 forward L-plug ({A1257_LPLUG_PROTRUSION}mm) collides at port {pname}",
            )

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

        # 3. 左右 65mm タイヤ (TIR-65BTT) ＋ 実物ノギス計測 20.4mm 幅 TTモーター (突起込み) ＋ M3なべねじ頭
        for sx in (-1.0, 1.0):
            wheel = Cylinder(
                radius=WHEEL_DIA / 2.0,
                height=WHEEL_W,
                rotation=(0, 90, 0),
                align=(Align.CENTER, Align.CENTER, Align.CENTER),
            ).translate((sx * (WHEEL_OUTER_WALL + WHEEL_W / 2.0 + 1.5), 0.0, TT_SHAFT_Z))
            self.assertLess(_intersect_vol(bottom, wheel), 1.0, f"Wheel sx={sx} collides")

            # 実物 TT モーター筐体:
            #   1) 前部ギヤボックス本体 (幅18.8mm, 長さ70.0mm, 高さ22.4mm)
            #   2) 前部内側白い副軸/丸ボス突起 (ノギス実測幅 20.4mm, Y=-18..+4mm)
            #   3) 後部左右フック＋透明シリコンバンド (ノギス実測幅 22.1mm: 両側へ各約1.7mm突出, Y=-60..-26mm)
            #   4) 後部外側赤黒リード線引き出し空間 (外側へ+4.5mm, Y=-56..-40mm) & 前端凸タブ (+2.5mm)
            w_in = WHEEL_INNER_X  # 61.6mm
            tt_body = Box(
                18.8, 70.0, 22.4, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((sx * (w_in - 18.8 / 2.0 - 0.1), -23.75, TT_SHAFT_Z))
            tt_front_protrusions = Box(
                20.4, 24.0, 9.0, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((sx * (w_in - 20.4 / 2.0 - 0.1), -8.0, TT_SHAFT_Z))
            tt_rear_strap = Box(
                22.1, 34.0, 22.4, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((sx * (w_in - 18.8 / 2.0), -43.5, TT_SHAFT_Z))
            tt_rear_wires = Box(
                5.0, 16.0, 10.0, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((sx * (w_in + 3.0), -48.0, TT_SHAFT_Z))
            tt_front_tab = Box(
                6.0, 3.0, 8.0, align=(Align.CENTER, Align.MIN, Align.CENTER)
            ).translate((sx * (w_in - 9.5), 11.2, TT_SHAFT_Z))
            self.assertLess(
                _intersect_vol(bottom, tt_body), 0.1, f"TT motor main body sx={sx} collides"
            )
            self.assertLess(
                _intersect_vol(bottom, tt_front_protrusions),
                0.1,
                f"TT motor 20.4mm front boss/bushing protrusions sx={sx} collide",
            )
            self.assertLess(
                _intersect_vol(bottom, tt_rear_strap),
                0.1,
                f"TT motor 22.1mm rear silicone strap/hooks sx={sx} collide",
            )
            self.assertLess(
                _intersect_vol(bottom, tt_rear_wires),
                0.1,
                f"TT motor rear red/black lead wires sx={sx} collide with M3 boss",
            )
            self.assertLess(
                _intersect_vol(bottom, tt_front_tab),
                0.1,
                f"TT motor front tab sx={sx} collides",
            )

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
                # M3 なべ小ねじ頭 (Ø5.5mm) が貫通穴へ抜け落ちず座ぐり底面 (残肉厚 1.6mm) で確実に受け止められることを検証
                seat_probe = Cylinder(
                    radius=5.5 / 2.0,
                    height=1.0,
                    rotation=(0, 90, 0),
                    align=(Align.CENTER, Align.CENTER, Align.CENTER),
                ).translate((sx * (WHEEL_OUTER_WALL - TT_BOLT_COUNTERBORE_DEPTH - 0.5), TT_MOUNT_Y, bolt_z))
                self.assertGreater(
                    _intersect_vol(bottom, seat_probe),
                    8.0,
                    f"TT motor M3 screw head (Ø5.5mm) has insufficient bearing seat (sx={sx}, sz={sz})",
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

        # 4a. 水平前後 VL53L0X 実測基板モック (25.1×12.9×1.6mm, 20.0mmピッチ2穴M3ネジ止め + 光学ビーム + 5線配線 + M3貫通ボルト)
        for sy in (1.0, -1.0):
            pcb_cy = sy * (HORIZ_TOF_FACE_Y - 1.6 / 2.0 - 0.1)
            horiz_ears_pcb = Box(
                TOF_PCB_LEN, 1.6, TOF_PCB_W, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((0.0, pcb_cy, TOF_WIN_Z))
            horiz_optical_beam = Box(
                TOF_WIN_W - 0.2, 12.0, 7.8, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((0.0, sy * 93.5, TOF_WIN_Z - 0.5))
            horiz_wire_exit = Box(
                15.0, 8.0, 11.0, align=(Align.CENTER, Align.CENTER, Align.CENTER)
            ).translate((0.0, sy * (HORIZ_TOF_FACE_Y - 6.0), TOF_WIN_Z))
            self.assertLess(
                _intersect_vol(bottom, horiz_ears_pcb),
                0.1,
                f"Horizontal VL53L0X PCB (25.1x12.9mm) sy={sy} collides with mount",
            )
            self.assertLess(
                _intersect_vol(bottom, horiz_optical_beam),
                0.01,
                f"Horizontal ToF optical window sy={sy} is blocked (not cut through outer wall)!",
            )
            self.assertLess(
                _intersect_vol(bottom, horiz_wire_exit),
                0.1,
                f"Horizontal ToF 5-wire rear exit sy={sy} blocked by M3 boss or mount",
            )
            # 左右 2 穴 (X=±10.0mm) を M3 ボルト軸 (Ø3.0mm) が貫通し、外壁座面で頭が支持されることを検証
            for sx in (-1.0, 1.0):
                hx = sx * (TOF_HOLE_PITCH / 2.0)
                m3_shank = Cylinder(
                    radius=1.5,
                    height=12.0,
                    rotation=(90, 0, 0),
                    align=(Align.CENTER, Align.CENTER, Align.CENTER),
                ).translate((hx, sy * HORIZ_TOF_FACE_Y, TOF_WIN_Z))
                self.assertLess(
                    _intersect_vol(bottom, m3_shank),
                    0.05,
                    f"Horizontal ToF M3 bolt hole sy={sy}, sx={sx} is blocked",
                )
                seat_probe = Cylinder(
                    radius=5.5 / 2.0,
                    height=1.5,
                    rotation=(90, 0, 0),
                    align=(Align.CENTER, Align.CENTER, Align.CENTER),
                ).translate((hx, sy * (HORIZ_TOF_SEAT_Y - 0.8), TOF_WIN_Z))
                self.assertGreater(
                    _intersect_vol(bottom, seat_probe),
                    10.0,
                    f"Horizontal ToF M3 head bearing seat sy={sy}, sx={sx} insufficient",
                )
            # 上蓋 90°/270° ボスが水平 ToF 上方空間 (Z=32.6..41.4mm) に干渉しないこと
            horiz_headroom = Box(
                TOF_PCB_LEN, 2.2, 8.8, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).translate((0.0, pcb_cy, 32.6))
            self.assertLess(
                _intersect_vol(bottom, horiz_headroom),
                0.1,
                f"Horizontal ToF upper headroom sy={sy} blocked by 90/270deg M3 boss",
            )

        # 4b. 前後下向き VL53L0X 実測基板モック (25.1×12.9×1.6mm + 短辺余裕14.0mm + 中央チップ/6ピンはんだ列) & 25°FoV & M3インサート穴
        #     前方 (0x32) は前右斜め外寄り接線配置、後方 (0x33) は (31.0, -70.5)
        cliff_specs = (
            ("front_0x32", CLIFF_FRONT_X, CLIFF_FRONT_Y, CLIFF_FRONT_ROT_DEG),
            ("rear_0x33", CLIFF_TOF_X, -CLIFF_TOF_Y, 0.0),
        )
        for label, cx, cy, rot_deg in cliff_specs:
            pose = Pos(cx, cy, 0.0) * Rot(Z=rot_deg)
            cliff_pcb = Box(
                TOF_PCB_LEN + 0.4, 14.0, 1.6, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).moved(pose * Pos(0.0, 0.0, CLIFF_TOF_Z + 0.1))
            cliff_sensor_chip = Box(
                6.0, 4.0, 1.5, align=(Align.CENTER, Align.CENTER, Align.MAX)
            ).moved(pose * Pos(0.0, 0.0, CLIFF_TOF_Z))
            cliff_pin_solder = Box(
                15.5, 3.0, 1.8, align=(Align.CENTER, Align.CENTER, Align.MAX)
            ).moved(pose * Pos(0.0, 5.0, CLIFF_TOF_Z))
            self.assertLess(
                _intersect_vol(bottom, cliff_pcb),
                0.1,
                f"Cliff VL53L0X PCB (25.5x14.0mm) {label} collides with standoffs",
            )
            self.assertLess(
                _intersect_vol(bottom, cliff_sensor_chip),
                0.1,
                f"Cliff VL53L0X optical chip {label} collides with standoffs",
            )
            self.assertLess(
                _intersect_vol(bottom, cliff_pin_solder),
                0.1,
                f"Cliff VL53L0X 6-pin solder row {label} collides with standoffs",
            )
            # 受光窓 4.0mm (top_radius=2.0) 基準の ST AN4907 35° キープアウト錐体 (片側 17.5°)
            keepout_r = 2.0 + CLIFF_TOF_Z * math.tan(math.radians(17.5))
            self.assertGreaterEqual(
                CLIFF_APERTURE_R,
                keepout_r + 0.8,
                f"Cliff aperture radius {CLIFF_APERTURE_R:.2f}mm lacks margin over 35-deg keep-out {keepout_r:.2f}mm",
            )
            fov_cone = Cone(
                bottom_radius=keepout_r,
                top_radius=2.0,
                height=CLIFF_TOF_Z,
                align=(Align.CENTER, Align.CENTER, Align.MIN),
            ).translate((cx, cy, 0.0))
            self.assertLess(
                _intersect_vol(bottom, fov_cone),
                0.1,
                f"Cliff ToF 35-deg keep-out cone {label} occluded by bottom chassis",
            )
            # 左右 2 穴 (X_local=±10.0mm) の M3 インサート穴＆ネジ先端逃げ穴が貫通開孔していること
            for sx in (-1.0, 1.0):
                insert_probe = Cylinder(
                    radius=2.2,
                    height=M3_INSERT_DEPTH - 0.2,
                    align=(Align.CENTER, Align.CENTER, Align.MAX),
                ).moved(pose * Pos(sx * (TOF_HOLE_PITCH / 2.0), 0.0, CLIFF_TOF_Z))
                self.assertLess(
                    _intersect_vol(bottom, insert_probe),
                    0.05,
                    f"Cliff ToF M3 insert hole {label} sx={sx} is blocked",
                )
                bolt_tip_probe = Cylinder(
                    radius=1.5,
                    height=9.5,
                    align=(Align.CENTER, Align.CENTER, Align.MAX),
                ).moved(pose * Pos(sx * (TOF_HOLE_PITCH / 2.0), 0.0, CLIFF_TOF_Z))
                self.assertLess(
                    _intersect_vol(bottom, bolt_tip_probe),
                    0.05,
                    f"Cliff ToF M3 bolt clearance bore {label} sx={sx} is blocked",
                )

        # 4c. 背面パネル内蔵・外部 USB-C 充電ポート (sauyeal 0.25M 実測準拠: 12.4×6.7×33.0mm) ＋ クランプ＆物理背当て壁
        usbc_rot = Rot(Z=REAR_USBC_ANG_DEG)
        # sauyeal メスアルミ殻(23.0mm)＋フラット黒ゴム(10.0mm)＝計 33.0mm (r=60.8..93.8mm) がクレードル底面リブ上に無干渉収容
        usbc_female_mock = Box(
            REAR_USBC_TOTAL_L, REAR_USBC_SHELL_W, REAR_USBC_SHELL_H, align=(Align.MAX, Align.CENTER, Align.MIN)
        ).moved(usbc_rot * Pos(93.8, 0.0, REAR_USBC_FLOOR_Z + 0.4))
        self.assertLess(
            _intersect_vol(bottom, usbc_female_mock),
            0.1,
            "sauyeal female body (12.4x6.7x33.0mm) collides with rear cradle",
        )
        self.assertLess(
            _intersect_vol(top_assembled, usbc_female_mock),
            0.1,
            "sauyeal female body collides with top cover",
        )
        # 外壁から USB-C 口 (幅 12.4×厚 6.7mm) へ充電プラグが完全に進入できること
        usbc_male_entry = Box(
            18.0, REAR_USBC_SHELL_W, REAR_USBC_SHELL_H, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(usbc_rot * Pos(95.0, 0.0, REAR_USBC_FLOOR_Z + 0.4))
        self.assertLess(
            _intersect_vol(bottom, usbc_male_entry),
            0.05,
            "Rear USB-C outer wall charging window is blocked",
        )
        # 上部クランプ押さえ＋背当て壁 (ai_bot_rear_usbc_clamp) 組立配置時の無干渉＆物理ストッパー機能検証
        clamp = self.parts["rear_usbc_clamp"]
        clamp_top_z = REAR_USBC_FLOOR_Z + 0.4 + REAR_USBC_SHELL_H + REAR_USBC_CLAMP_RIB_H + REAR_USBC_CLAMP_T  # 50.3mm
        clamp_assembled = clamp.moved(
            usbc_rot * Pos(REAR_USBC_INSERT_R + REAR_USBC_CLAMP_Y_SHIFT, 0.0, clamp_top_z) * Rot(Z=90) * Rot(X=180)
        )
        self.assertLess(
            _intersect_vol(bottom, clamp_assembled),
            0.1,
            "Assembled rear USB-C clamp/backstop collides with bottom chassis",
        )
        self.assertLess(
            _intersect_vol(top_assembled, clamp_assembled),
            0.1,
            "Assembled rear USB-C clamp/backstop collides with top cover",
        )
        self.assertLess(
            _intersect_vol(clamp_assembled, usbc_female_mock),
            0.1,
            "Assembled rear USB-C clamp/backstop collides with seated sauyeal 33mm body",
        )
        self.assertLess(
            _intersect_vol(clamp_assembled, pcb),
            0.05,
            "Assembled rear USB-C clamp/backstop collides with PCB board",
        )
        self.assertLess(
            _intersect_vol(clamp_assembled, pcb_stack_mock),
            0.05,
            "Assembled rear USB-C clamp/backstop collides with PCB component stack (68x90mm)",
        )
        # 物理段差ストッパー検証: 実測黒ゴム末端 (幅7.0×厚6.4mm) を r=60.5mm よりさらに 2.0mm 奥へ押し込もうとすると背当て壁で確実にブロック
        push_past_probe = Box(
            2.0, REAR_USBC_BOOT_END_W, REAR_USBC_BOOT_END_H, align=(Align.MAX, Align.CENTER, Align.CENTER)
        ).moved(usbc_rot * Pos(REAR_USBC_BACKSTOP_R, 0.0, REAR_USBC_FLOOR_Z + 0.4 + REAR_USBC_SHELL_H / 2.0))
        self.assertGreater(
            _intersect_vol(clamp_assembled, push_past_probe),
            15.0,
            "Rear USB-C clamp backstop wall fails to physically block 7.0x6.4mm rubber boot push",
        )
        # 実測 Ø4.6mm 網組ケーブルが狭い 5.0mm U字スリットを通過し、背当て壁出口直後から左回廊 (-X側) へ 45° カーブできること
        braid_cable_probe = Cylinder(
            radius=REAR_USBC_CABLE_DIA / 2.0,
            height=8.0,
            rotation=(0, 90, 0),
            align=(Align.CENTER, Align.CENTER, Align.CENTER),
        ).moved(usbc_rot * Pos(REAR_USBC_BACKSTOP_R - 1.5, 0.0, REAR_USBC_FLOOR_Z + 0.4 + REAR_USBC_SHELL_H / 2.0))
        self.assertLess(
            _intersect_vol(clamp_assembled, braid_cable_probe),
            0.05,
            "Braided Ø4.6mm cable collides with rear backstop U-slot",
        )
        loc_clamp_pre = (
            usbc_rot
            * Pos(REAR_USBC_INSERT_R + REAR_USBC_CLAMP_Y_SHIFT, 0.0, clamp_top_z)
            * Rot(Z=90)
            * Rot(X=180)
            * Pos(0.0, -REAR_USBC_CLAMP_Y_SHIFT, 0.0)
        )
        y_stop_out = REAR_USBC_BACKSTOP_R - REAR_USBC_INSERT_R - REAR_USBC_BACKSTOP_T
        braid_left_sweep = Cylinder(
            radius=REAR_USBC_CABLE_DIA / 2.0,
            height=16.0,
            align=(Align.CENTER, Align.CENTER, Align.MIN),
        ).moved(loc_clamp_pre * Pos(0.0, y_stop_out - 0.5, 6.95) * Rot(X=90) * Rot(Y=-45))
        self.assertLess(
            _intersect_vol(clamp_assembled, braid_left_sweep),
            0.05,
            "Braided Ø4.6mm cable curving toward left corridor collides with rear backstop",
        )
        # M3×10mm ボルト軸 (貫入 Z=40.3..46.6mm) ＆ DIN912頭 (Z=50.3..53.3mm) 非干渉
        ear_top_z = REAR_USBC_FLOOR_Z + REAR_USBC_EAR_H
        for su in (-1.0, 1.0):
            bolt_shaft = Cylinder(
                radius=1.5, height=9.5, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).moved(usbc_rot * Pos(REAR_USBC_INSERT_R, su * REAR_USBC_INSERT_U, ear_top_z - 9.4))
            self.assertLess(
                _intersect_vol(bottom, bolt_shaft),
                0.05,
                f"Rear USB-C M3x10mm bolt clearance bore blocked on su={su}",
            )
            bolt_head = Cylinder(
                radius=5.6 / 2.0, height=3.1, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).moved(usbc_rot * Pos(REAR_USBC_INSERT_R, su * REAR_USBC_INSERT_U, clamp_top_z))
            self.assertLess(
                _intersect_vol(top_assembled, bolt_head),
                0.05,
                f"Rear USB-C M3 DIN912 bolt head collides with top cover on su={su}",
            )
        # 背面 2 極ロッカースイッチ (uxcell KCD1-104: 胴体 12.6×18.7×14.4mm + 端子8mm = 奥行22.4mm, 爪 22.0mm)
        # 1) 胴体 (12.6×18.7mm) が外壁を放射方向垂直に完全貫通通過できること
        sw_rot = Rot(Z=SW_ANG_DEG)
        sw_pass_mock = Box(
            WALL_T + 4.0, 12.6, 18.7, align=(Align.CENTER, Align.CENTER, Align.CENTER)
        ).moved(sw_rot * Pos(RADIUS - WALL_T / 2.0, 0.0, SW_CENTER_Z))
        self.assertLess(
            _intersect_vol(bottom, sw_pass_mock),
            0.05,
            "Rear KCD1-104 switch body (12.6x18.7mm) blocked at radial cutout",
        )
        # 2) 内側へ張り出す胴体＋爪(22.0mm)＋端子(計22.4mm)が背面USB-Cクレードル等と完全非干渉
        sw_body_mock = Box(
            20.0, 13.0, 22.0, align=(Align.MAX, Align.CENTER, Align.CENTER)
        ).moved(sw_rot * Pos(RADIUS - WALL_T - 0.6, 0.0, SW_CENTER_Z))
        self.assertLess(
            _intersect_vol(bottom, sw_body_mock),
            0.05,
            "Rear KCD1-104 power switch inward body/clips collide with rear USB-C cradle",
        )
        # 3) 内側爪逃げ段落としにより、上爪係合帯が実効壁厚 1.8mm へ薄肉化されつつ残壁が確実に残ること
        sw_claw_z = SW_CENTER_Z + SW_CUT_H / 2.0 + 0.9
        sw_relief_clear = Box(
            1.5, 10.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.CENTER)
        ).moved(sw_rot * Pos(RADIUS - SW_CLAW_WALL_T - 0.8, 0.0, sw_claw_z))
        self.assertLess(
            _intersect_vol(bottom, sw_relief_clear),
            0.05,
            "KCD1-104 switch inner claw relief pocket is blocked",
        )
        sw_claw_wall = Box(
            1.2, 10.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.CENTER)
        ).moved(sw_rot * Pos(RADIUS - SW_CLAW_WALL_T / 2.0, 0.0, sw_claw_z))
        self.assertGreater(
            _intersect_vol(bottom, sw_claw_wall),
            5.0,
            "KCD1-104 switch 1.8mm claw engagement wall is missing",
        )

        # 5. iPhone 12 Pro 実測 (147.0 × 72.4 × 8.3mm 保護ガラス貼付) ドロップイン無干渉 & ソフト板バネ検証
        tilt_12pro = Pos(*CRADLE_TILT_ORIGIN) * Rot(X=IPHONE_TILT_DEG)
        y_front_ref = IPHONE_T / 2.0  # +4.7mm (画面前面は前リップ基準面に当接)

        # 5a. 背面ソフト板バネ領域 (|X| <= 7mm) を除く全ドロップイン空間 (Z=2.1..95mm) が
        #     保護ガラス付き 8.3mm 厚み (Y = +4.65 - 8.3 .. +4.65) で完全非干渉 (上から 1 秒差し込み可能!)
        for sx in (-1.0, 1.0):
            wing_w = (147.0 - 15.0) / 2.0  # 66.0mm (中央板バネ幅11mm+余裕4mmを回避)
            wing_cx = sx * (15.0 / 2.0 + wing_w / 2.0)
            drop_wing = Box(
                wing_w, 8.3, 92.0, align=(Align.CENTER, Align.MAX, Align.MIN)
            ).moved(tilt_12pro * Pos(wing_cx, y_front_ref - 0.05, 2.1))
            self.assertLess(
                _intersect_vol(cradle, drop_wing),
                0.1,
                f"Protected-glass iPhone 12 Pro (8.3mm) blocked during drop-in on sx={sx}",
            )
        # 上端 Z=50..95mm は中央を含め完全開放 (一体上フックが撤去されていること)
        top_open_probe = Box(
            147.0, 8.3, 45.0, align=(Align.CENTER, Align.MAX, Align.MIN)
        ).moved(tilt_12pro * Pos(0.0, y_front_ref - 0.05, 50.0))
        self.assertLess(
            _intersect_vol(cradle, top_open_probe),
            0.1,
            "Drop-in top opening is blocked by rigid hook",
        )

        # 5b. 背面ソフト板バネが裸(7.4mm)にも保護ガラス(8.3mm)にも優しく当たり、かつ上端は窓天井から自由解放
        bare_back_probe = Box(
            CRADLE_SPRING_W, 0.5, 10.0, align=(Align.CENTER, Align.MIN, Align.CENTER)
        ).moved(tilt_12pro * Pos(0.0, y_front_ref - 7.4 - 0.4, 42.0))
        self.assertGreater(
            _intersect_vol(cradle, bare_back_probe),
            5.0,
            "Back soft leaf spring does not gently reach bare 7.4mm iPhone",
        )
        spring_top_gap = Box(
            CRADLE_SPRING_W + 2.0, 6.0, 2.0, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(tilt_12pro * Pos(0.0, -IPHONE_T / 2.0 - 2.5, 47.5))
        self.assertLess(
            _intersect_vol(cradle, spring_top_gap),
            0.1,
            "Leaf spring top tip is fused to cooling window ceiling instead of free cantilever",
        )

        # 5c. 左右前面 L 字ガイド爪が実在しつつ、OLED 表示エリア (端から 3.5mm 内側) には一切被らない
        for sx in (-1.0, 1.0):
            side_lip_probe = Box(
                CRADLE_SIDE_LIP_IN - 0.4, 2.5, 16.0, align=(Align.CENTER, Align.MIN, Align.MIN)
            ).moved(tilt_12pro * Pos(sx * (IPHONE_W / 2.0 - CRADLE_SIDE_LIP_IN / 2.0), y_front_ref + 0.3, 6.0))
            self.assertGreater(
                _intersect_vol(cradle, side_lip_probe),
                50.0,
                f"Front L-guide retention lip missing on sx={sx}",
            )
        oled_active_probe = Box(
            147.0 - 7.0, 4.0, 64.0, align=(Align.CENTER, Align.MIN, Align.MIN)
        ).moved(tilt_12pro * Pos(0.0, y_front_ref + 0.1, 6.0))
        self.assertLess(
            _intersect_vol(cradle, oled_active_probe),
            0.1,
            "Front L-guide lip or lower tray intrudes into iPhone OLED active display / home bar area",
        )

        # 背面3眼+LiDARカメラバンプ (X=+38..+71mm, 8.3mmガラス装着時の背面 -3.6mm からさらに -3.2mm 突出)
        cam_bump_mock = Box(
            33.0, 3.2, 35.0, align=(Align.CENTER, Align.MAX, Align.MAX)
        ).moved(tilt_12pro * Pos(54.5, y_front_ref - 8.3, 2.1 + IPHONE_H - 2.0))
        self.assertLess(
            _intersect_vol(cradle, cam_bump_mock),
            0.1,
            "iPhone 12 Pro camera bump collides with cradle",
        )

        # 上辺サイドボタン (X=+15.3..+31.3mm, 上辺から+1.0mm突出)
        side_btn_mock = Box(
            16.0, 3.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.MIN)
        ).moved(tilt_12pro * Pos(23.3, y_front_ref - 4.15, 2.1 + IPHONE_H))
        self.assertLess(
            _intersect_vol(cradle, side_btn_mock),
            0.1,
            "iPhone 12 Pro side button collides with cradle",
        )

        # 下辺マナー/音量ボタン帯 (X=+9..+48mm, 下辺から-1.0mm突出)
        vol_btn_mock = Box(
            39.0, 3.0, 1.0, align=(Align.CENTER, Align.CENTER, Align.MAX)
        ).moved(tilt_12pro * Pos(28.5, y_front_ref - 4.15, 2.1))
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
        ).moved(tilt_12pro * Pos(-IPHONE_W / 2.0, y_front_ref - 4.15, 2.1 + IPHONE_H / 2.0))
        self.assertLess(
            _intersect_vol(cradle, lightning_plug_mock),
            0.1,
            "L-shaped Lightning plug collides with -X end stopper",
        )

        # 5d. 別体やわらかトップクリップ (ai_bot_cradle_clip.step) の幅・サイドボタン非接触チェック
        bb_clip = self.parts["cradle_clip"].bounding_box()
        self.assertAlmostEqual(bb_clip.max.Z, CRADLE_CLIP_W, delta=0.05)
        self.assertLess(CRADLE_CLIP_W / 2.0, 15.3 - 5.0, "Top clip approaches side button too closely")

    def test_04b_caster_3hole_thru_and_nut_clearance(self) -> None:
        """タミヤ70144 高さ16mm構成(H2+H3) の正三角形3穴貫通と内側M3ナット空間を検証する。"""
        bottom = self.parts["bottom"]
        self.assertEqual(len(CASTER_BOLT_ANGLES), 3)
        self.assertAlmostEqual(CASTER_BOLT_R, 9.50, places=3)
        for ang in CASTER_BOLT_ANGLES:
            px = CASTER_BOLT_R * math.cos(math.radians(ang))
            py = CASTER_OFFSET_Y + CASTER_BOLT_R * math.sin(math.radians(ang))
            # M3 シャフト (Ø3.0mm) が底板を完全貫通していること
            bolt_probe = Cylinder(
                radius=1.5, height=FLOOR_T + 1.0, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).translate((px, py, -0.5))
            self.assertLess(
                _intersect_vol(bottom, bolt_probe),
                1e-4,
                f"Caster 3-hole at ang={ang} is blocked",
            )
            # シャーシ内側 Z=FLOOR_T+0.1..FLOOR_T+6.0 に M3 ナット (R=3.5mm) 締結空間があること
            nut_probe = Cylinder(
                radius=3.5, height=5.5, align=(Align.CENTER, Align.CENTER, Align.MIN)
            ).translate((px, py, FLOOR_T + 0.1))
            self.assertLess(
                _intersect_vol(bottom, nut_probe),
                1e-4,
                f"Caster interior nut clearance blocked at ang={ang}",
            )

    def test_05_step_files_exported(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            exported = export_all_steps(tmpdir)
            expected = {
                "ai_bot_bottom.step",
                "ai_bot_top.step",
                "ai_bot_cradle.step",
                "ai_bot_cradle_clip.step",
                "ai_bot_rear_usbc_clamp.step",
                "ai_bot_hardware.step",
            }
            self.assertEqual(set(exported.keys()), expected)
            for fname, path in exported.items():
                self.assertTrue(os.path.isfile(path) and os.path.getsize(path) > 5000, fname)


if __name__ == "__main__":
    unittest.main()
