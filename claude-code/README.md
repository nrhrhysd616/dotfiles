# claude-code/ — Claude Code のユーザー設定

Claude Code 固有のユーザー設定を置く。Codex と共有するルール・ナレッジ・スキルは `agents/` 側、Codex 固有の設定は `codex/` 側にある。

| ファイル | 配置先 | 役割 |
| --- | --- | --- |
| `settings.json` | `~/.claude/settings.json`（シンボリックリンク） | ユーザースコープの設定。全プロジェクトに効く |
| `CLAUDE.md` | `~/.claude/CLAUDE.md`（シンボリックリンク） | ナレッジ索引を `@import` するエントリポイント |
| `statusline.sh` | `~/.claude/statusline.sh`（シンボリックリンク） | ステータスライン。RunCat Neo 向けに `~/.claude/runcat-metrics.json` も書き出す（Custom Metrics にこのパスを指定する） |
| `hooks/github-protection-check.zsh` | `~/.claude/hooks/github-protection-check.zsh`（シンボリックリンク） | セッション開始時に、既定ブランチが GitHub 側で保護されていなければ警告する SessionStart フック（下の「既定ブランチの保護」） |
| `hooks/session-name.zsh` | `~/.claude/hooks/session-name.zsh`（シンボリックリンク） | セッションに `org/repository/u00` の形の名前を付ける SessionStart フック。`.zshrc` の `claude` 関数からも呼ぶ（下の「セッション名」） |
| `managed-settings.d/10-remote-control.json` | `/etc/claude-code/managed-settings.d/`（コピー。Ubuntu のみ、任意） | リモートコントロールの自動接続を端末単位で有効にする管理設定。`init-ubuntu.zsh` が確認のうえ配置する（`docs/ubuntu.md` の「Claude Codeのリモートコントロール」） |

