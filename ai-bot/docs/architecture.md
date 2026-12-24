# システム設計・アーキテクチャ — AI Bot

**iPhone 12 Pro（頭脳・目・耳・口・顔） × ESP32 2WD 丸型シャーシ（足回り）** で構成する自律 AI ペットロボットの全体設計書です。  
`ob-f/OpenBot`（小型 3D プリント車体）と `trzy/RoBart`（iPhone カメラ・ARKit SLAM・LLM エージェント制御）の知見をベースに、**「画面＝前 / 背面超広角＝高性能リアアイ」** という独自の両面活用と安全性を両立させています。

---

## 1. システム全体ブロック図

```text
┌──────────────────────────────────────────────────────────────────────┐
│                       iPhone 12 Pro (iOS / Flutter)                  │
│                                                                      │
│  [顔アニメーション UI]  (2.5D Rive / イラスト 7 スタイル切替)        │
│  [AVCaptureMultiCamSession] (A14 Bionic 対応: 前面＋背面超広角 同時) │
│    ├─ 前面 12MP カメラ ──▶ Apple Vision (顔追従) + 前方映像          │
│    └─ 背面 12MP 超広角 ──▶ 後方・広域映像 (合成 [FRONT | REAR] 送信)│
│  [CoreMotion ジャイロ] ──▶ 正確な 90° / 180° 旋回 P 制御             │
│  [AVAudioEngine (.voiceChat)] ──▶ Gemini Live API (gemini-4-live)    │
└───────────────────────────────┬──────────────────────────────────────┘
                                │
             BLE (WriteWithoutResponse 20Hz / Notify 10Hz)
             ＋ USB-C モバイルバッテリー ポート1 から常時給電
                                ▼
┌──────────────────────────────────────────────────────────────────────┐
│                    ESP32-DevKitC-32E (足回り制御)                    │
│                                                                      │
│  [BLE GATT サーバー] ──▶ 500ms ウォッチドッグ ──▶ 20ms スルーレート制限│
│  [安全衝突・段差ガード] ◀─ VL53L0X×4 (水平150mm衝突 / 下向き90mm段差ブロック)│
│         │                                                            │
│         ▼ (AIN/BIN/PWM 20kHz + STBY)                                 │
│  [TB6612FNG モジュール] ──▶ 左 TT モーター (1:120) / 右 TT モーター  │
└──────────────────────────────────────────────────────────────────────┘
```

---

## 2. 「画面＝前 / 背面＝高性能リアアイ」の建て付けと傾斜角

| 面 | 搭載センサー・機能 | 主な役割 |
| :--- | :--- | :--- |
| **前（フロント）** | 6.1インチ画面 ＋ 前面 12MP TrueDepth カメラ ＋ 前方 `VL53L0X` | 普段の走行・表情表示・お子さんとの会話・顔追従 |
| **後（リア）** | 背面 12MP 広角 ＋ **12MP 超広角 (0.5x / 120°)** ＋ **2x 望遠** ＋ **LiDAR スキャナ** ＋ 後方 `VL53L0X` | バックモニター・後退時の衝突回避・LiDAR 空間スキャン・2x望遠スポット認識＆目標物探索 |
| **傾斜角度** | 垂直から **15〜20° 画面を上向き** に傾けて固定 | 前面では床から子供を見上げやすく、背面では床のおもちゃ・障害物を超広角で捉えやすい両得角度 |

---

## 3. BLE GATT プロトコル仕様

`hardware` 側の [`ai_bot.ino`](../firmware/ai_bot/ai_bot.ino) と iPhone アプリ間の通信プロトコルは、遅延とオーバーヘッドを最小化するため **固定長バイナリ** で定義しています。

### UUID 定義（AI Bot 独自 UUID ＋ アプリ層チャレンジ認証）
- **Device Name**: `AI-Bot-ESP32`
- **Service UUID**: `a1b07001-5e4d-4c3b-9a2f-10a1b0700001`
- **Command Characteristic (Write / Write Without Response)**: `a1b07002-5e4d-4c3b-9a2f-10a1b0700001`
- **Telemetry Characteristic (Read / Notify)**: `a1b07003-5e4d-4c3b-9a2f-10a1b0700001`
- **Auth Characteristic (Read / Write)**: `a1b07004-5e4d-4c3b-9a2f-10a1b0700001`
  - 接続ごとに ESP32 が暗号学的乱数 `nonce`（8 Bytes）を生成し、クライアントは `SHA-256(nonce || PIN)` の先頭 8 Bytes を Write して定数時間検証を通過するまで駆動指令・`BYPASS_TOF` をすべて拒否（緊急停止 `ESTOP` のみ常時受理）。3 回連続失敗で自動切断。PIN 初期値は `202612`、シリアル `p<新PIN>` で NVS 保存変更可能。
