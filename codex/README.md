# codex/ — Codex の全端末共通の設定

Codex 固有の設定を置く。Claude Code と共有するルール・ナレッジ・スキルは `agents/` 側にある。

| ファイル | 配置先（コピー） | 役割 |
| --- | --- | --- |
| `config.toml` | `/etc/codex/config.toml` | 指示ファイル・スキル一覧・ステータスライン・権限プロファイルの設定 |
| `hooks.json` | `/etc/codex/hooks.json` | ルールと索引の読み込み、既定ブランチの保護の確認、RunCat Neo の更新 |
| `runcat-metrics.py` | `/etc/codex/runcat-metrics.py` | macOS 専用。RunCat Neo 用の JSON を生成する |
| `rules/command-policy.rules` | `/etc/codex/rules/command-policy.rules` | コマンドの禁止・確認 |

配置は `init-common.zsh` の `setup_codex_config` が行う。**編集しただけでは反映されない**ので、
変更したら `sync-agent-config` を実行する（差分があるときだけ sudo のパスワードを聞かれる）。

対話画面の `codex` は裏で常駐するプロセスにつながり、そのプロセスは**起動した時点の設定を使い続ける**（実測）。
配置し直したら、開いている `codex` の作業を終えてから次を実行し、`codex` を開き直す。`codex exec` には要らない。

```sh
codex app-server daemon restart
```

配置先に内容の違うファイルがあれば、`<ファイル名>.bak.<日時>` に残してから置き換える。

`~/.codex/config.toml` は管理しない。Codex 自身がプロジェクトの信頼などの端末固有の値を書き込むため。
同じキーを書くと `~/.codex/config.toml` のほうが優先されるので、端末ごとに変えたい設定はそちらに書く。

以下の「実測」は 2026-12-29 に Ubuntu の Codex CLI 0.180.0 で確かめたもの。
macOS では 2026-12-30 に同じバージョンで、ルールと索引・`CLAUDE.md`・スキルの説明の読み込み、サブエージェントへの受け渡し、
`resume` で二重にならないこと、ステータスラインと RunCat Neo の表示を確かめた。
秘密ファイルの読み取り拒否など、それ以外の「実測」は macOS では未検証。

## config.toml

| キー | 意図 |
| --- | --- |
| `project_doc_fallback_filenames` | `AGENTS.md` の無いディレクトリでは `CLAUDE.md` を読む。`@path` の import は展開されない |
| `features.omit_skill_descriptions` | `false` でスキルの説明を最初の一覧に含める。0.176.0 から既定では名前と場所だけになり、説明の一致で起動しなくなったため |
| `tui.status_line` | モデルと推論レベル、プロジェクト名、Gitブランチ、コンテキスト使用率、5時間・週間の利用枠を順に表示する。対話画面の `/statusline` で保存すると端末側の設定が優先される |
| `default_permissions` / `permissions.restricted-workspace` | 全プロジェクトの既定。組み込みの `:workspace` に秘密ファイルの読み取り拒否と通信先の制限を加える |
| `features.network_proxy` | Codex 内蔵プロキシで下記のドメイン制限を適用する |

### コマンドの通信先

読み取り拒否を維持すると、Codex CLI 0.180.0 では昇格後も通信制限が残る。
Git の HTTPS 通信用に `github.com`、gh の API 通信用に `api.github.com` を許可する。
許可はリポジトリやコマンドを問わず適用される。トークンの権限は引き続き GitHub 側で絞る。
macOS の Git over SSH は別途動作確認が必要。

