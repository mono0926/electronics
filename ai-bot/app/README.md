# AI Bot Flutter App (iPhone 12 Pro) 📱🤖

**iPhone 12 Pro** を AI ペットロボットの「頭脳・顔・目・耳・口・空間センサー」にするための Flutter (iOS) アプリです。

## ✨ 主な機能

1. **2.5D 多層 Rive ベクター × 統一トーンイラストの選べる 7 スタイル＆60/120Hz スプリング連動**
   - **`ねこ (Rive)`（既定 / 「みみちゃん」）** ＆ **`ねこ (イラスト)`**：クリップ済みギャラクシー虹彩＋逆視差キャッチライト・2.5D 多層パララックス・4段 `BlendState1D` 口パク・しっぽ揺れ・なでなでハートを備えた Rive リグと、2.5D 透視チルト連動 4 枚表情差分イラストを比較できます（声: **`Leda`** / 甘えん坊な子猫口調 `〜にゃん`）。
   - **`お姉さん (Rive)`** ＆ **`お姉さん (イラスト)`（「ここねお姉さん」）**：揺れるサイドロック・リボン・ローズアンバー宝石瞳・4段リップシンクを備えた新規 Rive リグ（`oneesan_face.riv`）とアニメ調 4 表情差分イラストの双方で、優しく滑らかなおしゃべり＆おひるね表現に対応（声: **`Achernar`** / 柔らかく優しいお姉さん口調）。
   - **`犬 (Rive)`** ＆ **`犬 (イラスト)`（「ラブさん」）**：まろ眉・垂れ耳・赤首輪＆鈴・しっぽ振りを備えた Rive リグと、絵本調アニメで統一刷新した 4 表情差分イラストを比較可能（声: **`Puck`** / 明るく元気な子犬口調 `〜だワン！`）。
   - **`顔文字 (Rive)`（「カオモジボット」）**：OLED 真黒背景に感情連動ホログラフィックオーラ＋音声反応左右 EQ バー＋遠近ブラケット 2.5D 追従を備えた `(　´･‿･｀)` フェイス（声: **`Zephyr`** / 透明感のあるゆるふわロボ口調）。
   - **60/120Hz ライブモーション＆全 7 感情エフェクト**：`RiveFaceView` のスプリング視線・自律マイクロサッケード・高速立ち上がりリップシンク、`IllustratedFaceView` の 2.5D 透視チルト・前景ボケ・全 7 感情ベクター演出（`happy` / `curious` / `listening` / `speaking` / `surprised` / `sleepy` / `neutral`）を共通搭載。
   - **キャラ別音声＆口調の自動最適化**：`GeminiLiveProtocol` がキャラ別の Prebuilt Voice（`speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName`）と話し方ルールを設定し、Live 会話中に別キャラクターへ切り替えた場合は自動でセッションを再接続して即座に声・口調を切り替えます（`ねこ Rive <-> イラスト` や `お姉さん Rive <-> イラスト` など同一キャラ内の見た目切替では途切れません）。
   - **全 Rive 共通 7 感情 × ViewModel 仕様 (`BotFace`)**：`gazeX (-1..1)` / `gazeY (-1..1)` / `mouthOpen (0..100)` / `mood (0..6)` / `isPetted (bool)` を全 4 リグで統一。
   - **音声 RMS リアルタイム口パク**：`ios/Runner/LiveAudioPlugin.swift` が `AVAudioPlayerNode` 出力の RMS 音量を `ai_bot/audio_output_level`（30Hz）で通知し、発話音量に応じて全キャラの口が自然に連動します。
   - **Rive プロジェクトの手元プレビュー**：`rive ai-bot/rive/<cat_face|oneesan_face|dog_face|kaomoji_face>`（編集は `scene.rml` を直接編集し、`rive . --verify` で検証可能）。