- **Calibration Characteristic (Read / Write / 任意・後方互換)**: `a1b07005-5e4d-4c3b-9a2f-10a1b0700001`
  - 認証済みセッションのみ Write 受理。ESP32 内部 NVS (`ai-bot-cal`) へ前後崖センサー閾値と前後水平 ToF オフセットを永続保存（未実装の旧ファームにも問題なく接続でき、アプリ側で非対応表示のみ出す）。

### 3-1. 制御コマンド（iPhone → ESP32：4 Bytes）
送信周期：**50ms（20Hz）推奨**

| Byte | 型 | 内容 | 範囲・意味 |
| :---: | :---: | :--- | :--- |
| `0` | `uint8` | ヘッダ | `0xA5` 固定 |
| `1` | `int8` | 左モーター目標値 | `-100 〜 +100`（正＝前進、負＝後退、0＝停止） |
| `2` | `int8` | 右モーター目標値 | `-100 〜 +100`（正＝前進、負＝後退、0＝停止） |
| `3` | `uint8` | 制御フラグ | `bit0 (0x01)`: 緊急停止（即座に `STBY=LOW`）<br>`bit1 (0x02)`: ToF 衝突ガード一時バイパス（至近距離手動操作用） |

### 3-2. テレメトリ（ESP32 → iPhone：12 Bytes・Little Endian）
通知周期：**100ms（10Hz）**（アプリ側は 8 Bytes 旧形式とも後方互換）

| Byte | 型 | 内容 | 意味 |
| :---: | :---: | :--- | :--- |
| `0..1` | `uint16` | `front_mm` | 前方 ToF 距離（mm）。未接続 / 範囲外は `0xFFFF` |
| `2..3` | `uint16` | `rear_mm` | 後方 ToF 距離（mm）。未接続 / 範囲外は `0xFFFF` |
| `4` | `uint8` | `safety_flags` | `bit0`: 前方衝突ブロック中<br>`bit1`: 後方衝突ブロック中<br>`bit2`: ウォッチドッグ停止中<br>`bit3`: 緊急停止フラグ受信中<br>`bit4`: Front ToF 生存<br>`bit5`: Rear ToF 生存<br>`bit6`: 前方段差（崖）検知中<br>`bit7`: 後方段差（崖）検知中 |
| `5` | `uint8` | `safety_flags2` | `bit0`: 下向き Front ToF 生存 (`0x32`)<br>`bit1`: 下向き Rear ToF 生存 (`0x33`)<br>`bit2`: センサー欠落による安全デグレード低速中（40% 上限）<br>`bit3`: 初期化済み ToF の I2C 固着/エラー検知<br>`bit4`: BLE アプリ層チャレンジ認証待ち |
| `6..7` | `uint16` | `uptime_100ms` | 起動経過時間（0.1秒単位、ロールオーバーあり） |
| `8..9` | `uint16` | `cliff_front_mm` | 下向き前（崖）ToF 距離（mm）。未接続 / 範囲外は `0xFFFF` |
| `10..11` | `uint16` | `cliff_rear_mm` | 下向き後（崖）ToF 距離（mm）。未接続 / 範囲外は `0xFFFF` |

### 3-2b. キャリブレーション設定（双方向 Read / Write：10 Bytes・Little Endian）
シリアルモニターでは `c` で現在値表示、`C` で初期値リセット＋NVS 保存。

