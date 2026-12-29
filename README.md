# Project Lumen

Minecraft Java Edition 向けの軽量・リアル志向シェーダーパックです。  
GTX 1050 クラスの GPU を想定し、帯域・フェッチ数・分岐を徹底的に削りながら、大気散乱・3D 色付き設置光源・LabPBR 1.3・SSR・Distant Horizons 連携などを備えています。

## 対応環境

- Minecraft Java Edition（MC 26.x / Iris 1.12.x + Sodium で動作確認）
- Optional: [Distant Horizons](https://modrinth.com/mod/distanthorizons)（`dhShadow.enabled = false` / スクリーンスペース遠景影）
- Optional: LabPBR 1.3 対応リソースパック（未導入時はバニラ向け Auto-PBR で動作）

## 主な特徴

- **ライティング・影**
  - 歪み補正付きシャドウマップ（1024〜3072 / 距離 64m〜192m）＋ IGN 回転 PCF（2 / 4 タップ）
  - 64×32×64（1.0 MB・shared メモリ最適化）3D ボクセルによる色付き設置ブロック光源伝播
  - 両手対応の手持ち動的ポイントライト＋単一 4 ステップ射影コンタクトシャドウ
  - エンティティ影・ブロックエンティティ影の個別切替
- **空・大気・ディメンション**
  - 解析的 Rayleigh + Mie 大気散乱、天候連動の多層 2D 雲、環付き惑星（Overworld / End）
  - 距離＋高度フォグ、ネザー/エンド専用最適化（`shadowDistanceRenderMul = 0.35`）
- **マテリアル・水・反射**
  - LabPBR 1.3（法線・スペキュラ・AO・金属 F0・発光）＋ バニラ Auto-PBR
  - 水面波・Beer-Lambert 吸収・泡・ガラス反射・固体 PBR ブロック SSR（個別 ON/OFF 可）
  - 雨天の濡れ暗色化・水たまり反射・雨粒の波紋
- **ポストプロセス**
  - 逆深度曲率 AO（4-tap）、半解像度 Kawase ブルーム、自動露出、AgX / ACES トーンマッピング、FXAA

## インストール

1. [Releases](https://github.com/daba2iki/Project-Lumen/releases) から `Project-Lumen-v1.0.0.zip` をダウンロードします。
2. `.minecraft/shaderpacks/` フォルダに **zip のまま** 配置します。
3. Minecraft のビデオ設定 → シェーダーパックから `Project-Lumen-v1.0.0.zip` を選択します。

## 画質プリセット

| 設定項目 | `Potato` / 超軽量 | `Low` / 軽量 | `Medium` / 標準 | `High` / 高画質（既定） | `Ultra` / 最高画質 |
|---|---:|---:|---:|---:|---:|
| シャドウ解像度 | 1024 | 1024 | 1536 | 2048 | 3072 |
| シャドウ距離 | 64m | 96m | 96m | 128m | 192m |
| シャドウ PCF | 2タップ | 2タップ | 2タップ | 4タップ | 4タップ |
| エンティティ影 | OFF | OFF | ON | ON | ON |
| ブロックエンティティ影 | OFF | OFF | OFF | ON | ON |
| 色付き設置ブロック光源 | OFF | OFF | ON | ON | ON |
| 手持ちライト接触影 | OFF | OFF | ON | ON | ON |
| PBR シェーディング | OFF | ON | ON | ON | ON |
| PBR ブロック SSR | OFF | OFF | OFF | ON | ON |
| 雨天水たまり | OFF | OFF | ON | ON | ON |
| AO / 雲 / ブルーム / FXAA | OFF | ON | ON | ON | ON |

## 構成

```text
└── shaders/          # シェーダーパック本体
```