2. **前面＋背面超広角カメラ同時利用（`AVCaptureMultiCamSession`）＆後ろ姿追従 ＆ 笑顔／2x望遠／ビジョンモニター**
   - `ios/Runner/DualCameraVisionPlugin.swift` により、**前面 12MP カメラ（`VNDetectFaceLandmarksRequest` 笑顔・アイコンタクト検知 ＋ 全身/後ろ姿検出）** と **背面 12MP 超広角 0.5x カメラ ＋ LiDAR 深度（3 ゾーン）** を同時キャプチャし、`[FRONT | REAR]` の横並び合成映像を Gemini Live API へ送信可能。
   - **前面単眼時は TrueDepth 赤外線深度** も安全融合し、**`inspect_detail`（背面 2x 光学望遠スポット撮影）** で遠くの絵本や文字を高精細に確認できます。
   - 操作パネルの **「ビジョンモニター」（[VisionMonitorScreen](lib/ui/screens/vision_monitor_screen.dart)）** を開くと、カメラ映像・Vision 検出枠・LiDAR 深度ヒートマップ・拡大 SLAM マップをリアルタイムに確認できます（閉じている間は負荷ゼロ）。
3. **CoreHaptics 触覚フィードバック ＆ サーマル自動適応制御**
   - `ios/Runner/CoreHapticsPlugin.swift` が「なでなで（ゴロゴロ / 尻尾 / やさしい鼓動 / シンセ）」「緊急停止（ブルッ）」「ダンス」「おひるね心拍」「笑顔反応」を連続波形で再生し、なでるだけで Live 自動起動（無会話 60 秒で自動省エネ切断）にも対応しています。
   - `ios/Runner/ThermalMonitorPlugin.swift` + [ThermalPolicy](lib/domain/thermal_policy.dart) により、3D プリント筐体内の発熱（`serious` / `critical`）に応じて Vision FPS・SLAM 更新頻度・映像品質を自動スロットルし、`critical` 時はキャラクターらしい休憩セリフとともに単眼省電力へ退避・冷却後自動復帰します。
4. **Gemini 4 Live API 双方向音声会話 ＋ オンデバイス・ウェイクワード待機 ＋ 長期メモリ**
   - **`WakeWordPlugin.swift`（API コスト ¥0 待機）**: Apple Speech（`SFSpeechRecognizer` + `requiresOnDeviceRecognition = true`）でキャラクター名（「みみちゃん」「ここね」「ラブさん」「カオモジ」）を完全オンデバイスで聞き取り、呼びかけだけでマイクを排他解放して Gemini Live を自動起動・後続発話文も引き継ぎます（無会話アイドル切断後は自動で待機へ復帰）。
   - `ios/Runner/LiveAudioPlugin.swift`（`AVAudioEngine` `.voiceChat`）でハードウェアエコーキャンセル付きの 16kHz マイク送信 / 24kHz 再生を実現。
   - 会話中の大事な情報（名前・好み・約束など）や直近会話のあらすじを端末 Keychain（`flutter_secure_storage`）へ暗号化保存し、次回セッション起動時に自動注入（設定画面から一覧・個別削除・全消去、および保存/忘却時のバナー通知に対応）。`contextWindowCompression` と `sessionResumption`（`GoAway` 時自動引き継ぎ）も備えています。
   - 会話しながら AI が基本動作・追従・長期記憶・カメラ・ARKit 空間ナビ・スポット記憶・永続マップ保存（`save_world_map`）・家族顔登録（`enroll_family_face`）・表現モーション・効果音・遊び・かくれんぼ 2.0・**動的アクション合成（`compose_custom_behavior` / `perform_learned_skill`）**・**思い出日記生成（`generate_daily_diary`）**・**未対応アクション自己進化起票（`report_capability_gap`）** など計 **31 ツール** を自律実行し、**Proactive Video**（`VisualChangeGate` で変化時のみ高頻度送信）で笑顔・手振り・近づきにも自発的に声をかけます。
   - **3ゾーン LiDAR リアクティブ回避 ＆ 滑らか閉ループ運動制御**: 通常移動時も背面 LiDAR（左・中央・右の3ゾーン）の近接障害物を検知すると、より広い方向へ滑らかに操舵バイアスを掛けながら走行します。さらに `SmoothVelocityRamper`（スルーレート加減速）＋ `PathPlanner.computePurePursuitCommand`（Pure Pursuit 曲線追従）によりコマ送り感のない滑らかな移動を実現します。
