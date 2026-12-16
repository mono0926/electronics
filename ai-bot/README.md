# AI Bot (iPhone 12 Pro × ESP32 2WD 自律 AI ペットロボット) 🤖🐱🎀✨

## 🎬 製品紹介プロモーション動画 (Product Showcase)

![AI Bot 製品紹介プロモーション動画](images/ai_bot_promo.gif)

> 🐱 **なでなで＆ハッピーダンス → 🎭 キャラクター切替 → 🔄 180° ジャイロ旋回 → 🛡️ ToF 障害物手前ストップ**  
> 🔊 [**▶ フル版 720p MP4（BGM・効果音付き / 25秒）を見る**](images/ai_bot_promo.mp4)  
> _※AI 生成による製品紹介プロモーションイメージです_

**iPhone 12 Pro** を「頭脳・目・耳・口・顔（Super Retina XDR OLED）」としてそのまま搭載し、足回りだけを安価な **ESP32 ＋ 2WD 差動駆動シャーシ** で作る、子どもが安全に楽しく遊べる小型自律 AI ペットロボットです。iPhone 12 Pro の **LiDAR 深度・A14 Bionic（最大 15fps サーマル適応 Vision）・背面 3 眼（超広角 0.5x / 2x 望遠）・CoreHaptics・オンデバイス音声ウェイクワード待機** をフル活用しつつ、普段の会話待ちや見守りは無料（¥0）で動きます。

## 🎨 完成イメージ・キャラクターバリエーション＆動作デモ

| ゆめかわ猫 *(既定)* | 可愛いお姉さん | 犬イラスト風 | カオモジ `(　´･‿･｀)` | 背面カメラ（リアアイ） |
| :---: | :---: | :---: | :---: | :---: |
| ![ゆめかわ猫モード](images/concept_kawaii_cat.jpg) | ![可愛いお姉さんモード](images/concept_kawaii_oneesan.jpg) | ![犬顔モード](images/concept_dog_face.jpg) | ![カオモジモード](images/concept_kaomoji_face.jpg) | ![背面構造ビュー](images/concept_rear_view.jpg) |

### 🎬 動作イメージ動画

| ゆめかわ猫（なでなで＆ダンス） | 可愛いお姉さん（なでなで＆ダンス） | スタンダードバージョン |
| :---: | :---: | :---: |
| ![ゆめかわ猫 GIF](images/concept_kawaii_cat_demo.gif) | ![可愛いお姉さん GIF](images/concept_kawaii_oneesan_demo.gif) | ![スタンダード GIF](images/concept_demo.gif) |
| [MP4（音声付き）](images/concept_kawaii_cat_demo.mp4) | [MP4（音声付き）](images/concept_kawaii_oneesan_demo.mp4) | [MP4（音声付き）](images/concept_demo.mp4) |

---

## 🧭 基本コンセプト：「画面＝前 / 背面＝高性能リアアイ」

```text
         [前方 (フロント＝顔)]
     iPhone 12 Pro 画面 + 前面 TrueDepth 12MP カメラ
     + 前方 ToF 距離センサー (VL53L0X)
   ┌─────────────────────────────────┐
   │  ＼  15〜20° 上向き傾斜      ／  │
   │   (子供と目が合い、床も映る)     │
   └─────────────────────────────────┘
         [後方 (リア＝高性能アイ)]
     背面 12MP 広角 + 超広角 (0.5x) + 2x望遠 + LiDAR
     + 後方 ToF 距離センサー (VL53L0X)
```

1. **普段のふれあい・会話（画面＝前）**:
   - 画面いっぱいのキャラクターは 2.5D 多層パララックス・4段リップシンク・全 7 感情対応の Rive ベクターと高精細イラスト差分の **7 スタイル**（**ねこ Rive / ねこ イラスト**「みみちゃん」、**お姉さん Rive / お姉さん イラスト**「ここねお姉さん」、**犬 Rive / 犬 イラスト**「ラブさん」、**顔文字 Rive** `(　´･‿･｀)`）をワンタップ＆設定画面から比較・切替でき、60/120Hz スプリング補間（マイクロサッケード・高速立ち上がりリップシンク）でリアルタイムに口パク・視線追従・なでなでハート反応・おひるね表示を行います。
2. **探索・空間スキャン（背面＝高性能リアアイ）**:
   - 広い部屋の見渡しや ARKit SLAM を使った探索をしたい時だけ、内蔵ジャイロ（`CoreMotion`）制御で **クルッと 180° ターン** して背面 12MP 超広角カメラ（0.5x / 120°）を前に向けて走り、目的を達成したらまたクルッと振り返って報告します。