接続先を増やすときは `[permissions.restricted-workspace.network.domains]` に必要なホストだけを追加する。
**通信を止めるときは `[permissions.restricted-workspace.network]` の `enabled` を `false` にする。**
`enabled = true` のまま `features.network_proxy` だけを無効にすると接続先が制限されない。
端末側の上書きにも注意する（[公式の権限設定](https://developers.openai.com/codex/permissions/)）。

### 秘密ファイルの読み取り拒否

`claude-code/settings.json` の `deny` の `Read(...)` に対応する。片方を変えたらもう片方も見直す。

- 効くのはワークスペース（起動したリポジトリなど）の中だけ。`~/.ssh` などワークスペースの外は対象にしていない
- **`--sandbox`（`-s`）を付けるか、`~/.codex/config.toml` に `sandbox_mode` を書くと効かなくなる。**
  Codex が古い方式のサンドボックス設定に切り替え、権限プロファイルを使わなくなるため（`-s` は実測）
- Linux で守られるのは、ワークスペースの直下から20階層目まで（`glob_scan_max_depth`）。それより深い `.env` などは読めてしまう。
  上限を決めないと、Linux では `**` を使う指定ごとに警告が起動のたびに出る（実測）
- 承認してサンドボックスの外で実行したコマンドにも効かない
- 既定の権限が `:workspace` 相当になるので、`codex exec` もワークスペースへ書き込めるようになる。
  読み取り専用にしたいときは `-s read-only` を付ける（上のとおり読み取り拒否は外れる）
- Linux では bubblewrap が動かない環境だとセッションを始められない（実測。`init-ubuntu.zsh` が導入する）

## hooks.json

`/etc/codex/` のフックは管理者の設定として扱われ、`/hooks` での承認が要らない。

| イベント | 処理 |
| --- | --- |
| `SessionStart`（`startup`・`clear`・`compact`） | ルール本文と3つの層の索引を `cat` で出力する。標準出力がそのままコンテキストに入る |
| `SubagentStart` | 同上。新しいコンテキストで始まるサブエージェントには、親に渡したルールが届かないため（実測） |
| `SessionStart`（`startup`・`resume`） | `github-protection-check.zsh`。Claude Code と同じスクリプト（`claude-code/README.md`「既定ブランチの保護」） |
| `SessionStart`・`PostToolUse`・`Stop` | macOS で RunCat Neo の表示を更新する |

- `resume` でルールを出力しないのは、再開した会話の履歴に残っていて二重になるため
- `additionalContextLimit` を上げているのは、既定の約2,500トークンを超えると、
  途中を省いた抜粋に置き換わるため。ルールと索引の合計が10,000トークンに近づいたら見直す

### RunCat Neo（macOS）

`sync-agent-config` と常駐プロセスの再起動後、Codex で一度応答を完了させる。
RunCat Neo の Custom Metrics に `~/.codex/runcat-metrics.json` を指定する。
Claude Code の JSON とは別ファイルなので、両方を登録できる。

フックの `transcript_path` からログを末尾順に読み、最後に更新したセッションの値を表示する。
コンテキスト使用率は直近のトークン数をコンテキスト上限で割った概算。
5時間・週間の利用率とリセットまでの時間はログにある場合だけ表示し、次の更新まで固定される。
新規セッションで使用量がまだ無い場合や読み取り失敗時は前回の JSON を残す。
ログ形式は[フックの安定した仕様に含まれない](https://developers.openai.com/codex/hooks/)ため、
更新が止まったら `turn_context` と `token_count` の形式を確認する。

## rules/command-policy.rules

旧名の `dotfiles.rules` は、新しいルールと内容が一致するときだけ同期時にバックアップへ移す。
内容が異なる場合は両方が有効なまま残るので、警告が出たら差分を確認する。

`claude-code/settings.json` の `deny`（`forbidden`）と `ask`（`prompt`）の `Bash(...)` に対応する。
片方を変えたらもう片方も見直す。

- **先頭からの前方一致なので、`git push origin <branch> --force` は止められない。**
  既定ブランチを守るのは GitHub 側の ruleset の役目にしている
- **`codex exec` では、既定のままだと `prompt` のコマンドが確認なしで実行される**（実測）。サンドボックスは効くので、
  `.git` への書き込みが要る `git reset` などはそこで失敗する。
  実行前に拒否させたいときは `-c 'approval_policy="never"'` を付ける（実測）
- `dir=$(mktemp -d) && cd "$dir" && git reset` のような複合コマンドの中では、`prompt` に一致せず実行されることがある（実測）
- 変更したら次のコマンドで確かめる（`match` / `not_match` の例も読み込み時に検証される）

```sh
codex execpolicy check --pretty --rules codex/rules/command-policy.rules -- git push --force
```
