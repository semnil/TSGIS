# AGENTS.md

Backend of a Steam game information lookup: three Lambda functions behind API Gateway, with a DynamoDB table as the result cache. The frontend lives in another repository. `README.md` has the layout.

## Conventions

- **Override of the language rule in the global rules' `rules-documents.md`**: this file is written entirely in English and has no Japanese version. `README.md` and `docs/migration-from-google-custom-search.md` are Japanese only

## Build and deploy

There are two build paths, and each is self-contained:

| Path | File | Ends with |
|---|---|---|
| CodePipeline / CodeBuild | `buildspec.yml` | `sam-output.yaml` as the build artifact; a CloudFormation action in the pipeline deploys it |
| Local | `lambda/deploy-local.sh` | `sam deploy` |

Both go through the same three steps: `pip install aws-xray-sdk -t` into the `vendored/` of `steamGame` and of `historySteamGame`, `sed` over the placeholders in `lambda/sam-base.yaml` and `lambda/swagger-template.yaml`, then `aws cloudformation package`.

- **Change both files together.** A new `sed` placeholder, a new variable in `lambda/sam-base.yaml`, or any change to the steps before packaging goes into `buildspec.yml` and `lambda/deploy-local.sh` in the same commit
- The two paths are not merged into one script because the image of the CodeBuild project has no `sam` command, so a shared script that ends with `sam deploy` fails the build
- Keep the `vendored/` install. `lambda/steamGame/lambda_function.py` and `lambda/historySteamGame/lambda_function.py` add `vendored/` to `sys.path` and import `aws_xray_sdk` from it; without it the function fails at import (`Runtime.ImportModuleError`)
- **A push to `master` deploys to production** through the CodePipeline path. A merge that changes only documents deploys too
- The CloudFormation stack is named `TGIS-Stack` (`lambda/deploy-local.sh`). The repository is named TSGIS; the difference is not a typo to fix
- `lambda/deploy-local.sh` needs `AWS_ACCOUNT`, `AWS_REGION`, `AWS_BUCKET` and `TABLE_NAME` exported. `lambda/.env.base` leaves `AWS_ACCOUNT` and `AWS_BUCKET` empty

## Tests

`tests/test_metacritic.py` tests `lambda/steamGame/metacritic.py`: `python -m unittest discover tests` in the repository root. The tests sit outside `lambda/` because `aws cloudformation package` ships everything under `lambda/steamGame` in the deployment package. Neither build path runs them.

## Gotchas

- **`AutoPublishAlias: live`** (`lambda/sam-base.yaml`): API Gateway invokes the alias `live` (`lambda/swagger-template.yaml`). `aws lambda update-function-configuration` changes `$LATEST` only and does not reach production; it takes `publish-version` and `update-alias` as well. A deploy through either build path moves `live` only when SAM creates a new function version, which it does when the packaged code, `Environment`, `MemorySize` or `SnapStart` changes. A change to `Runtime`, `Timeout` or `Layers` alone does not create one, so after such a deploy check which version `live` points at
- **`historySteamGame` returns relative URLs** (`./search.html?title=…`, `lambda/historySteamGame/lambda_function.py`). The browser resolves them against the page that shows the history, so the frontend has to keep `search.html` in the same directory as that page
- **`lambda/steamGame/info_json.sh` calls `python`**, which the Lambda runtime provides. To try it locally where only `python3` exists, see 「info_json.sh をローカルで動かすとき」 in `docs/migration-from-google-custom-search.md`
- **SteamDB is only linked.** `steamdb_url` is a link for the reader. `lambda/steamGame/info_json.sh` does not fetch SteamDB: SteamDB does not allow automated access (its FAQ) and answers `curl` with a challenge page. The price is the regular price from the Steam store's `appdetails`
- **The Metacritic link of a Steam page is read as an element** (`lambda/steamGame/metacritic.py`): an older page keeps `game_area_metalink` and the link on one line, a newer one puts the link on a line of its own inside the element, so `metalink` reads the element as a whole; a `grep` that needs both on one line finds the link on neither page. `-` means the element is there without a link, which stops the title search, and an empty line means the page has no such element, which goes to the search
- **The Metacritic scores are the PC scores.** The top of a Metacritic game page shows the score over all platforms. `lambda/steamGame/metacritic.py` reads the critic and the user review pages with `?platform=pc` instead, where the PC score is the one large score element in the overview card
- **SAM tags the IAM roles it creates from `Policies`.** The CloudFormation service role that deploys the stack has to allow `iam:TagRole` and `iam:UntagRole`; without them the deploy fails with `UnauthorizedTaggingOperation`
