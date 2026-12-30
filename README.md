# TSGIS

Steam ゲーム情報収集機のバックエンド (Lambda + API Gateway + DynamoDB)。

公開フロントエンド: [https://semnil.com/game/](https://semnil.com/game/)

## リポジトリ構成

本リポジトリはバックエンド (Lambda 関数 + SAM テンプレート) のみを管理する。フロントエンド (HTML/JS) は別の非公開リポジトリで管理している。

- `lambda/` — Lambda 関数ソースと SAM テンプレート (`deploy-local.sh` はローカル deploy 用)
- `docs/` — 設計・移行ドキュメント
- `tests/` — `lambda/steamGame/metacritic.py` のテスト (`python -m unittest discover tests`)
- `buildspec.yml` — CodePipeline / CodeBuild 定義 (本番デプロイはここから `sam-output.yaml` を artifact 出力 → CloudFormation アクションで反映)

## 利用する外部サービス

- Steam Store Search API  
  `https://store.steampowered.com/api/storesearch/` (認証不要)
- Steam のストアの appdetails  
  `https://store.steampowered.com/api/appdetails` (認証不要。通常の価格・英語の名前・発売年を読む)
- AWS API Gateway — Lambda Proxy
- AWS Lambda
  - [steamGame](lambda/steamGame)
  - [historySteamGame](lambda/historySteamGame)

## 移行メモ

Steam の商品検索には Steam Store Search API を使う。Google Custom Search JSON API からの移行設計と実装の差分は [docs/migration-from-google-custom-search.md](docs/migration-from-google-custom-search.md) を参照。
