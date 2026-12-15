# 双眼の気象予測「アイ」 — 湿度推定システム・灌水装置2026

茨城県立IT未来高等学校 チーム「そうだ、空を見よう」
第4回「全国情報教育コンテスト（全情コン）」応募作品ソースコード一式

## 概要
学校の菊栽培において、土壌水分センサーの点観測に頼らず、**空（185°全天魚眼）＋菊の株元（Tapo C460 KIT）**の2カメラ画像から1時間後の湿度・降雨確率を予測し、朝夕の定時給水枠と**統一4重安全設計**を組み合わせて「給水直後の急な雨による根腐れ・過湿」を防ぐ自動灌水システムです。

- **前段の画像特徴抽出**：Python / PyTorch（`ResNet18`・512次元を4統計量×直近4時間＝16特徴／カメラへ圧縮、PCA不使用でデータリークなし）
- **AI学習・推論エンジン本体・気象庁データ連携・安全契約・通信制御**：**外部Gemなし・Ruby 3.x 標準ライブラリのみ**で自作（`mlp.rb` 89行・1モデル約35KB、PyTorch float64 と順伝播出力最大絶対誤差 `7.11e-15` で一致検証済み）

## ファイル構成

### AIモデル・特徴抽出・データ連携（校内 NVIDIA DGX Spark）
- `extract_dual_features.py`：空・株元画像から ResNet18 により32特徴量（空16＋株元16）を抽出する前段処理
- `mlp.rb`：外部Gemゼロ・Ruby標準ライブラリのみ89行のニューラルネットワーク（`32 → 32 ReLU → 1 Sigmoid`、順伝播・誤差逆伝播・SGD）
- `sky_head.rb`：Ruby自作の時系列推論エンジン（MLP + GRU 比較実装）
- `data.rb`：CSV入力検査、特徴量標準化、モデル保存・読込、評価指標（MAE/RMSE/MSE）
- `trainer.rb` / `train.rb`：学習ループ（検証MAE最小モデル保存・Early Stopping）と学習CLI
- `predict.rb`：推論CLI（32特徴の双眼入力に加え、株元欠損時は学習時平均値で16特徴を自動補完して推論継続可能）
- `jma_amedas.rb` / `compare_jma.rb`：気象庁アメダスJSON（茨城県笠間市・地点 `40191`）から最新の気温・湿度を取得・比較するCLI

### 中継・安全契約・ハードウェア制御（Raspberry Pi 4B / Pi Zero W・2 W）
- `relay_to_zero.rb`：Raspberry Pi 4B 上の中継ゲートウェイ（Tailscale VPN → ローカルLAN の Pi Zero へ転送）
- `submission/contract.rb`：安全契約エンジン（第1層：観測300秒鮮度、第2層：降雨確率50%以上・予測湿度85%以上で `hold`）
- `submission/send_decision.rb`：判定JSON送信クライアント（認証トークン付き HTTP POST）
- `submission/pump_receiver.rb`：Pi Zero 側受信・検証サーバー（第3層：有効期限60秒・重複 `request_id` は `HTTP 409` 遮断・30分クールダウン・台帳 JSONL `0600` 記録）
- `submission/pump_controller.rb`：Pi Zero 側 GPIO 制御（第4層：BCM 17 / MOSFET 5V駆動、`DRY_RUN` モード、例外時も `ensure` で確実OFF）
- `submission/demo.rb` / `submission/demo_from_images.rb`：推論〜安全契約の一括検証スクリプト
- `submission/HARDWARE_HANDOFF.md`：ハードウェア接続・安全契約仕様書

### テスト・学習済みモデル・データ・動作デモ動画
- `demo_video.mp4`：実機動作デモ動画（39秒・2画面構成：晴れ写真→`HTTP 200`実機給水ON、同一ID再送→`HTTP 409`二重給水遮断、雨写真→`hold`給水停止）
- `test_humidity_nn.rb` / `submission/test_contract.rb`：自動テスト（計12件・85検証項目・0失敗）
- `models/humidity_mlp.json` / `models/rain_mlp.json`：学習済み1時間後湿度・降雨確率モデル（各約35KB）
- `models/metrics.json` / `models/rain_metrics.json`：日付単位分割による評価結果
- `data/sky_compact_features.csv` / `data/sky_rain_features.csv`：1時間単位・50日分（Train 40日 896件 / Val 3日 61件 / Test 7日 161件＝計1,118系列）の双眼32特徴データ

## 動作確認方法（Ruby 3.x / 標準ライブラリのみ）

```bash
# 1. 自動テスト（計12件・85検証項目）
ruby test_humidity_nn.rb --seed 42
ruby submission/test_contract.rb --seed 42

# 2. 推論＋安全契約の一括検証（未作成の出力フォルダ名を指定）
ruby submission/demo.rb demo_output

# 3. 学習済みモデルによる推論CLI
ruby predict.rb models/humidity_mlp.json data/sky_compact_features.csv

# 4. 気象庁アメダス（笠間 40191）最新実測値との比較（要インターネット接続）
ruby compare_jma.rb
```

## ライセンス・出典
- 独自実装コード（Ruby / Python スクリプト）：チーム「そうだ、空を見よう」自作
- 前段特徴抽出：`PyTorch` / `torchvision`（BSD-3-Clause License）
- 実行環境：Ruby（Ruby License）
- 気象データ：気象庁防災情報（アメダス 笠間 40191、公共データ利用規約 第1.0版 準拠・出典および加工利用明記）
