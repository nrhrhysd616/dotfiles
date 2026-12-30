# nrhrhysd616/dotfiles

macOSとUbuntuの開発環境をセットアップするための、個人用のdotfilesです。
シェル・Git・エディタ・コーディングエージェントの設定をこのリポジトリで管理し、基本的にはシンボリックリンクで配置します。

## 環境構築

OSごとに手順書を分けています。そのOSでだけ使うコマンドの使い方も、それぞれの手順書に載せています。

| OS | 用途 | 手順書 |
| --- | --- | --- |
| macOS | 普段使いの開発マシン | [docs/mac.md](docs/mac.md) |
| Ubuntu | macOSからSSHで入って使う、コーディングエージェント用の開発環境 | [docs/ubuntu.md](docs/ubuntu.md) |

## 両方のOSに共通の仕組み

### シークレット検査（gitleaks）

[gitleaks](https://gitleaks.io/)で、APIキーやトークンがコミットに混ざるのを機械的に止めています。

`.gitignore`やClaude Codeの`deny`設定が防げるのは「特定のファイル名・パス」だけで、
ソースコードにベタ書きされた値の中身までは見ていません。gitleaksがその穴を埋めます。
署名鍵はタッチやパスフレーズ無しで使えるように作ってあり（macOSは[Secure Enclaveの鍵を`-t none`で](docs/mac.md#コミット署名とssh認証secure-enclave)、
Ubuntuは[パスフレーズ無しのed25519鍵](docs/ubuntu.md#コミット署名ed25519)）、コーディングエージェントが無人でコミット・pushできます。
人間のレビューを挟まずに履歴が公開へ流れる経路がある以上、検査は仕組みとして持たせておく必要があります。

検査は2箇所で走ります。

| どこで | 何を見るか | すり抜けられるか |
| --- | --- | --- |
| ローカルのpre-commitフック | ステージ済みの差分 | `--no-verify`で飛ばせる |
| GitHub Actions（`.github/workflows/gitleaks.yml`） | プルリクエストの差分 | 飛ばせない |

CIをプルリクエストだけに絞っているのは、pushでも走らせると同じコミットを二度検査することになり、
かといってmainへのpushに絞ると検出がマージ後になって遅いためです。マージ前に止めるのが目的なので、
**mainへ直接pushした場合はCIが走りません**（その場合の防壁はローカルのフックだけになります）。

#### このマシンの全リポジトリで効く

フックの実体は`git/hooks/pre-commit`で、`init-mac.zsh`・`init-ubuntu.zsh`が`~/.git-hooks`へ
ディレクトリごとシンボリックリンクを張ります。`git/.gitconfig`の`core.hooksPath`が
そこを指しているため、dotfilesに限らず**このマシンの全ローカルリポジトリ**で
コミット前の検査が走ります。

`core.hooksPath`はpathnameとして扱われるため`~/`が展開されます
（`gpg.ssh.program`は展開されず絶対パスが要る。同じgitconfigでも扱いが違う点に注意）。
実際の解決先は次のコマンドで確認できます。

```zsh
git rev-parse --git-path hooks
# /Users/<user>/.git-hooks
```

**効かないケースが2つあります。**

- 各リポジトリの`.git/hooks`は無効化されます。`core.hooksPath`は探索先を丸ごと差し替えるためです
- husky・lefthookを使うプロジェクトでは走りません。これらはリポジトリ側で`core.hooksPath`を
  設定するので、local設定がglobal設定に優先します。そこでの最後の砦はそのプロジェクトのCIになります

gitleaksが入っていない端末では、警告だけ出してコミットは通します。
dotfilesを適用していないマシンでコミットが一切できなくなるのを避けるためです。

**既存の端末では`init-mac.zsh`（Ubuntuでは`init-ubuntu.zsh`）を再実行してください。** gitleaks本体のインストールと
`~/.git-hooks`のリンクはそこで行われます。`git/.gitconfig`はシンボリックリンクなので
pullした時点で`core.hooksPath`は効きますが、リンク先が無い間はフックが存在しない扱いになり、
**警告も出ないまま検査だけが走らない状態**になります。次のコマンドで確認できます。

```zsh
ls -l ~/.git-hooks && gitleaks version
```

#### 検出されたとき

コミットが中断され、検出したファイル・行・ルールIDが表示されます。
値そのものは`--redact`でマスクされるため、端末やログに秘密は残りません。

```txt
Finding:     token = REDACTED
RuleID:      github-pat
File:        example.txt
Line:        1
Fingerprint: example.txt:github-pat:1
```

本物のシークレットなら、混入した箇所を消してからコミットし直します。
誤検知だった場合の逃がし方は3つあります。

| 方法 | 書き方 | 効く範囲 |
| --- | --- | --- |
| インラインコメント | 検出された行の末尾に`gitleaks:allow` | その1行 |
| `.gitleaksignore` | 表示された`Fingerprint`の値を1行書く | その検出1件 |
| `.gitleaks.toml` | `[[rules.allowlists]]`にパスや正規表現を書く | パターン全体 |

いずれもリポジトリのルートに置き、CIとローカルの両方で効きます。

### コーディングエージェントの設定共有

Claude CodeとCodexに、同じルール・ナレッジ・スキルを全端末で共有させています。
実体は`agents/`配下の1箇所だけで、`init-mac.zsh`・`init-ubuntu.zsh`が両エージェントの探索先へシンボリックリンクを張ります
（この処理は両スクリプトが共有する`init-common.zsh`にあります）。
エージェント固有の設定は[claude-code/](claude-code/README.md)と[codex/](codex/README.md)に分けています。

#### 3つの置き場

用途によって置き場を分けます。判断基準は「毎セッション必ず効かせたいか」です。

| 置き場 | 何を置くか | 読み込まれ方 |
| --- | --- | --- |
| `agents/rules/` | 短い恒久的な行動ルール | 毎セッション全文 |
| `agents/knowledge/` | 参照用の長いナレッジ | **索引だけ**。本文は必要になったときだけ読まれる |
| `agents/skills/` | 手順・ワークフロー | 名前と説明だけ。本文は起動時 |

`rules/`は全文が毎回コンテキストに乗るので、長い解説やたまにしか要らない知識は`knowledge/`へ置きます。
索引に書く1行には「いつ読むか」を必ず含めます。書名だけでは呼び出されません。

#### 3つの公開範囲

**このリポジトリはpublicです。** 業務・個人固有のナレッジは別のprivateリポジトリに置きます。

| 層 | 実体 | 端末間同期 |
| --- | --- | --- |
| shared | このリポジトリ | される |
| private | `agent-knowledge-private`（privateリポジトリ） | される |
| local | `~/.agents/knowledge-local/` | されない |

`local`層をリポジトリの外に置いているのは、publicリポジトリで`git clean -xdf`を打ったときに
業務ナレッジを巻き添えで消さないためです。

スキルは2つの層のものを1つの並びに混ぜるため、ディレクトリ全体ではなく**スキルごとに**
`~/.claude/skills/<name>`と`~/.agents/skills/<name>`へリンクします。

新しい端末では初期化スクリプトが`agent-knowledge-private`を`ghq get`しますが、
アクセスできない場合は警告を出して`private`層を空のままにし、初期化は続行します。

#### private層の編集

`private`層の実体は、ghqの配置規則に従い`$(ghq root)/github.com/nrhrhysd616/agent-knowledge-private`にあります。
`~/.agents/knowledge/private`などはそこへのシンボリックリンクです。
Claude Codeはリンク先の実パスでも権限を判定するため、このリポジトリで起動したセッションからは、
そのままでは作業ディレクトリ外として扱われ、読み書きのたびに確認が出ます。

このリポジトリのセッションから確認なしで読み書きするには、`.claude/settings.local.json`に
private側のリポジトリを追加の作業ディレクトリとして登録します。

```json
{
  "permissions": {
    "additionalDirectories": [
      "<ghq rootの絶対パス>/github.com/nrhrhysd616/agent-knowledge-private"
    ]
  }
}
```

- 端末ごとに手で作るファイルです。`git/.gitignore_global`で除外しているので追跡されません。
  共有する`.claude/settings.json`に書かないのは、端末固有の絶対パスになるためです
  （`~`や相対パスが使えるかは公式ドキュメントに記載がありません）
- ファイルを保存すると起動中のセッションにも反映されます（v2.1.341で実測）。
  一時的に足すだけなら`/add-dir <上記のパス>`でも足ります
- privateリポジトリへの変更は、このリポジトリとは別にcommit・pushが必要です。
  数行の記録が多いため、PRを作らず`main`へ直接pushします（rulesetでは`main`の削除と強制pushだけを禁止しています）

#### 追加・更新

エージェントに「これを覚えて」「今後は〜して」と頼むと、`knowledge`スキルが起動して
層と置き場を判定し、索引への追記まで行います。`shared`へ書く前に組織名・ホスト名・
認証情報が混ざっていないか確認する手順が入っています。

報告が分かりにくいときは「分かりにくい」「これはどういう意味？」と伝えると、`output-feedback`スキルが
原因の候補を示して書き直し、語句の知識と不満の履歴をprivateリポジトリに記録します。
自動で起動しないときは、Claude Codeは`/output-feedback`、Codexは`$output-feedback`で呼び出します。

**変更をpushしないと他の端末には反映されません。** 他の端末では`git pull`してから次のコマンドを実行します。
リポジトリが`origin/main`より遅れていると、zshの起動時に警告と実行するコマンドが表示されます
（確認は5分に1回までです。ログイン時は最大3秒だけ確認の完了を待ちます。
ログインシェル以外や、3秒で終わらなかったときは、次にzshを開いたときに表示されます）。

```zsh
sync-agent-config
```

エージェントの設定だけを配置し直すコマンドです。初期化スクリプトと違い、パッケージの更新などはしません。
sudoのパスワードを聞かれるのは、`/etc/codex/`の内容が変わったときだけです。
`private`層の変更を取り込むときは、`agent-knowledge-private`も先に`git pull`しておきます。

このコマンド自体は初期化スクリプトがリンクします。まだ無い端末では、初回だけ
`zsh bin/sync-agent-config`をリポジトリのルートで実行しても同じです。

#### 2つのエージェントの違い

同じ内容が両方に届きますが、届け方が違います。

| | Claude Code | Codex |
| --- | --- | --- |
| スキル置き場 | `~/.claude/skills/` | `~/.agents/skills/` |
| グローバル指示 | `~/.claude/CLAUDE.md` | `~/.codex/AGENTS.md` |
| ルール本文 | `~/.claude/rules/**/*.md`を自動で読む | `/etc/codex/hooks.json`のフックが出力する |
| ナレッジの索引 | `CLAUDE.md`の`@path`によるimport | 同上（Codexにimportは無い） |
| プロジェクトの指示 | `CLAUDE.md`（無ければ`AGENTS.md`） | `AGENTS.md`（無ければ`CLAUDE.md`。`/etc/codex/config.toml`で指定） |
| 禁止・確認するコマンド | `settings.json`の`permissions` | `/etc/codex/rules/command-policy.rules` |
| 秘密ファイルの読み取り拒否 | 同上 | `/etc/codex/config.toml`の権限プロファイル |

#### Codexに切り替える

1. 初回だけログインする

    ```zsh
    codex login                # ブラウザのある端末
    codex login --device-auth  # ブラウザの無い端末（SSH先のUbuntuなど）
    ```

2. プロジェクトのディレクトリで、`claude`の代わりに`codex`を起動する
3. スキルは`/<name>`ではなく`$<name>`で呼ぶ（依頼の内容に合えば自動でも起動する）

次のものは引き継がれません。

- 会話の履歴と、Claude Codeのauto memory（`~/.claude/projects/`）
- `permissions`の`allow`とauto mode。Codexはサンドボックスの中なら確認なしで実行し、外に出るときに確認する
- モデルと推論の深さ、ステータスライン、iTerm2連携のフック、プラグイン
- プロジェクトの`.claude/`にある設定・フック・スキル

安全設定は同じ範囲を完全には覆いません。`git push origin <branch> --force`のように後ろに付くオプションは止められず、
`codex --sandbox ...`で起動すると秘密ファイルの読み取り拒否が外れます。詳しくは[codex/README.md](codex/README.md)を参照してください。

### miseの使い方

[mise](https://mise.jdx.dev/)は複数の言語のバージョン管理ツールです。Python、Node.js、pnpm、Bun、Go、Ruby、Terraformをmiseで管理しています。

- **インストール済みツールの確認**

  ```zsh
  mise list
  ```

- **利用可能なバージョンの確認**

  ```zsh
  mise ls-remote python
  mise ls-remote node
  ```

- **グローバルバージョンの変更**

  ```zsh
  # 特定バージョンを指定
  mise use -g python@3.12
  mise use -g node@20
  
  # 最新版にアップデート
  mise use -g python@latest
  mise use -g node@lts
  ```

- **プロジェクトごとのバージョン指定**

  ```zsh
  # プロジェクトディレクトリで実行
  cd /path/to/project
  mise use python@3.11  # mise.tomlが生成される
  mise use ruby@3.3     # プロジェクトのRubyを固定したい場合
  ```

  グローバルは`latest`で運用しているため、バージョンを固定したいプロジェクトはこの方法で指定する

- **rbenv・nodenv由来のバージョンファイルについて**

  miseは`.ruby-version`や`.node-version`を**デフォルトでは読まない**  
  これらが置いてあるプロジェクトでもグローバルのバージョンが使われるため、
  尊重させたい場合はツールごとに有効化する

  ```zsh
  mise settings add idiomatic_version_file_enable_tools ruby
  ```

- **現在のバージョン確認**

  ```zsh
  python --version
  node --version
  bun --version
  ```