5. **RoBart 流 ARKit + LiDAR 意味理解＆永続マップ ＆ オンデバイス知覚（音・姿勢・顔識別）＆ 3 層脳**
   - `ios/Runner/ArkitSpatialPlugin.swift` により、`AVCaptureMultiCamSession` とハードウェア排他切替で `ARSession` を起動し、iPhone 12 Pro の **`.meshWithClassification`（床・壁・テーブル・椅子/ソファ・ドア分類）** と **`ARWorldMap` 永続保存＆自動再ローカライズ** に対応します（`SpatialMapOverlay` で家具種別を色分け表示）。
   - **オンデバイス環境音認識（`SoundAnalysis` / `SNClassifySoundRequest`）＆ 体調・環境連動**: 既存のマイクタップに相乗りして `AVAudioSession` 競合ゼロで拍手・笑い声・泣き声・くしゃみ・音楽・チャイムを ¥0 検知。さらに `UIDevice.batteryState` による充電（「ごはんありがとう！」）とカメラ照度による暗所ナイトモードへ自動連動します。
   - **全身姿勢推定（`VNDetectHumanBodyPoseRequest`）＆ オンデバイス家族顔登録・識別（`VNGenerateImageFeaturePrintRequest`）**: バンザイ・しゃがみ・挙手に反応し、設定画面または音声で登録した家族の顔を外部モデル不要・オフラインで識別して名前呼び＆かくれんぼ本人確認へ活かします。
   - **3 層脳アーキテクチャ ＋ 動的アクション合成＆特技学習 ＋ GitHub 自己進化起票**:
     - 第 1 層（脊髄 / Swift オンデバイス）：視線・環境音・姿勢・手振り・抱っこ即時反射
     - 第 2 層（会話脳 / `gemini-4-live`）：ハードウェア能力マニフェストを踏まえて、未対応アクション要求にも **`compose_custom_behavior`**（任意曲線・旋回・表情・触覚・24kHz カスタム音階作曲）でアドリブ実演＆ **`LearnedSkill`** として記憶・再利用
     - 第 3 層（熟考脳 / `gemini-4-hydrogen`）：会話ログ・遊び・絆を裏で整理し、構造化記憶と **「今日の思い出日記」** を生成（オフライン時はローカルフォールバック）
     - **自己進化フィードバック**: 設定画面で GitHub Personal Access Token（Keychain 暗号化保存）と対象リポジトリを設定しておくと、専用化すべき未対応アクション要求を PII 自動サニタイズの上で GitHub Issue へ自動起票できます（未設定時はローカルキューへ蓄積し後からワンタップ起票可能）。
   - **自律ライフ・12種表現モーション・5大遊び ＆ かくれんぼ 2.0**: `AutonomousLifePlanner`・IMU 持ち上げ/揺らし検知・じゃんけん・だるまさんがころんだ・見せて！クイズ・ダンスパーティー・ターゲット識別＆複数人かくれんぼ 2.0・呼吸オーラ UI・絆レベルを備えています。
6. **ESP32 BLE 制御 ＋ パーツ不要のデモモード**
   - 部品到着前でも「デモモード ON」のまま顔アニメーション・ジャイロ・カメラ・Gemini Live API 会話テストが可能。
   - 画面向きは物理クレードルに合わせて **`landscapeRight` 固定（画面側から見て左＝ノッチ、右＝L字Lightning）** になっています。

---

## 🚀 セットアップ ＆ iPhone 12 Pro へのビルド手順

1. **依存パッケージ取得**
   ```bash
   cd ai-bot/app
   flutter pub get
   ```
2. **Xcode で署名（Signing）を設定（初回のみ）**
   - `open ios/Runner.xcworkspace` を開き、左ツリー `Runner` → `Signing & Capabilities` → `Team` にご自身の Apple ID / Developer Team を選択してください（※本リポジトリでは個人情報保護のため `DEVELOPMENT_TEAM` を未設定にしています）。
3. **iPhone 12 Pro 実機を接続して実行**
   ```bash
   flutter run
   ```
4. **アプリ内設定**
   - 画面右下の歯車アイコン（設定）から **Gemini API Key**（または Ephemeral Token）を入力して「保存」。
   - ESP32 の組み立てが完了したら「デモモード」を OFF にし、「スキャン」→ **`AI-Bot-ESP32`** へ接続します。
