"""
AI Bot ハメ合い検証用テストピース (ai_bot_fit_test.py) 自動検証テスト
実行: PYTHONPATH=ai-bot/models conda run -n cq-conda-env python -m unittest ai-bot/models/test_ai_bot_fit_test.py -v
"""

import os
import tempfile
import unittest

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
from ai_bot_fit_test import (
    build_fit_cliff_tof,
    build_fit_horiz_tof,
    build_fit_switch_usbc,
    build_fit_wheel_mount,
    export_all_fit_tests,
)


def _subtract_vol(a, b) -> float:
    diff = a - b
    return sum(s.volume for s in diff.solids()) if diff else 0.0


class TestAiBotFitTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.bottom = build_bottom_chassis()
        cls.pieces = {
            "wheel_mount": build_fit_wheel_mount(cls.bottom),
            "cliff_tof": build_fit_cliff_tof(cls.bottom),
            "horiz_tof": build_fit_horiz_tof(cls.bottom),
            "switch_usbc": build_fit_switch_usbc(cls.bottom),
        }

    def test_01_valid_single_solid_centered_on_z0(self) -> None:
        for name, part in self.pieces.items():
            with self.subTest(piece=name):
                self.assertTrue(part.is_valid, f"{name} is not valid")
                solids = part.solids()
                self.assertEqual(len(solids), 1, f"{name} has {len(solids)} disjoint solids")
                min_vol = 1000.0 if name == "cliff_tof" else 2000.0
                self.assertGreater(part.volume, min_vol)
                bb = part.bounding_box()
                self.assertAlmostEqual(bb.min.Z, 0.0, delta=0.05)
                self.assertAlmostEqual((bb.min.X + bb.max.X) / 2.0, 0.0, delta=0.05)
                self.assertAlmostEqual((bb.min.Y + bb.max.Y) / 2.0, 0.0, delta=0.05)

    def test_02_exact_brep_subset_of_bottom_chassis(self) -> None:
        """切り出しパーツを元座標へ戻した際、本体シャーシと 0.05mm3 未満で一致（乖離ゼロ）を検証する。"""
        # 既知の元座標範囲をそれぞれ確認するため、本体との差体積で厳密一致を検証
        import math
        from build123d import Align, Box, BuildPart, BuildSketch, Plane, Polygon, extrude

        ox = TOF_HOLE_PITCH + 2.0 * CLIFF_POST_R + 2.0
        oy = 2.0 * CLIFF_APERTURE_R + 2.4
        hw = 2.0 * HORIZ_TOF_BOSS_X_OUT + 4.0

        with BuildPart() as sec:
            a0, a1 = math.radians(219.5), math.radians(258.5)
            r_in, r_out = 73.0, RADIUS + 2.0
            pts = [(r_in * math.cos(a0), r_in * math.sin(a0))]
            for i in range(17):
                a = a0 + (a1 - a0) * i / 16.0
                pts.append((r_out * math.cos(a), r_out * math.sin(a)))
            pts.append((r_in * math.cos(a1), r_in * math.sin(a1)))
            with BuildSketch(Plane.XY):
                Polygon(*pts)
            extrude(amount=BASE_H + 1.0)

        crops = {
            "wheel_mount": Box(28.0, 60.0, 32.0, align=(Align.MIN, Align.CENTER, Align.MIN)).translate(
                (WHEEL_INNER_X - 23.0, -14.0, -0.5)
            ),
            "cliff_tof": Box(ox, oy, CLIFF_TOF_Z + 1.0, align=(Align.CENTER, Align.CENTER, Align.MIN)).translate(
                (CLIFF_TOF_X, -CLIFF_TOF_Y, -0.5)
            ),
            "horiz_tof": Box(hw, 20.0, BASE_H + 1.0, align=(Align.CENTER, Align.MIN, Align.MIN)).translate(
                (0.0, 76.0, -0.5)
            ),
            "switch_usbc": sec.part.translate((0.0, 0.0, -0.5)),
        }

        for name, crop in crops.items():
            with self.subTest(piece=name):
                raw = self.bottom & crop
                bb = raw.bounding_box()
                dx = (bb.min.X + bb.max.X) / 2.0
                dy = (bb.min.Y + bb.max.Y) / 2.0
                dz = bb.min.Z
                restored = self.pieces[name].translate((dx, dy, dz))
                self.assertAlmostEqual(self.pieces[name].volume, raw.volume, delta=0.1)
                self.assertLess(
                    _subtract_vol(restored, self.bottom),
                    0.05,
                    f"{name} diverged from build_bottom_chassis()!",
                )

    def test_03_step_files_exported(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            exported = export_all_fit_tests(tmpdir)
            expected = {
                "ai_bot_fit_wheel_mount.step",
                "ai_bot_fit_cliff_tof.step",
                "ai_bot_fit_horiz_tof.step",
                "ai_bot_fit_switch_usbc.step",
            }
            self.assertEqual(set(exported.keys()), expected)
            for fname, path in exported.items():
                self.assertTrue(os.path.isfile(path) and os.path.getsize(path) > 5000, fname)


if __name__ == "__main__":
    unittest.main()
