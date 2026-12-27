# Google Custom Search JSON API から Steam Store Search API への移行

> **ステータス:** 移行済み。この文書は移行のときの設計と差分の記録で、今の構成は `lambda/` のコードと `AGENTS.md` にある。

## 目的

`steamGame` Lambda 関数が Steam 商品ページの URL を特定するために利用していた Google Custom Search JSON API を、Steam 公式の Store Search API に置き換える。

## Steam Store Search API の設計

### エンドポイント

```
GET https://store.steampowered.com/api/storesearch/?term={QUERY}&l=japanese&cc=jp
```

- 認証不要 (API キー不要)
- JSON レスポンス
- 英語タイトル・日本語タイトルのどちらでも検索可能

### レスポンス例

```json
{
  "total": 10,
  "items": [
    {
      "type": "app",
      "name": "Portal 2",
      "id": 620,
      "price": { "currency": "JPY", "initial": 120000, "final": 120000 },
      "metascore": "95",
      "platforms": { "windows": true, "mac": false, "linux": true }
    }
  ]
}
```

タイトルで検索した場合、`info_json.sh` は先頭の検索結果からアプリの ID (`items[0].id`) を取り出し、商品ページの URL `https://store.steampowered.com/app/${id}/` を組み立てる。検索結果が空の場合は `No steam app matched the query.` を返す。

入力がアプリの ID または Steam の商品ページの URL なら、タイトル検索を省く。

### データフロー比較

#### 変更前

```mermaid
flowchart LR
  U[ユーザー入力 title] --> L[Lambda]
  L --> G[Google Custom Search API]
  G --> L
  L --> S[Steam 商品ページ HTML]
  L --> M[Metacritic 検索 / ページ]
  L --> DB[SteamDB 価格ページ]
  L --> R[レスポンス JSON]
```

#### 変更後

```mermaid
flowchart LR
  U[ユーザー入力 title] --> L[Lambda]
  L --> SS[Steam Store Search API]
  SS --> L
  L --> S[Steam 商品ページ HTML]
  L --> M[Metacritic 検索 / ページ]
  L --> DB[SteamDB 価格ページ]
  L --> R[レスポンス JSON]
```

## 実装計画

以下は移行時の変更点と設計意図の記録である。テスト用の Lambda 関数 `steamGameTest` と `historySteamGameTest` は移行時に削除した。以降でこの 2 つの関数に触れる箇所は削除前の構成を示す。

### 対象ファイル

- [lambda/steamGame/info_json.sh](../lambda/steamGame/info_json.sh)
- [lambda/steamGame/lambda_function.py](../lambda/steamGame/lambda_function.py)
- [lambda/sam-base.yaml](../lambda/sam-base.yaml)
- [buildspec.yml](../buildspec.yml) (CodePipeline 用、旧 `lambda/build.sh` の処理を統合)
- [lambda/deploy-local.sh](../lambda/deploy-local.sh) (ローカル deploy 用、旧 `lambda/build.sh` の処理を統合)
- [lambda/.env.base](../lambda/.env.base) (サンプル)
- `lambda/steamGameTest/` 配下一式 (移行時に削除)
- `lambda/historySteamGameTest/` 配下一式 (移行時に削除)

### info_json.sh の変更点

