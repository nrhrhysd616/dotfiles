---
name: adopt-ci-workflows
description: 共通ワークフローリポジトリ nrhrhysd616/ci-workflows の reusable workflow（test.yml・visual.yml）を、作業中のリポジトリの GitHub Actions に導入・更新する。「共通CIを入れて」「ci-workflowsを導入して」「テストとArgosのCIを整えて」「共通ワークフローの参照バージョンを上げて」といった依頼で使う。ci-workflows リポジトリ自体を編集するときや、共通ワークフローを使わずに独自の CI を書くときには使わない。
---

# adopt-ci-workflows

作業中のリポジトリ（呼び出し側）に、`nrhrhysd616/ci-workflows` の共通ワークフローを呼ぶ CI を導入する。

**inputs・secrets・呼び出し例の正本は ci-workflows の README にある。このスキルには写さず、毎回読みに行く。**
スキル側に書くのは導入の手順だけにして、ci-workflows の更新でこのスキルが古くならないようにする。

## Step 1: 正本と最新の参照タグを確認する

```sh
# 移動タグ（v0, v1, ...）のうちメジャーが最も大きいものを出力する。これを <移動タグ> に使う
gh api repos/nrhrhysd616/ci-workflows/git/matching-refs/tags/v \
  --jq '[.[].ref | select(test("/v[0-9]+$")) | ltrimstr("refs/tags/")] | max_by(ltrimstr("v") | tonumber)'
# そのタグ時点の README（inputs・secrets・前提条件）
gh api 'repos/nrhrhysd616/ci-workflows/contents/README.md?ref=<移動タグ>' -H 'Accept: application/vnd.github.raw'
# 直近のリリースノート（破壊的変更と直し方が書かれる）
gh release list -R nrhrhysd616/ci-workflows --limit 5
```

0.x の間は `@v0` にも破壊的変更が入る。既に導入済みのリポジトリで参照を上げるときは、
間のリリースノートを読んで呼び出し側の修正が要るか確認する。

## Step 2: 呼び出し側を調べる

| 確認すること | 見る場所 | 影響 |
| --- | --- | --- |
| 既存の CI | `.github/workflows/` | 置き換えるか、ジョブを足すか |
| テストの実行方法 | `mise.toml` の `[tasks.test]` | test.yml は `mise run <task>` しか実行しない。無ければタスクを足す提案をする |
| ランタイム | `mise.toml` の `[tools]` | Node などは mise で入る。無いとランナーに入っている版になる |
| パッケージマネージャー | lockfile（`package-lock.json` / `pnpm-lock.yaml` / `bun.lock`） | npm 以外なら visual.yml の各 `*-command` を差し替える |
| スクリーンショットテスト | `playwright.config.*` の Argos reporter と project 名 | visual.yml を使うか、`test-command` の値 |
| OS パッケージ | テストが要求するネイティブ依存 | test.yml の `apt-packages` |
| 所有者と公開範囲 | `gh repo view --json owner,visibility,isFork` | Argos の認証方式（下記）、Org の Actions ポリシー |

## Step 3: 方針を示して合意を取る

書く前に次を提示する:

- 追加・変更するファイルの一覧と、`ci.yml` の完成形
- 足りない前提（mise タスク、Argos reporter など）と、それをこのセッションで足すかどうか
- Argos の認証方式。`ARGOS_TOKEN` をシークレットで渡すか、tokenless にするか。
  tokenless なら Argos の GitHub App と、プロジェクト設定での有効化が要る。fork からの PR でもアップロードできるのは tokenless だけ

## Step 4: ワークフローを書く

`.github/workflows/ci.yml` に書く。既存の CI があれば、その命名とトリガーに合わせる。骨格は次のとおり:

```yaml
name: ci
on:
  pull_request:
  push:
    branches: [main]

# 呼ばれる側は、ここで渡した権限を増やせない。README の「必要な権限」に合わせる
permissions:
  contents: read

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

jobs:
  test:
    uses: nrhrhysd616/ci-workflows/.github/workflows/test.yml@<移動タグ>
  visual:
    uses: nrhrhysd616/ci-workflows/.github/workflows/visual.yml@<移動タグ>
    secrets:
      ARGOS_TOKEN: ${{ secrets.ARGOS_TOKEN }}
```

- inputs は README の表を見て、既定値と違うものだけを書く
- `secrets: inherit` は使わない。必要なものだけ明示して渡す

## Step 5: 検証して報告する

- `command -v actionlint` で見つかれば `actionlint` を通す。無くても入れない（導入はユーザーに任せる）
- ブランチを push し、`gh pr checks` で共通ワークフローのジョブが動くことを確認する
- 次はリポジトリ設定なので、このスキルでは変更しない。必要なら報告にとどめる
  - Org の Actions ポリシーが「選択した Action と reusable workflow のみ許可」なら、
    許可リストに `nrhrhysd616/ci-workflows/*` を足す必要がある。足していないと呼び出しが拒否される
  - `ARGOS_TOKEN` シークレットの登録、または Argos 側での tokenless の有効化