| Byte | 型 | 内容 | 範囲・意味 |
| :---: | :---: | :--- | :--- |
| `0` | `uint8` | マジック | `0xC1` 固定 |
| `1` | `uint8` | フラグ | `bit0 (0x01)`: NVS へ永続保存<br>`bit1 (0x02)`: デフォルト値へリセット（`CF/CR=90mm`, `offset=0mm`） |
| `2..3` | `uint16` | `cliff_front_stop_mm` | 前方下向き崖停止閾値（`45〜220mm`, 既定 `90mm`, `0` は変更なし） |
| `4..5` | `uint16` | `cliff_rear_stop_mm` | 後方下向き崖停止閾値（`45〜220mm`, 既定 `90mm`, `0` は変更なし） |
| `6..7` | `int16` | `front_offset_mm` | 前方水平 ToF 距離補正（`-100〜+100mm`, 既定 `0mm`） |
| `8..9` | `int16` | `rear_offset_mm` | 後方水平 ToF 距離補正（`-100〜+100mm`, 既定 `0mm`） |

### 3-3. ESP32 側安全機能（＋ iPhone 側コマンドリース連携）
1. **500ms BLE ウォッチドッグ ＋ iPhone 側 350ms コマンドリース**:
   - iPhone 側の BLE keep-alive は直近 `350ms` 以内に明示更新された指令のみ再送し、期限切れ・切断・再接続時は即座に `(0, 0)` へリセットします。ESP32 側でも 500ms 以上途絶または切断で即座に停止します（ESP32 タスク WDT 3秒＋I2C タイムアウト 50ms 有効）。
2. **20ms 周期スルーレート制限（ソフトスタート）＆ センサー欠落デグレード**:
   - 1 ステップ最大 `10%` ずつの加速に制限。いずれかの ToF が未接続の場合は最高速度を自動で `40%` へ制限します。
3. **150mm 衝突自動ブロック（目標＋実運動方向基準・凍結 fail-closed）**:
   - **目標指令と現在の実速度方向の双方**を監視し、前進成分がある際に `front_mm < 150` または初期化済み Front ToF の I2C 凍結（`400ms` 未更新）を検知すると即座に制動停止（後退やその場旋回は許可）。後方側も対称に保護します。
4. **90mm 超 玄関段差（崖）二段急制動（バイパス不可）**:
   - 下向き前 ToF（`0x32`）が `> 90mm`（または凍結エラー）かつ前進方向の場合、または下向き後 ToF（`0x33`）が `> 90mm`（または凍結エラー）かつ後退方向の場合は、`CMD_FLAG_BYPASS_TOF` が立っていてもソフト減速を待たず **`150ms` 短絡ブレーキ（`IN1=IN2=HIGH, STBY=HIGH`）→ `STBY=LOW`** で急停止します（安全な反対方向への離脱とその場旋回は許可）。

---

## 4. Flutter (iOS) アプリ設計（ハイブリッド AI 制御）

### 4-1. 顔 UI デザイン
- **選べる 7 スタイル（2.5D 多層 Rive ベクター × 統一トーンイラスト）**:
  - **ねこ Rive / ねこ イラスト（「みみちゃん」）**（既定）
  - **お姉さん Rive / お姉さん イラスト（「ここねお姉さん」）**
  - **犬 Rive / 犬 イラスト（「ラブさん」）**
  - **顔文字 Rive（「カオモジボット」）**: `(　´･‿･｀)` をベースに感情・音声 RMS 連動するミニマル発光表情（Super Retina XDR OLED 黒保護減光対応）

### 4-2. ステートマシン
```text
             [顔認識 / タップ / 呼びかけ]
[IDLE] ──────────────────────────────────▶ [FOLLOW_FRONT] (前面カメラで顔追従)
  ▲                                               │
  │ (終了/タイムアウト)                           │ (音声会話開始)
  │                                               ▼
[REAR_EXPLORE] ◀──(180°ジャイロ旋回＋探索)── [CONVERSATION] (Gemini Live API)
```

1. **普段（`IDLE` / `FOLLOW`）：オンデバイス無料処理（最大 15fps サーマル適応 Vision）**
   - Apple `Vision` フレームワークで前面カメラから **顔（`VNDetectFaceLandmarksRequest`）および全身・後ろ姿（`VNDetectHumanRectanglesRequest`）** を検出し、画面中央・適正距離（`VL53L0X` 併用・鮮度/健全性 fail-closed ガード付き）を保って追従＋瞬きアニメーション。API コスト ¥0、見失い時は最大 3.5 秒ゆっくり旋回探索します（サーマル状態に応じて 15→10→4→2fps へ自動制御）。
   - **ジャイロ 180° ターン**: `CoreMotion` の Yaw 角を積分・目標角との差分で P 制御し、どの床材でもピタッと 90° / 180° 旋回を実現。
