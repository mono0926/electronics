# AI Bot Flutter App (iPhone 11) 📱🤖

**iPhone 11（無印）** を AI ペットロボットの「頭脳・顔・目・耳・口」にするための Flutter (iOS) アプリです。

## ✨ 主な機能

1. **選べる4種類の60fpsアニメーション顔＆なでなで・おひるね反応**
   - **ゆめかわ猫モード（既定 / 「みぃちゃん」）**：パステル背景・ぴょこぴょこ猫耳＆おリボン・ひげ・きらきら星入り瞳・**画面なでなででハート演出＆会話反応**・しばらく放置で `Zzz` おひるね（戻るとパッと笑顔で起きる）＋ **4歳児向けのやさしいひらがな会話ペルソナ（「〜にゃん♪」）**。
   - **可愛いお姉さんモード（「ここねお姉さん」）**：ふんわりハニーブラウンの髪とピンクのリボンヘアピン、艶やかな瞳でやさしく褒めながら寄り添ってくれるお姉さんキャラ（なでなでハート＆おひるね対応）。
   - **犬イラスト風モード**：優しいクリーム色の垂れ耳ワンちゃん（まばたき・口パク・顔追従目線）
   - **カオモジモード**：`(　´･‿･｀)` ベースのミニマル発光フェイス
2. **前面＋背面超広角カメラ同時利用（`AVCaptureMultiCamSession`）＆後ろ姿追従**
   - `ios/Runner/DualCameraVisionPlugin.swift` により、**前面 12MP カメラ（Apple Vision 顔検出 `VNDetectFaceRectanglesRequest` ＋ 全身/後ろ姿検出 `VNDetectHumanRectanglesRequest`）** と **背面 12MP 超広角 0.5x カメラ** を同時キャプチャし、`[FRONT | REAR]` の横並び合成映像を Gemini Live API へ送信可能。
   - **「後ろ追従」「顔追従」は音声会話（LIVE）と同時稼働**でき、人が見切れた際も最後に見た方向へ最大 3.5 秒ゆっくり旋回探索します。
   - 発熱を抑えたい場合は設定から **「省電力シングル切替」** へワンタップで変更できます。
3. **Gemini 3.8 Live API 双方向音声会話 ＋ 端末内長期メモリ ＋ 連続アクション制御**
   - `ios/Runner/LiveAudioPlugin.swift`（`AVAudioEngine` `.voiceChat`）でハードウェアエコーキャンセル付きの 16kHz マイク送信 / 24kHz 再生を実現。
   - 会話中の大事な情報（名前・好み・約束など）や直近会話のあらすじを端末 Keychain（`flutter_secure_storage`）へ暗号化保存し、次回セッション起動時に自動注入（設定画面から一覧・個別削除・全消去可）。`contextWindowCompression` と `sessionResumption`（`GoAway` 時自動引き継ぎ）にも対応しています。
   - 会話しながら AI が `move_robot`（時間・`distance_cm` 距離指定・障害物手前停止対応） / `turn_angle` / `run_action_sequence`（複数ステップ順次キュー実行） / `set_follow_mode` / `save_memory` / `forget_memory` / `switch_camera_view` / `set_expression` / `do_happy_dance` / `stop_robot` の 10 ツールを自律実行します。
4. **ESP32 BLE 制御 ＋ パーツ不要のデモモード**
   - 部品到着前でも「デモモード ON」のまま顔アニメーション・ジャイロ・カメラ・Gemini Live API 会話テストが可能。
   - 画面向きは物理クレードルに合わせて **`landscapeRight` 固定（画面側から見て左＝ノッチ、右＝L字Lightning）** になっています。

---

## 🚀 セットアップ ＆ iPhone 11 へのビルド手順

1. **依存パッケージ取得**
   ```bash
   cd ai-bot/app
   flutter pub get
   ```
2. **Xcode で署名（Signing）を設定（初回のみ）**
   - `open ios/Runner.xcworkspace` を開き、左ツリー `Runner` → `Signing & Capabilities` → `Team` にご自身の Apple ID / Developer Team を選択してください（※本リポジトリでは個人情報保護のため `DEVELOPMENT_TEAM` を未設定にしています）。
3. **iPhone 11 実機を接続して実行**
   ```bash
   flutter run
   ```
4. **アプリ内設定**
   - 画面右下の歯車アイコン（設定）から **Gemini API Key**（または Ephemeral Token）を入力して「保存」。
   - ESP32 の組み立てが完了したら「デモモード」を OFF にし、「スキャン」→ **`AI-Bot-ESP32`** へ接続します。
