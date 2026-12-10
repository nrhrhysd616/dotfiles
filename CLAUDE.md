# CLAUDE.md

## リポジトリ概要

macOS開発環境のセットアップを管理する個人用dotfilesリポジトリ。
シェル・Git・エディタ・コーディングエージェントの設定を中央管理し、基本的にはシンボリックリンクで配置する。

人間向けの手順と各仕組みの背景はルートの`README.md`にある。
ここには編集時に守ることだけを書く。

## 編集時のルール

### 全般

- **リンク先ではなく、このリポジトリ内のソースファイルを編集する**
- **このリポジトリはpublic。** 業務・個人固有のナレッジは`agent-knowledge-private`に置く。
  どちらに書くかは`agents/skills/knowledge/SKILL.md`の手順で判定する
- Claude CodeとCodexの共有設定は`agents/`配下にある。両エージェントの読み込み方の違いは
  `agents/README.md`と`agents/knowledge/agent-instruction-loading.md`を参照
- 実装上の判断の理由は、`init-mac.zsh`などのコードの横にコメントで書いてある。
  変更する前に該当箇所のコメントを読む

### パッケージマネージャーの使い分け

新しいツールを足すときは次の優先順位で選ぶ。

1. **Homebrew**：基盤的なCLIツール全般、GUIアプリ、フォント
2. **mise**：言語ランタイムと、プロジェクトごとにバージョンを切り替えたいCLIツール（Terraformなど）
3. **SDKMAN**：Java専用（上の優先順位とは独立）

- Nixは使わない（ストアパスが更新のたびに変わり、絶対パスを要求する設定で破綻したため撤廃した）
- CocoaPodsはグローバルに入れない（プロジェクトの`Gemfile`で固定する）
- 導入済みかどうかの判定方法（`brew list`・`mise which`）には理由がある。`init-mac.zsh`のコメントを参照

### コミット署名・シークレット検査

背景はそれぞれ`README.md`の「コミット署名とSSH認証（Secure Enclave）」節と「シークレット検査（gitleaks）」節にある。

- `git/allowed_signers`の古い鍵の行は消さない（消すと過去のコミットが検証できなくなる）
- `gpg.ssh.program`と`user.signingkey`は`~/.gitconfig.user.local`に絶対パスで書く
  （gitがチルダを展開しないため、共有する`git/.gitconfig`には書けない）
- `git/hooks/`は`core.hooksPath`経由で全ローカルリポジトリに効く。範囲を絞らない

### 自作コマンド（`bin/`）の命名

- 特定のプラットフォーム・条件でしか動かないなら、名前にその範囲を含める（macOS専用なら`mac-`）
- ラッパーは対象の名前をそのまま使う（`ssh-keygen`のラッパーは`mac-ssh-keygen`）
- `gen-`のように単一の目的を表す名前なら、サブコマンドではなくフラグ（`--status`など）にする
- プレフィックスの無い汎用名を名乗るなら、その範囲で実際に動かす（`copy`はLinux・WSLでも動く）

## 初期化スクリプト（`init-mac.zsh`）

新規macOS環境を一括でセットアップする。macOS専用で、再実行しても安全な（冪等な）作りを保つ。
パッケージ導入 → 設定ファイルのシンボリックリンク → SSH・署名鍵 → macOSシステム設定、の順に進む。
具体的な処理はスクリプト本体を読むこと。

- 設定ファイルを足したら、リンクを張る処理もここに足す
- 外部の状態に依存する処理（privateリポジトリの取得など）は、失敗しても初期化全体を止めない

## ディレクトリ構成

| ディレクトリ | 説明 |
| --- | --- |
| `.claude/` | このリポジトリ用のClaude Code設定（`settings.json`のみ追跡） |
| `.github/` | GitHub Actions（`gitleaks.yml`：プルリクエストごとのシークレット検査） |
| `agents/` | Claude CodeとCodexで共有するルール・ナレッジ・スキル。詳細は`agents/README.md` |
| `aws/` | AWS CLI設定のテンプレート。アカウント固有の値を含むためsymlinkではなくコピーで配置する |
| `bin/` | 自作コマンド。`~/.local/bin/`へリンクされる |
| `claude-code/` | Claude Code固有のユーザー設定（`CLAUDE.md`・`settings.json`・`statusline.sh`・`hooks/`）。各キーの意図は`claude-code/README.md` |
| `code-server/` | code-serverのユーザー設定。拡張機能に依存しない設定のみで構成する |
| `cursor/` | Cursorの`keybindings.json`（`settings.json`は`vscode/`のものを共有） |
| `git/` | Git設定、全端末の署名検証用公開鍵（`allowed_signers`）、全リポジトリ共通のgitフック（`hooks/`） |
| `iterm2/` | iTerm2の設定・プロファイル・カラースキーム |
| `java/` | Javaコードフォーマッター設定（Google Styleベース） |
| `markdownlint/` | markdownlint拡張のユーザー共通ルール（`~/.markdownlint.jsonc`へリンク） |
| `ssh/` | SSHクライアント設定と`authorized_keys` |
| `sshd/` | SSHサーバー設定（コピーで配置する） |
| `vscode/` | VSCodeの設定（`settings.json`はVSCode Insiders・Cursorと共有） |
| `vscode-insiders/` | VSCode Insidersの`keybindings.json` |
| `zed/` | Zedの設定（`keymap.json`は`vscode/keybindings.json`の独自キーを移植したもの） |
| `zsh/` | Zshの設定（`.zshrc`） |