2. **会話・自律制御（`CONVERSATION` ＋ 追従同時稼働）：Gemini Live API**
   - `AVAudioEngine`（`.voiceChat` ハードウェアエコーキャンセル有効）により 16kHz PCM マイク入力と 24kHz PCM スピーカー出力をリアルタイム双方向ストリーミング。
   - **オンデバイス・ウェイクワード待機（API コスト ¥0）**:
     - `WakeWordPlugin.swift` が Apple Speech（`SFSpeechRecognizer` + `requiresOnDeviceRecognition = true`）を用いて完全オンデバイスで待機し、待機中のクラウド API 課金を発生させない（約 50 秒周期で認識タスクを自動ローテーション）。
     - キャラクターごとのウェイクワード（`みみちゃん` / `ここね` / `ラブさん` / `カオモジ` とかな・表記ゆれを `WakeWordMatcher` で正規化）を検出すると即座に認識と `AVAudioSession` を停止してマイクを排他解放し、Gemini Live セッションを自動起動して後続発話文も引き継ぐ。
     - Live 切断・無音アイドル自動切断後、および熱制限解除時は自動でウェイクワード待機へ復帰する（設定画面から ON/OFF 切替可能）。
   - **デュアルカメラ同時利用（`AVCaptureMultiCamSession`）**:
     - iPhone 12 Pro（A14 Bionic）は前面 12MP TrueDepth ＋ 背面 12MP Ultra Wide (0.5x) の同時キャプチャにハードウェア対応。
     - `DualCameraVisionPlugin.swift` により、`[FRONT | REAR]` の横並び合成 JPEG（または前面のみ / 背面超広角のみ）を 1fps で Gemini Live API へ送信しつつ、同時に前面フレームで Apple Vision 顔・全身検出を実行可能。
     - 長時間連続稼働で発熱が気になる場合は、アプリ設定から「省電力シングル切替モード」に切り替え可能。
   - **モデル・セッション管理・長期記憶**:
     - 現行世代の **`gemini-4-live`**（WebSocket `BidiGenerateContent`・高速デフォルトモードで `gemini-3.8-live` 比 3 倍超の初回音声高速化、`speechConfig.languageCode = "ja-JP"` ＆ `input/outputAudioTranscription.languageCodes = ["ja-JP"]` 日本語固定）を採用。思考制御付きモードを使う場合でも `thinkingConfig.thinkingLevel` のみを使用し、レガシーモデル（`gemini-2.0-*` / `gemini-2.5-*` / `gemini-3.8-live`）や `thinkingBudget`、非推奨パラメータは使用しない。
     - `contextWindowCompression`（スライディングウィンドウ圧縮）および `sessionResumption`（`GoAway` 受信時のシームレス再接続）に対応。
     - 会話中の重要な好み・家族情報・直近会話のあらすじを端末内の `FlutterSecureStorage`（iOS Keychain）へ暗号化永続化し、次回セッションの `systemInstruction` 末尾へ自動注入します。
     - 非同期ツール実行（`behavior: "NON_BLOCKING"`）と割り込み信号（`interrupted: true` 時の再生キュー即クリア）に対応し、セキュアなトークン運用（API Key 直指定または Ephemeral Token `BidiGenerateContentConstrained`）の両方をサポートする。
   - **背面 LiDAR / ARKit 空間マップ探索（`ArkitSpatialPlugin.swift`）**: `AVCaptureMultiCamSession` とはハードウェア排他切替で `ARSession` を起動し、iPhone 12 Pro の `ARMeshAnchor`（LiDAR メッシュ、`didRemove` での動的セル解放対応・未使用の `sceneDepth` は無効化して発熱抑制）から 2D 占有格子マップ（`80×80` / 0.10m/cell）を構築（未取得セルは平面＋特徴点で補完）。8近傍 A* 経路計画（障害物膨張・見通し平滑化）と背面優先 2WD P 制御追従（タイムアウト・スタック検知付き）、RoBart 流 AnnotatingCamera 番号ピン重畳映像による指示移動・ホーム原点帰還・マップリセットに対応する。通常移動時も背面 3 ゾーン LiDAR（左/中/右）でリアクティブ回避操舵を行う。
   - **iPhone 12 Pro 拡張機能（CoreHaptics・サーマル自動適応・TrueDepth／2x 望遠・可視化モニター）**:
     - `CoreHapticsPlugin.swift` により、キャラクターごとのなでなで波形・笑顔チャイム・ダンス・おひるね心拍・緊急停止振動を再生。未接続時のなでなで自動 Live 起動（無会話 60 秒で自動切断）にも対応する。
     - `ThermalMonitorPlugin.swift` + `ThermalPolicy` が `ProcessInfo.thermalState` を監視し、Vision FPS・ARKit 送信周期・Live 解像度/品質を段階制御、`critical` 時は SLAM 停止＋単眼退避（冷却後自動復帰）を行う。
     - 前面 `VNDetectFaceLandmarksRequest` による笑顔／アイコンタクト反応＋単眼時 TrueDepth 距離融合、`inspect_detail` による背面 2x 光学望遠スポット撮影、およびオンデマンドの `VisionMonitorScreen`（検出枠・深度ヒートマップ・拡大 SLAM マップ可視化）を備える。
   - **Function Calling ツール（15種＋順次アクションキュー）**:
     - `move_robot(direction, duration_ms, distance_cm, stop_at_obstacle_cm, speed)`（背面 3 ゾーン LiDAR 距離返却＋6-DoF 距離到達検知）
     - `turn_angle(degrees)`（`CoreMotion` で正確旋回）
     - `run_action_sequence(steps)`（複数ステップを順番通りに FIFO キュー実行）
     - `set_follow_mode(mode)`（`off` / `face` / `person` — 会話と独立して追従切替）
     - `save_memory(category, content)` / `forget_memory(query)`（端末内長期記憶の保存・削除＋バナー通知）
     - `switch_camera_view(mode)`（`front` / `rear` / `dual_composite` 切替）
     - `set_expression(mood)`（`neutral`, `happy`, `curious`, `listening`, `speaking`, `surprised`, `sleepy`）
     - `do_happy_dance()` / `stop_robot()`
     - `start_spatial_exploration(auto_turn_180)` / `stop_spatial_exploration(auto_turn_back)` / `navigate_to_waypoint(waypoint_id, x_m, z_m)` / `return_home()`
     - `inspect_detail(auto_turn_180)`（背面 2x 光学望遠スポット撮影）