現行の [lambda/steamGame/info_json.sh:51-57](../lambda/steamGame/info_json.sh#L51-L57) の Google Custom Search ブロックを Steam Store Search API 呼び出しに差し替える。

**変更前 (該当ブロック):**
```bash
QUERY=`echo ${INPUT_STR} | sed 's/-/ /g' | sed 's/　/ /g' | sed 's/ /+/g' | sed 's/:/%3A/g' | sed 's/&/%26/g' | sed 's/!/\\!/g' | sed 's/%20/+/g'`
SEARCH_URL="${GOOGLE_SEARCH_STR}${QUERY}"
curl "${SEARCH_URL}" > ${TMP_PAGE_FILE}
STEAM_LINK=`cat ${TMP_PAGE_FILE} | grep "\"link\":" | grep 'https:\/\/store.steampowered.com\/app\/[0-9]\+' | head -n 1 | sed 's/^.*\"link\": //g' | sed 's/,.*//g' | sed 's/?.*"$/"/g'`
```

**変更後 (該当ブロック):**
```bash
QUERY=`python -c "import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))" "${INPUT_STR}"`
SEARCH_URL="${STEAM_SEARCH_STR}${QUERY}"
curl -sS "${SEARCH_URL}" > ${TMP_PAGE_FILE}
APP_ID=`python -c "import sys,json; d=json.load(sys.stdin); print(d['items'][0]['id'] if d.get('items') else '')" < ${TMP_PAGE_FILE}`
if [ -z "${APP_ID}" ] ; then
    echo "{\"error\":\"No steam app matched the query.\"}"
    exit 0
fi
STEAM_LINK="\"https://store.steampowered.com/app/${APP_ID}/\""
```

合わせてファイル冒頭の `GOOGLE_SEARCH_STR` 定義を `STEAM_SEARCH_STR="https://store.steampowered.com/api/storesearch/?l=japanese&cc=jp&term="` に差し替える。`GOOGLE_API_KEY` / `GOOGLE_APP_ID` の参照と、Google 用の `QUERY` 加工 (`sed` チェーン) は削除。

Steam 商品ページ取得直後にあった `"domain": "usageLimits"` 判定ブロック (Google 固有エラー) も削除する。

Metacritic 検索の fallback ([info_json.sh:169](../lambda/steamGame/info_json.sh#L169) 付近) は `QUERY` 変数を参照しているが、新実装の `QUERY` は `urllib.parse.quote` によるエンコード済み文字列で、Metacritic URL に埋め込んでも支障ない。そのため既存ロジックをそのまま流用する (追加の `META_QUERY` は不要)。

### lambda_function.py の変更点

[lambda/steamGame/lambda_function.py:21-27](../lambda/steamGame/lambda_function.py#L21-L27) の KMS 復号処理を削除する。Google 関連の環境変数はすべて不要になる。

**変更前:**
```python
ENCRYPTED = os.environ['ENCRYPTED_GOOGLE_API_KEY']
os.environ['GOOGLE_API_KEY'] = boto3.client('kms').decrypt(CiphertextBlob=b64decode(ENCRYPTED))['Plaintext'].decode('utf-8')
ENCRYPTED = os.environ['ENCRYPTED_GOOGLE_APP_ID']
os.environ['GOOGLE_APP_ID'] = os.environ['GOOGLE_SEARCH_KEY']
```

**変更後:** 削除。

`from base64 import b64decode` も不要になるため削除する。`boto3.client('kms')` の呼び出しが他になければ KMS 関連 import も整理する。

### sam-base.yaml の変更点

`steamGame` の Function セクションから以下を削除:

- 環境変数 `ENCRYPTED_GOOGLE_API_KEY`
- 環境変数 `ENCRYPTED_GOOGLE_APP_ID`
- 環境変数 `GOOGLE_SEARCH_KEY`
- `KmsKeyArn` プロパティ

`IS_LAMBDA: 'true'` と `TABLE_NAME` は保持する。併せて `steamGameTest` / `historySteamGameTest` の Function 定義と `ApiGatewayApi` の Stage Variables からの参照を削除した。

### build.sh の変更点 (2026-04-19 時点で build.sh 自体は廃止)

旧 `lambda/build.sh` の `sed` パイプラインから以下の置換を削除した (移行当時の変更):

- `encrypted_google_api_key_placeholder`
- `encrypted_google_app_id_placeholder`
- `google_search_key_placeholder`
- `kms_key_arn_placeholder`

その後 2026-04-19 に `lambda/build.sh` 自体を廃止し、CodePipeline 用の処理は [buildspec.yml](../buildspec.yml) へ、ローカル deploy 用の処理は [lambda/deploy-local.sh](../lambda/deploy-local.sh) へ分離した。このプロジェクトの CodeBuild のイメージには `sam` CLI が無く、build.sh に `sam deploy` を含めるとビルドが失敗するため。

### .env.base の変更点

`ENCRYPTED_GOOGLE_API_KEY`, `ENCRYPTED_GOOGLE_APP_ID`, `KMS_KEY_ARN`, `GOOGLE_SEARCH_KEY` の 4 つの `export` 行を削除。CodeBuild の環境変数からも併せて外すこと。

### IAM ロール・AWS リソースのクリーンアップ

CFN スタック側から依存が外れたリソースを整理した結果:

- **Lambda 実行ロール (per-function に分離済み)**: 各 Function を `Role: role_arn_placeholder` (共有ロール参照) から SAM の `Policies` プロパティ (per-function 自動生成ロール) に切り替え済み。`historySteamGame` は `DynamoDBReadPolicy`、`steamGame` は `DynamoDBCrudPolicy` を付与。`robotsTxt` はポリシー無指定で SAM 自動の basic 実行ロールのみ。DLQ の `sns:Publish` と X-Ray の書込権限は `DeadLetterQueue` / `Tracing: Active` の指定から SAM が自動付与するため明示不要。`.env` の `LAMBDA_ROLE_ARN` は未使用になった (`lambda/.env.base` の定義は、その後に削除した)。
- **旧共有ロール**: 本スタックのテンプレートからの参照はゼロになった (切り替えの前に公開した関数バージョンは、公開時のロールを指したまま残る)。

#### SAM Policies 化に伴う CFn service role の権限 (恒久)

SAM は `AWS::IAM::Role` 作成時にタグ (`lambda:createdBy=SAM` など) を自動付与する。そのため、SAM の `Policies` を使うスタックの deploy では、スタックを deploy する CloudFormation の service role に `iam:TagRole` / `iam:UntagRole` が要る。無いと deploy が `UnauthorizedTaggingOperation` で失敗する。

## 影響範囲とリスク

### 機能面

- タイトルに入力ミスや表記の違いがあると、以前は見つかったゲームが Steam の検索では見つからない可能性がある。
  - たとえば、`Portal` を `porrtal` と入力すると、検索結果が空になる場合がある。
  - 候補を表示する必要がある場合は、フロントエンドで文字列の編集距離（片方の文字列をもう一方に変えるために必要な文字の挿入、削除、置換の最小回数）を使って、入力に近いタイトルを探す方法がある。
- Metacritic の検索フローは従来通り維持

### 運用面

- Google Cloud プロジェクトの課金リスクが消える
- KMS キーの管理負担が消える
- API キーローテーションの手間が消える

### レート制限

- Steam Store Search API には公式のレート制限文書がない
- 実運用での挙動として 1 秒あたり数リクエスト程度は問題ないことが多い
- 現行プロジェクトはユーザー数が限定的であり、問題になる可能性は低い
- 心配な場合は DynamoDB キャッシュ (既存の `histories` テーブル) を優先利用するロジックを維持

## ローカルでの実行と deploy

### info_json.sh をローカルで動かすとき

`lambda/steamGame/info_json.sh` は `python` コマンドを呼ぶ。Lambda のランタイムには `python` があるが、ローカルの環境には `python3` しか無いことが多いため、本スクリプトは Lambda 側での実行を前提とする。macOS でローカルに動かす場合は `ln -sf $(which python3) /tmp/pyshim/python && export PATH=/tmp/pyshim:$PATH` のような一時シンボリックリンクで回避する。`IS_LAMBDA` を空でない値 (`IS_LAMBDA=true` など) にすると、入力のデコードが Lambda と同じ `uridecode.py` の経路になる (空のときは `nkf` を使う)。

### ローカル deploy 時の前提条件

ローカルマシンから deploy する場合は以下が必要:

- `aws` CLI が、スタックのある AWS アカウントに認証されていること
- `sam` CLI がインストールされていること (macOS なら `brew install aws-sam-cli`)
- `pip` もしくは `pip3` がパスに通っていること (deploy-local.sh は `command -v` で検出)
- `AWS_BUCKET=<deploy bucket>` (デプロイ用の S3 バケット) を shell に export してから `bash lambda/deploy-local.sh` を実行

`lambda/deploy-local.sh` はローカル deploy 専用の自己完結スクリプト。CodePipeline 用の処理は [buildspec.yml](../buildspec.yml) 側で完結しており、両者は同じ sed 置換とパッケージング処理を別々に保持する (このプロジェクトの CodeBuild のイメージに `sam` CLI が無く共通の `build.sh` に集約できないため)。

### 回帰確認

- 既存のフロントエンド (別リポジトリ) が読むレスポンスの形を変えない
- レスポンス JSON のキー (title, steam_url, date, genre, metascore, metacritics_url, reviews, price, steamdb_url, developer, developer_url) はすべて維持

## 参考リンク

- [Custom Search JSON API 公式ドキュメント (段階的廃止告知)](https://developers.google.com/custom-search/v1/overview?hl=ja)
- [Vertex AI Search (移行候補)](https://cloud.google.com/enterprise-search)
- [Steam Store Search API 非公式解説](https://steamapi.xpaw.me/)