3. **15〜20° の両得傾斜角**:
   - iPhone 12 Pro を垂直から 15〜20° 画面側が上を向くように固定することで、前面は床から子どもを見上げやすく、背面超広角＋LiDAR は床のおもちゃや障害物を捉えやすくなります。

---

## 🔧 参考 OSS と本プロジェクトの改善点

| 参考リポジトリ | 素晴らしい点 | 本プロジェクトでの改善・アレンジ |
| :--- | :--- | :--- |
| **[ob-f/OpenBot](https://github.com/ob-f/OpenBot)**<br>(`body/compact`) | 約 $50 で作れる 3D プリント車体と ESP32 制御の完成度 | ・4WD（横滑りしやすい）→ **丸型 2WD 差動駆動**（その場 180° 旋回がスムーズ）<br>・`L298N`＋生18650 → 高効率 **`TB6612FNG`＋市販 5V モバイルバッテリー**<br>・`HC-SR04` 超音波 → 小型高精度な **前後 `VL53L0X` ToF**<br>・**ポリスイッチ・1000µF 電解・0.1µF ノイズ対策・ソフトスタート**を追加 |
| **[trzy/RoBart](https://github.com/trzy/RoBart)** | iPhone 単体＋ARKit SLAM＋LLM による自律行動設計 | ・大型ホバーボード → **直径 188mm・約 1kg 弱の子どもに安全な小型車体**<br>・常時クラウド課金 → **オンデバイス無料処理（Vision 顔追従 / ジャイロ旋回 / ARKit + LiDAR 2D SLAM ＆ A* 自律ナビ）× Gemini Live API** のハイブリッド構成<br>・RoBart 流 **AnnotatingCamera**（空間映像へ番号付き移動候補ピン重畳）＆ **ホーム自動帰還** をアプリ実装済み |
| **[GrinZero/super-looi](https://github.com/GrinZero/super-looi)** /<br>**[andrey-tut/LOOI-Robot](https://github.com/andrey-tut/LOOI-Robot)** | スマホを可愛いデスクトップ・コンパニオン化する表現力 | ・卓上キャタピラ → **φ65mm ラバータイヤ** でフローリングやラグの段差も走破可能 |

---

## 📐 全体スペック・予算目安

| 項目 | 仕様・目安 |
| :--- | :--- |
| **外形サイズ** | 直径 **188 mm**（丸型バンパー） × 全高 **約 166 mm**（設計値 `166.4 mm`） |
| **総重量目安** | **約 950 〜 1,000 g**（3D プリント約 `380g` ＋ iPhone 12 Pro `189g` ＋ モバイルバッテリー約 `200g` ＋ 足回り・電子部品約 `220g`） |
| **頭脳端末** | **iPhone 12 Pro（`146.7 × 71.5 × 7.4 mm / 189 g`・A14 Bionic / LiDAR / 2x望遠 / OLED / 6GB RAM）** |
| **マイコン / 駆動** | ESP32-DevKitC-32E ＋ TB6612FNG ＋ TT ギヤードモーター (1:120 推奨) × 2 |
| **電源** | 薄型 USB-C モバイルバッテリー（2ポート給電で iPhone 12 Pro 常時給電兼務。iPhone 内蔵電池単体運用も可） |
| **新規部品予算** | **必須一式新規購入 約 ¥13,533**（手持ちの抵抗・ボルト・ブレッドボード等流用時の実購入例 **約 ¥8,383**、詳細は [`hardware/bom.md`](hardware/bom.md)） |

---

## 📁 ディレクトリ構造

```text
ai-bot/
├── README.md                    ← このファイル
├── app/                         ← iPhone 12 Pro 用 Flutter (iOS) アプリ（2.5D 多層 Rive / イラスト 7 顔表現 + オンデバイスウェイクワード + CoreHaptics + サーマル制御 + ARKit LiDAR SLAM/A* + 2x望遠 + ビジョンモニター + Gemini Live API + BLE）
├── rive/                        ← Rive CLI (RML) 顔アニメーションソース (`cat_face`, `oneesan_face`, `dog_face`, `kaomoji_face`)
├── docs/
│   ├── getting_started_guide.md ← 部品調達〜完成までのステップバイステップガイド 👈 まずはこちら！
│   ├── breadboard_guide.md      ← ブレッドボード実体配線図＆段階別動作検証ガイド（Phase 1 詳細）
│   ├── architecture.md          ← システム全体・BLEプロトコル・Flutter/Gemini・筐体設計書
│   └── troubleshooting.md       ← トラブルシューティング集
├── hardware/
│   ├── bom.md                   ← 完全部品表（秋月電子・Amazon 購入リンク＆発注チェックリスト付き）
│   ├── parts_guide.md           ← 全パーツの役割・動作原理・定数選定理由の解説リファレンス
│   └── wiring.md                ← ESP32 ピンアサイン・電源スター配線・ユニバーサル基板配置・初回テスト手順
├── firmware/
│   └── ai_bot/
│       └── ai_bot.ino           ← ESP32 BLE + TB6612FNG + 水平前後・下向き段差用 VL53L0X × 4 ファームウェア
├── models/
│   ├── README.md                ← 採寸・STEP書き出し・Bambu Lab P2S 印刷ガイド（実スライス統計付き）
│   ├── ai_bot_chassis.py        ← build123d パラメトリック 3D モデル (iPhone 12 Pro 専用クレードル含む 4 パーツ生成)
│   ├── test_ai_bot_chassis.py   ← 自動幾何・干渉検証テスト (`unittest`)
│   ├── history.md               ← 3Dモデル設計変更履歴
│   └── *.step                   ← Bambu Studio / Fusion 直接読込用 STEP データ (4種)
└── images/                      ← 製品紹介プロモーション動画・完成イメージ画像・動作イメージ動画/GIF
```

---

## 📚 ドキュメント

- [**ビギナーズ・スタートガイド**](docs/getting_started_guide.md) 👈 **部品調達〜組み立て〜完成まで一気通貫！**
- [**ブレッドボード仮組み・動作検証ガイド**](docs/breadboard_guide.md) — 400穴×2連結 実体配線図・5V逆流防止・Step 0〜4 検証手順
- [**完全部品表 (BOM)**](hardware/bom.md) — 購入先リンク（秋月電子 / Amazon.co.jp）・発注チェックリスト・概算費用
- [**パーツ役割・動作原理ガイド**](hardware/parts_guide.md) — 全パーツ（電子部品・保護回路・メカ・3D筐体）の役割と動作原理
- [**配線図・ピンアサイン**](hardware/wiring.md) — ESP32 安全ピン選定・電源保護回路・ユニバーサル基板レイアウト・初回チェックリスト
- [**3D プリントモデル＆造形ガイド**](models/README.md) — Bambu Lab P2S 推奨設定＆`build123d` パラメトリックデータ（[`ai_bot_chassis.py`](models/ai_bot_chassis.py) / `.step`）
- [**トラブルシューティング**](docs/troubleshooting.md) — Brownout・BLE切断・ToF・発熱・Gemini Live API の解決策
- [**システム設計・アーキテクチャ**](docs/architecture.md) — BLE バイナリプロトコル・`AVCaptureMultiCamSession`・Gemini Live API 設計
- [**ESP32 ファームウェア (`ai_bot.ino`)**](firmware/ai_bot/ai_bot.ino) — BLE 制御・500ms ウォッチドッグ・150mm 衝突 & 90mm 段差ストップ・シリアルテスト対応
- [**iPhone 12 Pro 用 Flutter アプリ (`app/`)**](app/README.md) — 2.5D 多層 Rive / イラスト 7 顔表現・ウェイクワード待機・LiDAR SLAM・Gemini 3.8 Live・デモモード搭載

---

## 🗺 開発ロードマップ（[`docs/getting_started_guide.md`](docs/getting_started_guide.md) 準拠）

- [x] **Phase 0**: コンセプト確定・BOM・配線図・製作ガイド・3D パラメトリックモデル・ESP32 ファームウェア・Flutter (iOS) アプリ設計＆デモ検証完了
- [ ] **Phase 1**: Arduino IDE 書き込み ＆ ブレッドボード仮組み・段階別動作検証（タイヤを浮かせて安全確認）
- [ ] **Phase 2**: Bambu Lab P2S で 3D モデル印刷（実物採寸反映）・M3 インサート圧入・モーター雑音対策
- [ ] **Phase 3**: ユニバーサル基板の本配線・HIOKI テスター検証・車体組み込み
- [ ] **Phase 4**: iPhone 12 Pro 実機へ Flutter アプリ投入・BLE 接続＆走行・180° ジャイロ旋回キャリブレーション
- [ ] **Phase 5**: Gemini Live API ＆ オンデバイスウェイクワード待機設定・お披露目（将来拡張：LEGO 天板 / チルトサーボ / かくれんぼモード）
