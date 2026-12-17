#!/usr/bin/env bash
set -euo pipefail

# 4キャラクターの Rive シーンを検証・パブリッシュして Flutter アセットへ反映する。
# 事前条件: `rive login` で認証済みであること。

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS_DIR="${SCRIPT_DIR}/../app/assets/rive"
SCENES=(cat_face oneesan_face dog_face kaomoji_face)

mkdir -p "${ASSETS_DIR}"

for scene in "${SCENES[@]}"; do
  scene_dir="${SCRIPT_DIR}/${scene}"
  echo "=== [${scene}] verify & publish ==="
  (
    cd "${scene_dir}"
    rive . --verify
    rive . --publish
  )

  riv_file="$(find "${scene_dir}/build" -maxdepth 2 -name '*.riv' | head -n 1 || true)"
  if [[ -z "${riv_file}" || ! -f "${riv_file}" ]]; then
    echo "error: ${scene}/build 配下に .riv が見つかりませんでした" >&2
    exit 1
  fi

  cp "${riv_file}" "${ASSETS_DIR}/${scene}.riv"
  echo "copied -> ../app/assets/rive/${scene}.riv"
done

echo "All 4 Rive assets published and synced successfully."
