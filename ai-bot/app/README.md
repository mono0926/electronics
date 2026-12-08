# AI Bot Flutter App (iPhone 11) 📱🤖

**iPhone 11（無印）** を AI ペットロボットの「頭脳・顔・目・耳・口」にするための Flutter (iOS) アプリです。

## ✨ 主な機能

1. **選べる2種類の60fpsアニメーション顔**
   - **犬イラスト風モード**：優しいクリーム色の垂れ耳ワンちゃん（まばたき・口パク・顔追従目線）
   - **カオモジモード**：`(　´･‿･｀)` ベースのミニマル発光フェイス
2. **前面＋背面超広角カメラ同時利用（`AVCaptureMultiCamSession`）**
   - `ios/Runner/DualCameraVisionPlugin.swift` により、**前面 12MP カメラ（Apple Vision 顔追従）** と **背面 12MP 超広角 0.5x カメラ** を同時キャプチャし、`[FRONT | REAR]` の横並び合成映像を Gemini Live API へ送信可能。
   - 発熱を抑えたい場合は設定から **「省電力シングル切替」** へワンタップで変更できます。
3. **Gemini 3.8 Live API 双方向音声会話 ＋ Function Calling**
   - `ios/Runner/LiveAudioPlugin.swift`（`AVAudioEngine` `.voiceChat`）でハードウェアエコーキャンセル付きの 16kHz マイク送信 / 24kHz 再生を実現。
   - 会話しながら AI が `move_robot` / `turn_angle` / `switch_camera_view` / `set_expression` / `do_happy_dance` / `stop_robot` を自律実行します。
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