リンクは `init-mac.zsh`・`init-ubuntu.zsh`（共通部分の `init-common.zsh`）が張る。
以下は `settings.json` の解説。settings.json は厳密な JSON で、`//` のコメントを書くと
Claude Code が次の起動時に Settings Error としてファイルごと読み飛ばすうえ、`/config` などで
Claude Code 自身がこのファイルを書き直すため、解説はここに書く。
各キーの仕様は公式の [settings reference](https://code.claude.com/docs/en/settings-reference) を参照。

## 各キーの意図

| キー | 値 | 意図 |
| --- | --- | --- |
| `$schema` | schemastore | エディタで補完と検証を効かせる |
| `permissions` | 下の節 | 何を無確認で通し、何を止めるか |
| `hooks` | iTerm2 の `cc-status`、`github-protection-check.zsh`、`session-name.zsh` | 下の節 |
| `statusLine` | `~/.claude/statusline.sh` | コンテキスト使用率・コストなどを表示する |
| `enabledPlugins` | `claude-security` | セキュリティスキャン用のプラグイン |
| `disableClaudeAiConnectors` | `true` | claude.ai アカウントのコネクタ（Google Drive・Notion など）を CLI に読み込まない。使わない MCP ツールで毎セッションのコンテキストを消費しないため。claude.ai 側には影響しない |
| `syncClaudeAiSkills` / `syncClaudeAiPlugins` | `false` | claude.ai のスキル・プラグイン（docx・pptx・ブラウザ操作など）を CLI に同期しない。理由は同上。ユーザースコープでしか効かない |
| `enableArtifact` | `false` | Artifact ツール（claude.ai に HTML ページを公開する機能）を切る。CLI の作業では使わず、ツール定義とサーバー指示で毎セッション約8k tokens を消費していたため。`false` はどのスコープからでも優先され、他のファイルで `true` にしても戻らない |
| `language` | `"japanese"` | 応答を日本語にする |
| `effortLevel` | `"high"` | 既定の推論の深さ。**ユーザー設定のこのキーは Opus 5.5・Sonnet 5.5・Haiku 5.5・Fable 5.2 とそれ以降のモデルでは無視される**ため、そうしたモデルの分は `modelSettings` に書く |
| `modelSettings` | モデル名ごとのオブジェクト | モデルごとの設定。同じファイルのトップレベルの `effortLevel`・`autoCompactWindow` より優先される。`/effort`・`/autocompact`・`/config` で変えると Claude Code がここへ書き込む |
| `modelSettings.<model>.effortLevel` | `claude-opus-5-5` に `"high"` | そのモデルの推論の深さ |
| `modelSettings.<model>.autoCompactWindow` | 各モデルに `1000000` | 会話がこのトークン数に達したら自動で要約（compact）する。モデルのコンテキストの上限を超える値は上限で頭打ちになるので、実質「上限まで使い切ってから要約する」設定。未設定ならモデルごとの既定値になる |
| `plansDirectory` | `"./.claude/plans"` | plan mode の計画ファイルを各プロジェクトの `.claude/plans/` に書く（既定は `~/.claude/plans`）。プロジェクトごとに計画を追えるようにするため。このリポジトリでは `.gitignore` 済み |
| `tui` | `"fullscreen"` | ちらつきのないフルスクリーン描画を使う |
| `theme` | `"dark-daltonized"` | 色覚多様性に配慮したダークテーマ |
| `preferredNotifChannel` | `"iterm2_with_bell"` | 完了・確認待ちを iTerm2 の通知とベルで知らせる |
| `inputNeededNotifEnabled` | `true` | 権限の確認や質問で入力待ちになったら、スマートフォンにプッシュ通知を送る（`/config` の「Push when actions required」） |
| `agentPushNotifEnabled` | `true` | Claude が知らせる価値があると判断したときに、スマートフォンにプッシュ通知を送る（`/config` の「Push when Claude decides」） |

`model` は固定していない。セッション側の選択に従わせるため。

## permissions

**方針:** 既定のモードは auto mode にする（分類器が操作ごとに安全か判定し、確認なしで進める）。
そのうえで、取り返しのつかない操作だけをルールで明示的に止める。

ルールの評価順は **deny → ask → allow** で、最初に一致したもので決まる。
ルールが具体的かどうかは関係なく、allow で deny や ask に例外を作ることはできない。
auto mode でも deny は必ず拒否され、ask は必ず確認が出る（分類器に任されない）。
ルールが無い操作は分類器が判定する。

| 種類 | 何を書くか | このリポジトリでの例 |
| --- | --- | --- |
| `deny` | どのモードでも絶対にさせない操作 | `.env` 系・秘密鍵の読み取り、`sudo rm`、`git push --force` |
| `ask` | 履歴を書き換える、または環境を変える操作。毎回人が確認する | `git reset`、`git rebase`、`brew install` |
| `allow` | 分類器も確認もいらない定型の操作 | `git add/commit/diff/push`、`gh pr create`、テスト・lint・型検査、scratchpad 配下の `rm` |

`git push` と `gh pr create` は以前 `ask` に入れていたが、作業ブランチへの push と PR 作成で毎回止まるため
`allow` へ移した。main への直 push は GitHub 側の保護で拒否させる（下の「既定ブランチの保護」）。

`deny` と `ask` は Codex 側にも対応する設定がある（`codex/config.toml`・`codex/rules/command-policy.rules`）。
片方を変えたらもう片方も見直す。

書き方の注意（詳細はナレッジ `agents/knowledge/claude-code-permissions.md`）:

- Bash ルールは公式に合わせてスペース区切りの `Bash(cmd *)` で書く。`:*` は使わない
- `Bash(cmd *)` の「スペース + `*`」は単語の区切りを要求する。そのため scratchpad の `rm` は
  `Bash(rm -rf /private/tmp/claude-501/*)` のようにスペースを入れずに書いている
- `ask` に入れたものは `allow` で打ち消せない。他のリポジトリで許可したい操作は、ここの `ask` に入れない
  （以前 `git commit` を `ask` に入れていて、他のリポジトリの `allow` が効かなかった）
- `.env` の deny は `Read(*.env.*)` のようにまとめず、1つずつ書く。まとめると `.env.example` まで読めなくなる

## 既定ブランチの保護（`github-protection-check.zsh`）

`git push` は `allow` にしている。main への直 push を止めるのは Claude Code ではなく、
GitHub 側の ruleset（またはブランチ保護）に任せる。このフックはセッション開始時（`startup` / `resume`）に、
cwd のリポジトリの既定ブランチがその保護を受けているかを確かめ、受けていなければ警告するだけで、何も止めない。
Codex からも `codex/hooks.json` で同じスクリプトを呼んでいる。

- **保護とみなす条件:** 直 push を自分でもすり抜けられずに拒否すること
  - ruleset: PR 必須（`pull_request`）か更新禁止（`update`）のルールがあり、その ruleset の
    `current_user_can_bypass` が `never`。bypass リストに自分が入っていると保護にならない
  - classic のブランチ保護: PR 必須で、admin にも適用されている（「Do not allow bypassing the above settings」）。
    classic の保護は**既定で admin に効かない**ため、個人リポジトリで自分が admin なら、この設定が無いと保護にならない
- 保護されていなければ、ユーザーへ `systemMessage` で警告し（見落とさないよう ANSI の色コードで太字・赤にしている。
  色が効くことはドキュメントに無く、実測で確かめた挙動）、Claude へ `additionalContext` で
  「既定ブランチへ直接 push しない」と申し送る。ruleset は `protect-github-branches` スキルで作れる
- `agent-knowledge-private` は `main` へ直接 push する運用なので、確認の対象から外している（`direct_push_repos`）
- GitHub 以外の remote、git リポジトリ外、`gh` の無い環境では何も出さない。API が失敗したときは
  「確認できなかった」と警告する
- **以前の方式と、やめた理由:** 以前は PreToolUse フック（`git-push-guard.zsh`）が push のたびにコマンドを解析し、
  送り先が main / release なら確認を出していた。しかし `cd <worktree> && git push` の `cd` 先、`git -C ~/...` の `~`、
  サブシェルなど、コマンドの書き方ごとに判定漏れや誤検知が出続けた。送り先を最終的に判断するのは GitHub なので、
  保護はそちらで効かせ、Claude Code 側は設定漏れに気づくための警告にとどめた
- 割り切り: 保護の無いリポジトリでは main への push を機械的に止めるものが無い。
  またセッションの途中で別のリポジトリへ移っても判定し直さない

## セッション名（`session-name.zsh`）

セッションに `org/repository/識別子+番号` の名前を付ける（Ubuntu は `nrhrhysd616/dotfiles/u00`、macOS は `nrhrhysd616/dotfiles/m00`）。
Remote Control の一覧で、どの端末のどのリポジトリのセッションかを見分けるため。

- **リポジトリ名:** ghq のルートの下の `github.com/org/repository` から取る。サブフォルダや git worktree で開いても
  元のリポジトリの名前になる。ghq の管理外では何もしない
- **番号:** 同じ端末の同じリポジトリで、開いているセッションが使っていない一番小さい番号（`00`〜`99`）。
  `~/.local/state/claude-session-name/` に `claude` の PID と起動時刻を記録し、そのプロセスが居なければ空きとみなす。
  異常終了しても番号は残らず、`/clear` では番号が変わらない
- **再開:** 元の番号に戻す。別のセッションが使っていれば空いた番号にする
- **対象外:** `claude -p`（`linux-issue-runner` など）と、`/rename` や `--name` で別の名前を付けたセッション

名前を付ける経路は2つある。対話セッションの Remote Control では、フックが返す `sessionTitle` が最初の発言まで一覧に出ず、
それまで `ホスト名-単語-単語` のままになるため（ドキュメントに記載は無く、2026-12-31 に v2.1.358 で実測）。

| 起動のしかた | 名前を付けるもの | Remote Control の一覧に出る時点 |
| --- | --- | --- |
| 端末で `claude`（引数なしかオプションだけ） | `.zshrc` の `claude` 関数が `--name` を付ける | 接続した直後 |
| `claude "プロンプト"`、zsh を通さない起動 | SessionStart フック | 最初の発言のあと |
| `claude remote-control`（サーバーモード） | SessionStart フック | 開始した直後 |
| `--resume`・`--continue` | SessionStart フック | 番号が変わらなければ元の名前のまま |

- 再開で番号が変わったとき、端末の表示は変わるが Remote Control の一覧は元の名前のまま残る。
  フックが案内する `/rename <新しい名前>` を実行すると、一覧にも反映される
- 名前を明示するので、会話の内容に合わせた自動の名前は付かなくなる
- 別の名前にしたいときは `claude --name <名前>` で起動するか、`/rename` で変える

## hooks（iTerm2 連携）

iTerm2 の Claude Code 連携（iTerm2 > Install Claude Code Integration）が追加した hooks。
10種類のイベントで `cc-status` を呼び、タブごとに Claude の状態（作業中・確認待ち・待機中）を表示する。

- **コマンドは `[ -x ~/.config/iterm2/cc-status ] && ~/.config/iterm2/cc-status || true` にしている。**
  iTerm2 が書くのは絶対パス `/Users/<name>/.config/iterm2/cc-status` だけのコマンドだが、Ubuntu など
  `cc-status` の無い端末でもこのファイルを共有するため、ファイルがあるときだけ実行する形に書き換えた
- iTerm2 はコマンド文字列が完全に一致するかで「インストール済み」と判定している。そのため iTerm2 から
  「連携が壊れている」と再インストールを勧められることがある。承諾するとこのファイルが書き直されるので
  （下の「シンボリックリンクが外れたら」につながる）、承諾しない
- `~/.config/iterm2/cc-status` は、iTerm2 が自分で作る iTerm.app 同梱バイナリへのリンクなので、リポジトリには含めない

## シンボリックリンクが外れたら

Claude Code や iTerm2 がこのファイルに書き込むとき、**シンボリックリンクがリンク先と同じ内容の実ファイルに
置き換わることがある**（2026-10-05 に、auto mode を既定にする確認を承諾したときと、
iTerm2 が hook を追加したときに発生）。設定を書き込む操作の例:

- `/config`・`/tui`・`/theme` などの設定変更、auto mode を既定にするかの確認への回答
- 権限ダイアログの「Yes, and don't ask again」（project scope に書かれる場合もある）
- iTerm2 の Claude Code 連携のインストール・再インストール

こうした操作のあとは `ls -l ~/.claude/settings.json` で `->` が残っているか確認する。外れていたら:

```sh
# 1. 差分を確認し、残したい変更をリポジトリ側へ取り込む
diff ~/.claude/settings.json claude-code/settings.json
# 2. 取り込んだら一致を確かめる（出力が無ければ一致）
diff <(jq -S . ~/.claude/settings.json) <(jq -S . claude-code/settings.json)
# 3. リンクを張り直す
ln -nfs "$PWD/claude-code/settings.json" ~/.claude/settings.json
```

`init-mac.zsh` の再実行でもリンクは戻るが、差分を確認せずに上書きするので、必ず先に取り込むこと
（`sync-agent-config` は、差分があると何もせずに止まる）。

## 変更するとき

- `~/.claude/settings.json` ではなく、このファイルを編集してコミットする（リンク経由なので即座に反映される）
- 端末固有の値（ユーザー名を含むパスなど）は基本的に書かない。例外は上の iTerm2 hook。
  特定の端末だけで効かせたい設定は `managed-settings.d/` に置く
- 新しいキーを試すときは、そのキーが追加されたバージョンを確認する。古い版の Claude Code は、
  知らないキーを無視するだけでなく、**ファイルごと読み飛ばす**ことがある（例: `"attribution": false`）