---

## 5. 3D プリント筐体設計方針（Bambu Lab P2S）

- **外形サイズ**: **直径 188 mm の丸型バンパー筐体**、全高 **約 155 mm**（設計値 `154.8 mm`）、総重量目安 **約 950〜1,000 g**。
- **造形性**: 220mm 角以下の円盤構成とし、Bambu Lab P2S のビルドプレート（256×256mm）で分割なし 1 発印刷可能。推奨素材：**PETG**（または耐衝撃性 PLA / ASA）。
- **2層構造**:
  1. **下部シャーシ（高さ 58mm）**: モバイルバッテリー（底面中央に落とし込み＝低重心化）、左右 TT モーターマウント（タイヤ側 M3 ボルト頭 `1.2mm` 座ぐり逃げ付き）、後部ボールキャスター台座、前部 3mm 浮かせ転倒防止スキッド、水平前後 `VL53L0X` 落とし込み U ポケット＋下向き段差防止 `VL53L0X` ホルダ×2。
  2. **上部カバー兼 iPhone 12 Pro クレードル**:
     - iPhone 12 Pro（保護ガラス貼付実測 `147.0 × 72.4 × 8.3 mm` / 裸 `7.4 mm` 対応）が上から 1 秒で傷ゼロ着脱できる **ドロップイン式専用スロット（18° 上向き傾斜・厚み内寸 `9.4mm`・背面ソフト板バネ・左右エンドストッパー＋前面 L 字ガイド［全幅 `154.4mm`・高さ `26mm`］・任意後付け横向き印刷やわらかトップクリップ対応）**。
     - **背面 3 眼＋LiDAR バンプ完全露出**（狭幅 `52mm` センター支柱でカメラと干渉ゼロ）＆ **上辺サイドボタン／下辺音量・マナーボタン逃げ溝** 完備。
     - **L字 Lightning ケーブル逃げ溝** と充電口アクセス。
     - **将来拡張**: 上部カバーのみ差し替えることで、**LEGO 互換天板** や **顔上下チルト用サーボ機構** にアップデート可能。
