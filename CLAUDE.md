# CLAUDE.md

## リポジトリ概要

macOSとUbuntuの開発環境のセットアップを管理する個人用dotfilesリポジトリ。
シェル・Git・エディタ・コーディングエージェントの設定を中央管理し、基本的にはシンボリックリンクで配置する。

人間向けの手順と各仕組みの背景は、OS別の手順書（`docs/mac.md`・`docs/ubuntu.md`）と、
両OSに共通の仕組みを書いたルートの`README.md`にある。
ここには編集時に守ることだけを書く。

## 編集時のルール

### 全般

- **リンク先ではなく、このリポジトリ内のソースファイルを編集する**
- **このリポジトリはpublic。** 業務・個人固有のナレッジは`agent-knowledge-private`に置く。
  どちらに書くかは`agents/skills/knowledge/SKILL.md`の手順で判定する
- Claude CodeとCodexの共有設定は`agents/`配下にある。両エージェントの読み込み方の違いは
  `agents/README.md`と`agents/knowledge/agent-instruction-loading.md`を参照
- 実装上の判断の理由は、`init-mac.zsh`・`init-ubuntu.zsh`などのコードの横にコメントで書いてある。
  変更する前に該当箇所のコメントを読む

### パッケージマネージャーの使い分け

新しいツールを足すときは次の優先順位で選ぶ。

1. **Homebrew**：基盤的なCLIツール全般、GUIアプリ、フォント
2. **mise**：言語ランタイムと、プロジェクトごとにバージョンを切り替えたいCLIツール（Terraformなど）
3. **SDKMAN**：Java専用（上の優先順位とは独立）

- Nixは使わない（ストアパスが更新のたびに変わり、絶対パスを要求する設定で破綻したため撤廃した）
- CocoaPodsはグローバルに入れない（プロジェクトの`Gemfile`で固定する）
- 導入済みかどうかの判定方法（`brew list`・`mise which`）には理由がある。`init-mac.zsh`のコメントを参照

Ubuntuでは次の優先順位で選ぶ（Homebrewは使わない）。

1. **Ubuntuのarchive（apt）**
2. **開発元のaptリポジトリ**：archiveに無い、または古すぎるもの（gh・mise・Docker など）
3. **mise**：言語ランタイムと、aptで手に入らない単体バイナリのツール（ghq・gitleaks）
4. **開発元の公式インストーラ**：Claude Code・Codex・AWS CLI など

- インストーラが`~/.zshrc`へ追記しないようにする（`~/.zshrc`はこのリポジトリへのリンク）。
  手段は`init-ubuntu.zsh`のコメントを参照

### コミット署名・シークレット検査

背景はそれぞれ`docs/mac.md`の「コミット署名とSSH認証（Secure Enclave）」節・`docs/ubuntu.md`の「コミット署名（ed25519）」節と
`README.md`の「シークレット検査（gitleaks）」節にある。

- `git/allowed_signers`の古い鍵の行は消さない（消すと過去のコミットが検証できなくなる）
- `gpg.ssh.program`と`user.signingkey`は`~/.gitconfig.user.local`に絶対パスで書く
  （gitがチルダを展開しないため、共有する`git/.gitconfig`には書けない）
- Ubuntuの鍵は署名専用。GitHubの認証鍵として登録する処理を足さない
  （Ubuntuからの通信は権限を絞ったfine-grained tokenで行う方針のため）
- 端末ごとの設定（`credential.helper`など）は`~/.gitconfig.user.local`へ書く。
  `gh auth setup-git`のように`~/.gitconfig`を書き換えるコマンドは使わない（リンク先のリポジトリが変わる）
- `git/hooks/`は`core.hooksPath`経由で全ローカルリポジトリに効く。範囲を絞らない

### 自作コマンド（`bin/`）の命名

- 特定のプラットフォーム・条件でしか動かないなら、名前にその範囲を含める（macOS専用なら`mac-`）
- ラッパーは対象の名前をそのまま使う（`ssh-keygen`のラッパーは`mac-ssh-keygen`）
- `gen-`のように単一の目的を表す名前なら、サブコマンドではなくフラグ（`--status`など）にする
- プレフィックスの無い汎用名を名乗るなら、その範囲で実際に動かす（`copy`はLinux・WSLでも動く）

## 初期化スクリプト（`init-mac.zsh`・`init-ubuntu.zsh`）

新規環境を一括でセットアップする。再実行しても安全な（冪等な）作りを保つ。
パッケージ導入 → 設定ファイルのシンボリックリンク → SSH・署名鍵 → システム設定、の順に進む。
具体的な処理はスクリプト本体を読むこと。

| ファイル | 役割 |
| --- | --- |
| `init-mac.zsh` | macOS専用の手順（Homebrew、GUIアプリの設定、Secure Enclave、defaults） |
| `init-ubuntu.zsh` | Ubuntu専用の手順（apt、sshdのドロップイン、ed25519の署名鍵）。ヘッドレス前提 |
| `init-common.zsh` | 両方が`source`する共通部品（出力ヘルパー、`link_config`、mise・Java・Git・エージェント設定） |

- 両OSで同じふるまいをする処理は`init-common.zsh`に置き、片方にだけ書き足さない
- 設定ファイルを足したら、リンクを張る処理もここに足す
- 外部の状態に依存する処理（privateリポジトリの取得など）は、失敗しても初期化全体を止めない
- Ubuntuのsshd設定は、締め出しを防ぐ順序（鍵の確認 → `sshd -t`での検証 → 失敗したら元に戻す）を崩さない

## 構成から読み取れない約束事

各ディレクトリの中身は`ls`と各`README.md`で分かる。ここにはファイルを見ても分からないことだけを書く。

- `aws/`・`sshd/`・`claude-code/managed-settings.d/`・`codex/`はsymlinkではなくコピーで配置する（`aws/`はアカウント固有の値を含むため）
- `claude-code/settings.json`の`deny`・`ask`は`codex/config.toml`・`codex/rules/command-policy.rules`と対応する。片方を変えたらもう片方も見直す
- `claude-code/settings.json`は両OSで共有する。特定の端末だけで効かせる設定は`claude-code/managed-settings.d/`に置く
- `sshd/sshd_config`はmacOS用、`sshd/ubuntu/`はUbuntu用のドロップイン。
  `ssh/config`はmacOS専用（Ubuntuは GitHub と SSH で通信しないため、対応するファイルを置かない）
- `vscode/settings.json`はVSCode Insiders・Cursorと共有する。`cursor/`・`vscode-insiders/`には`keybindings.json`しか置かない
- `zed/keymap.json`は`vscode/keybindings.json`の独自キーを移植したもの。片方を変えたらもう片方も見直す
- `code-server/`は拡張機能に依存しない設定のみで構成する
- Ubuntuの`~/.local/bin/gh`は`bin/gh-owner-token`へのリンクで、本物のghを包むラッパー
  （持ち主ごとにトークンを切り替える）。gitのcredential helperもこれを指すので、本物のghを直接指す設定を足さない
- `.claude/`は`settings.json`のみ追跡する（planファイルはgit管理外）
