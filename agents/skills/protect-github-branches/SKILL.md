---
name: protect-github-branches
description: 作業中のリポジトリの既定ブランチ（と release 系）を、GitHub の ruleset で直 push から保護する。現状を調べ、ruleset の案を示して合意を取ってから作成し、自分でも bypass できないことを確かめる。「ブランチ保護を設定して」「rulesetを作って」「mainを保護して」「保護されていないと警告が出た」といった依頼で使う。保護の有無を確認するだけのときや、GitHub 以外のホスティングでは使わない。
---

# protect-github-branches

作業中のリポジトリに、既定ブランチへの直 push を拒否する ruleset を作る。
**GitHub の設定を変える外向きの操作なので、Step 3 の合意を取るまで何も作らない。**

目指す状態は「既定ブランチへの直 push を、自分（多くは admin）でもすり抜けられずに拒否する」こと。

- ruleset は、bypass リストに入っていない限り admin にも効く。bypass リストに自分を入れると保護にならない
- classic のブランチ保護は**既定で admin に効かない**。個人リポジトリでは自分が admin なので、
  「Do not allow bypassing the above settings」が無い classic 保護は保護になっていない

## Step 1: 対象を確かめる

```sh
R=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
gh api "repos/$R" --jq '{visibility, default_branch, admin: .permissions.admin,
  merge: {merge: .allow_merge_commit, squash: .allow_squash_merge, rebase: .allow_rebase_merge}}'
```

- `gh repo view` は fork だと親リポジトリを返すことがある。`git remote get-url origin` と一致するか見る
- `nrhrhysd616/agent-knowledge-private` は `main` へ直接 push する運用なので、PR 必須と必須チェックを入れない。
  `deletion` と `non_fast_forward` だけにする
- `admin` が `true` でなければ ruleset を作れない。権限を持つ人に依頼するよう伝えて終える

## Step 2: 現状を調べる

```sh
# 既存の ruleset（Org で定義されたものも含む）と、その中身・自分が bypass できるか
gh api "repos/$R/rulesets" --jq '.[] | {id, name, source_type, enforcement}'
gh api "repos/$R/rulesets/<id>" --jq '{name, enforcement, current_user_can_bypass, conditions, rules: [.rules[].type]}'
# 既定ブランチに今効いているルール（active のみ）
gh api "repos/$R/rules/branches/<既定ブランチ>"
# classic のブランチ保護（無ければ 404 "Branch not protected"）
gh api "repos/$R/branches/<既定ブランチ>/protection" --jq '{pr: .required_pull_request_reviews, enforce_admins: .enforce_admins.enabled}'
# 必須チェックの候補（直近の PR で動いたチェックの名前。PR でしか動かない CI もあるので、既定ブランチではなく PR から取る）
gh pr list --state all --limit 1 --json number --jq '.[0].number'
gh pr checks <PR 番号> --json name,event --jq '[.[] | {name, event}] | unique'
```

| 見つかったもの | 扱い |
| --- | --- |
| 既定ブランチに PR 必須の ruleset があり、`current_user_can_bypass` が `never` | 既に保護されている。作らずに報告して終える |
| ruleset はあるが、自分が bypass できる・`evaluate` / `disabled` のまま | 新しく作らず、既存の ruleset の直し方（bypass リストから外す、`active` にする）を提案する |
| classic の保護だけがある | 上書きしない。ruleset を足すか、classic に「Do not allow bypassing」を付けるかを選んでもらう |
| 何も無い | Step 3 の既定値で案を作る |

## Step 3: 案を示して合意を取る

完成形の JSON と、各設定の意味を示す。既定値は次のとおり:

```json
{
  "name": "protect-default-branch",
  "target": "branch",
  "enforcement": "active",
  "bypass_actors": [],
  "conditions": {
    "ref_name": {
      "include": ["~DEFAULT_BRANCH", "refs/heads/release", "refs/heads/release/*"],
      "exclude": []
    }
  },
  "rules": [
    {"type": "deletion"},
    {"type": "non_fast_forward"},
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": false
      }
    }
  ]
}
```

| 設定 | 既定値 | 理由・変えるとき |
| --- | --- | --- |
| `bypass_actors` | 空 | 自分を入れると保護が自分に効かなくなる。入れたいと言われたら、それでは直 push を止められないと伝える |
| 対象 | 既定ブランチ、`release`、`release/*` | release 系を使わないリポジトリでも害はない。別の命名なら合わせる |
| `required_approving_review_count` | 0 | 個人リポジトリでは自分の PR を承認できず、1以上だとマージできなくなる。レビュアーがいるなら1以上を提案する |
| `allowed_merge_methods` | 書かない | 書くならリポジトリ設定で許可されているマージ方法（Step 1 の `merge`）と揃える |
| 必須ステータスチェック | 入れない | Step 2 でチェックが見つかり、どの PR でも必ず動くときだけ提案する（下記） |

必須ステータスチェックを入れるときは、`rules` に次を足す。`context` はチェックの名前と完全に一致させる。
`paths` などで PR によって動かないジョブを指定すると、そのジョブが動かない PR はマージできなくなる:

```json
{
  "type": "required_status_checks",
  "parameters": {
    "strict_required_status_checks_policy": false,
    "required_status_checks": [{"context": "<check run の名前>"}]
  }
}
```

## Step 4: 作成する

合意した JSON をスクラッチパッドなどへ書き出し、作成する:

```sh
gh api -X POST "repos/$R/rulesets" --input <ruleset.json>
```

- 既存の ruleset を直す合意なら `gh api -X PUT "repos/$R/rulesets/<id>" --input <ruleset.json>` を使う
- private リポジトリでプランが足りないなどで拒否されたら、エラーをそのまま伝えて終える。
  リポジトリの公開範囲やプランを変える提案はしない

## Step 5: 検証して報告する

```sh
# 既定ブランチに pull_request のルールが効いていること
gh api "repos/$R/rules/branches/<既定ブランチ>" --jq '[.[].type]'
# 自分が bypass できないこと（never であること）
gh api "repos/$R/rulesets/<作成した id>" --jq .current_user_can_bypass
```

Claude Code で、セッション開始時に保護を確かめるフック（`~/.claude/hooks/github-protection-check.zsh`）が
入っている環境なら、それも通す。何も出力されなければ保護されている:

```sh
jq -n --arg d "$PWD" '{cwd: $d}' | ~/.claude/hooks/github-protection-check.zsh
```

報告には、作成した ruleset の名前と ID、設定画面の URL（`https://github.com/<R>/rules/<id>`）、
以後は既定ブランチへ直接 push できず PR が必要になることを含める。
