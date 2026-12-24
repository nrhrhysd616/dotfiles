# nrhrhysd616/dotfiles

## macOS環境構築

### シェル環境構築

1. 以下のアプリケーションをインストール&一度起動しておく

    - [VSCode](https://code.visualstudio.com/download)
    - [VSCode Insiders](https://code.visualstudio.com/insiders/)
    - [Cursor](https://www.cursor.com/ja)
    - [Zed](https://zed.dev/download)
    - [Tailscale](https://tailscale.com/download)

2. 以下のZshコマンドを順番に実行

    ```zsh
    $git clone git@github.com:nrhrhysd616/dotfiles.git
    $chmod 744 dotfiles/init-mac.zsh
    $zsh dotfiles/init-mac.zsh
    ```

3. iTerm2の設定を反映

    iTerm2を起動しメニューの「Settings...」から以下を設定  
    General -> Settings -> Import All Settings And Data...を選択  
    `dotfiles/iterm2/iTerm2-all-settings.itermexport`のファイルを選択してインポート

4. `.gitconfig.user.local`ファイルを編集

    - name: アルファベットフルネーム
    - email: Githubで利用しているメールアドレス

    `user.signingkey`と`gpg.ssh.program`は端末ごとに絶対パスが変わるため、
    次の手順の`gen-mac-git-signkey`が書き込む（手で設定しない）

5. コミット署名用の鍵をSecure Enclaveに用意する

    `init-mac.zsh`が既に一度実行しているが、手順4でメールアドレスを設定した後に
    もう一度実行して、GitHubへの鍵登録と署名者リストへの追記まで済ませる

    ```zsh
    gen-mac-git-signkey
    ```

    `gh`のトークンに鍵登録用のスコープが無い場合は案内が出るので、追加してから再実行する

    ```zsh
    gh auth refresh -h github.com -s admin:ssh_signing_key,admin:public_key
    gen-mac-git-signkey
    ```

    この端末の公開鍵が`git/allowed_signers`へ追記されるので、commitしてpushする  
    そうすると他の端末でもこの端末が作った署名を検証できるようになる

    仕組みと運用は後述の[コミット署名とSSH認証（Secure Enclave）](#コミット署名とssh認証secure-enclave)を参照

6. sshdを再起動して設定を反映する

    ```zsh
    sudo launchctl stop com.openssh.sshd
    sudo launchctl start com.openssh.sshd
    ```

7. VSCodeのClineのCustom Instructionsを手動で設定する

    現状設定のエクスポートなどができず、`settings.json`ファイルでの外出しも不可能なため手動

8. Tailscaleにサインインし、tailnetのHTTPS証明書を有効化する

    後述の`csctl`コマンドを使う場合のみ必要

    ```zsh
    tailscale up
    ```

    サインイン後、管理コンソールの[DNS設定](https://login.tailscale.com/admin/dns)で
    「HTTPS Certificates」を**Enable HTTPS**にする  
    これを有効にしないと`tailscale cert`が証明書を発行できず、`csctl`が起動に失敗する

    サインインさえ済ませておけば接続は切っておいてよい  
    `csctl`が必要なときだけ自動で接続し、使い終わったら自動で切断する

9. AWS CLIの認証設定

    `aws/config`からコピーされた`~/.aws/config`を編集し、`login_session`にIAMユーザーのARNを設定する

    ```ini
    [default]
      login_session = arn:aws:iam::<account-id>:user/<iam-user-name>
      region = ap-northeast-1
    ```

    認証は`aws login`で行う（AWS CLI 2.32.0以降が必要）  
    ブラウザでコンソールにサインインすると一時クレデンシャルが`~/.aws/login/cache`に発行される  
    有効期限は最長12時間で、その間15分ごとに自動更新される

    ```zsh
    aws login
    aws sts get-caller-identity  # ARNを確認
    ```

    この方式では**長期のアクセスキーを一切作らない**ため、`~/.aws/credentials`は存在しない

    サインインには**MFAを設定したIAMユーザー**を使うこと  
    ルートユーザーはアカウント解約・支払い情報の変更などルート専用の操作にのみ使い、
    日常の操作やCLIからは使わない

### コミット署名とSSH認証（Secure Enclave）

コミット署名とGitHubへのSSH認証には、macOSのSecure Enclave内に作った鍵を使います。
秘密鍵はハードウェアから取り出せず、`sc_auth create-ctk-identity -t none`で作るため
署名のたびに生体認証を求められません。コミット1回あたり0.1秒程度で、
Claude等のコーディングエージェントに無人で作業させても承認待ちで止まりません。

| 要素 | 役割 |
| --- | --- |
| `bin/gen-mac-git-signkey` | 鍵の生成、GitHubへの登録、gitconfigへの反映、状態確認 |
| `bin/mac-ssh-keygen` | gitが署名時に呼ぶssh-keygenラッパー（Secure Enclaveのプロバイダを渡す） |
| `git/allowed_signers` | 全端末の公開鍵を集めた署名者リスト（`git log --show-signature`用） |
| `ssh/config` | GitHubへの認証にSecure Enclaveの鍵を使う設定 |
| `~/.ssh/id_git_sign` | ハードウェア内の鍵を指すハンドル（秘密鍵そのものではない） |

- **鍵は端末ごとに別になる**

  Secure Enclaveの秘密鍵はエクスポートできないため、`~/.ssh/id_git_sign`を他の端末へ
  コピーしても機能しません。端末ごとに鍵を作り、GitHubには端末ごとに署名キーと
  認証キーを登録します。鍵のパスとgitconfigの構造は全端末で同じなので、
  運用上の違いは出ません

- **状態を確認する**

  ```zsh
  gen-mac-git-signkey --status
  ```

  鍵、証明書の残り有効期間、gitconfigの設定値、GitHubへの登録状況、署名テストの結果が出ます

- **鍵を作り直す**

  ```zsh
  gen-mac-git-signkey --recreate
  ```

  `sc_auth`が発行する自己署名証明書の有効期間は**1年**しかないため、期限が近づいたら
  作り直します（`--status`が残り90日を切ると警告します）

  作り直したあとも、GitHub上の古い鍵と`git/allowed_signers`の古い行は消さないこと  
  消すとその鍵で署名した過去のコミットが`Unverified`になります

- **1Passwordの署名に戻す**

  旧鍵と`op-ssh-sign`は残してあるので、`~/.gitconfig.user.local`と`~/.ssh/config`を戻せば復帰できます

  ```zsh
  git config --file ~/.gitconfig.user.local gpg.ssh.program "/Applications/1Password.app/Contents/MacOS/op-ssh-sign"
  git config --file ~/.gitconfig.user.local user.signingkey "<1Passwordに入れている公開鍵の文字列>"
  # ~/.ssh/config は init-mac.zsh が作ったバックアップ（config.bak.<timestamp>）から復元する
  ```

- **VSCodeなどGUIから操作したときに出るプロンプトについて**

  FIDO鍵は署名・認証の直前に`Confirm user presence for key ...`という**通知**を出します。
  標準エラーが端末ならそこへ1行出るだけですが、端末でない場合OpenSSHは`SSH_ASKPASS`の
  プログラムを起動してこれを表示しようとします。VSCodeやcode-serverは`SSH_ASKPASS`を
  自前の入力ボックスに設定しているため、答える必要のない通知が毎回プロンプトとして現れます
  （VSCodeがメッセージをパスワード要求として解釈するので`"key" has fingerprint ""`のような
  崩れた表示になります）

  `-t none`で作った鍵はSecure Enclaveが即座に応答するので確認する相手はいません。
  `git/.gitconfig`の`core.sshCommand`（fetch/push用）と`bin/mac-ssh-keygen`（署名用）の
  両方で`SSH_ASKPASS_REQUIRE=never`を設定して抑止しています。
  手動の`ssh`コマンドには影響しないため、新しいホストの鍵確認は従来どおりできます

- **セキュリティ上の前提**

  秘密鍵は取り出せませんが、`-t none`で作った鍵は**その端末で動くプロセスなら誰でも署名に使えます**。
  端末そのものが乗っ取られた場合は署名を偽造されうるので、そこは端末の安全性に依存します

### シークレット検査（gitleaks）

[gitleaks](https://gitleaks.io/)で、APIキーやトークンがコミットに混ざるのを機械的に止めています。

`.gitignore`やClaude Codeの`deny`設定が防げるのは「特定のファイル名・パス」だけで、
ソースコードにベタ書きされた値の中身までは見ていません。gitleaksがその穴を埋めます。
前述のとおり署名鍵は`-t none`で作ってあり、コーディングエージェントが無人でコミット・pushできます。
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
- privateリポジトリへの変更は、このリポジトリとは別にcommit・pushが必要です

#### 追加・更新

エージェントに「これを覚えて」「今後は〜して」と頼むと、`knowledge`スキルが起動して
層と置き場を判定し、索引への追記まで行います。`shared`へ書く前に組織名・ホスト名・
認証情報が混ざっていないか確認する手順が入っています。

**変更をpushしないと他の端末には反映されません。**

#### 2つのエージェントの違い

スキルは形式が同一なので実体を共有できますが、ルールの自動ロードは仕組みが異なります。

| | Claude Code | Codex |
| --- | --- | --- |
| スキル置き場 | `~/.claude/skills/` | `~/.agents/skills/` |
| グローバル指示 | `~/.claude/CLAUDE.md` + `~/.claude/rules/**/*.md` | `~/.codex/AGENTS.md` 1ファイルのみ |
| ファイル分割 | `@path`によるimport | **できない** |

Codexはimport機構を持たないため、`AGENTS.md`には「置き場の地図」だけを書き、
ルール本文はコマンドを明示してその場で読ませています。
Claude Codeがrulesを自動ロードするのに対し、Codexでは指示に留まるぶん遵守率は落ちます。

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

### CocoaPodsの使い方（iOSプロジェクト）

CocoaPodsは**グローバルにインストールせず**、プロジェクトの`Gemfile`でバージョンを固定します。  
プロジェクトごとに`pod`のバージョンがズレても衝突せず、`sudo gem install`も不要になるためです
（`init-mac.zsh`が用意するのはmise管理のRubyまで）。

- **Expoプロジェクト（`expo run:ios`）の場合**

  ルートに`Gemfile`を置くだけでよく、`pod`コマンドを自分で叩く必要はありません

  ```zsh
  cd /path/to/expo-project

  bundle init            # Gemfileを生成
  bundle add cocoapods   # GemfileとGemfile.lockにバージョンが記録される

  npx expo run:ios       # prebuildでios/を生成し、pod installまで自動実行される
  ```

  Expo CLIはgitルートまでの親ディレクトリから`Gemfile`を探し、`gem "cocoapods"`の記述があって
  `bundle exec pod --version`が通る場合に`bundle exec pod install`を使います  
  `Gemfile`が無い場合はPATH上の`pod`を探し、見つからなければ`sudo gem install cocoapods`を促してきます

  `Podfile`は`expo prebuild`が`ios/`の中に生成するため`pod init`は不要です  
  プロジェクトルートで`pod install`を実行すると`No 'Podfile' found`になります

- **Podfileを自分で管理するプロジェクトの場合**

  ```zsh
  cd /path/to/ios-project

  bundle init
  bundle add cocoapods

  bundle exec pod init      # Podfileを生成（.xcodeprojと同じ階層で実行）
  bundle exec pod install
  ```

  `Gemfile`・`Gemfile.lock`・`Podfile`・`Podfile.lock`をコミットする

- **既にGemfileがあるプロジェクト**

  ```zsh
  bundle install         # Gemfile.lockのバージョンでCocoaPodsが入る
  bundle exec pod install
  ```

- **gemの実体もプロジェクト配下に隔離する場合**

  上記だけでもバージョンは`Gemfile.lock`で固定されますが、gem自体はmise管理Rubyの共有gemディレクトリに入ります  
  完全に分けたい場合は次のように設定します

  ```zsh
  bundle config set --local path vendor/bundle  # .bundle/configが生成される
  bundle install
  echo "vendor/bundle" >> .gitignore
  ```

  `.bundle/config`はコミットしてよい（チーム全員が同じ配置になる）

**注意:**

- 手で`pod`を叩くときは`bundle exec`を付ける。グローバルに`pod`を入れていないため、
  素の`pod install`は`command not found`になる（バージョンを取り違えないための安全弁）
- Rubyのバージョンを固定したい場合は`mise use ruby@3.3`で`mise.toml`を生成する  
  miseは`.ruby-version`をデフォルトでは読まない（前述の[miseの使い方](#miseの使い方)を参照）
- 指定したバージョンにprecompiledバイナリが無いと、miseがソースビルドを行うため数分かかる  
  ビルドに必要な`openssl@3`と`libyaml`は`init-mac.zsh`が導入済み

### copyの使い方

`copy`はファイルや標準入力の内容をクリップボードへ入れるコマンドです。
`pbcopy < README.md`のようにリダイレクトを書き分けなくても、`copy README.md`とパスを渡すだけで済みます。

クリップボードへの書き込みには環境に応じたコマンドが選ばれます（macOSは`pbcopy`、Waylandは`wl-copy`、
X11は`xclip`か`xsel`、WSLは`clip.exe`）。特定のOS専用ではないため`mac-`のようなプレフィックスは付いていません。

- **ファイルをコピーする**

  ```zsh
  copy README.md              # 1つのファイル
  copy src/a.ts src/b.ts      # 複数指定すると連結される
  copy -H src/*.ts            # 各ファイルの前に "==> src/a.ts <==" の見出しを付ける
  ```

  複数のコードをAIやチャットへ貼るときは`-H`を付けると、貼った先でもファイルの境目が残ります。

- **コマンドの出力をコピーする**

  ```zsh
  git diff | copy             # 標準入力から読む
  copy - README.md < head.txt # "-" は標準入力を表す。ファイルと混ぜられる
  ```

- **その他**

  ```zsh
  copy -q README.md           # 完了行を出さない
  copy --help                 # 使い方
  ```

  コピーすると`✓ copied 42 lines, 1.2 KB from README.md`のように結果が1行出ます。
  この表示もエラーもすべて標準エラーへ出るため、標準出力を使うパイプは汚れません。

補足:

- 指定したパスは**すべて検査してから**書き込みます。`copy a.txt typo.txt`のように一部が読めない場合は
  何もコピーせずに終了するので、その時点のクリップボードは壊れません
- **空の入力は拒否します。** 差分の無い`git diff | copy`でクリップボードが黙って空になり、
  直前にコピーした内容を失うのを避けるためです（`pbcopy`はこの場合クリップボードを空にします）
- 貼り付け側のコマンドは用意していません。`paste`はPOSIX標準コマンド（`/usr/bin/paste`、複数ファイルの行を
  横に連結する）として実在し、`$HOME/.local/bin`がPATHの先頭にあるため、同名を置くと標準の`paste`を隠します。
  貼り付けは`pbpaste`を使ってください

### csctlの使い方

`csctl`は任意のプロジェクトディレクトリを[code-server](https://coder.com/docs/code-server)（ブラウザ版VS Code）として起動し、
Tailscale経由で公開するコマンドです。iPadなど同じtailnetに参加している端末のブラウザからプロジェクトを開けます。

各インスタンスはこのマシンのTailscale IPに直接バインドし、`tailscale cert`が発行した証明書でTLSを終端するため、
`https://<MagicDNS名>:<ポート>/`でアクセスできます。インターネットには一切公開されません。

- **起動して公開する**

  ```zsh
  # ディレクトリを指定するだけ（ポートは18080から空きを自動選択、インスタンス名はディレクトリ名）
  csctl start "$(ghq root)/github.com/nrhrhysd616/dotfiles"

  # カレントディレクトリを公開する
  csctl start

  # ポートと名前を明示する（複数プロジェクトを同時に公開できる）
  csctl start ~/work/api --port 18090 --name api
  ```

  起動に成功するとURLとパスワードが表示されます。パスワードは全インスタンス共通で、初回に自動生成されます。

- **一覧・状態・ログ**

  ```zsh
  csctl list             # 全インスタンスの一覧
  csctl status api       # 1つの詳細（URL、PID、ログの場所など）
  csctl logs -f api      # ログを追尾
  csctl url api          # URLだけを出力
  csctl open api         # ローカルのブラウザで開く
  ```

- **停止**

  ```zsh
  csctl stop api         # 名前で停止
  csctl stop 18090       # ポートで停止
  csctl stop all         # 全部停止
  csctl restart api      # 同じディレクトリ・ポートで再起動
  ```

- **その他**

  ```zsh
  csctl doctor           # 依存コマンドとTailscaleの状態を確認
  csctl password         # 共通パスワードを表示
  csctl password --reset # パスワードを再生成（再起動するまで既存インスタンスは旧パスワード）
  csctl cert             # TLS証明書の発行・更新
  csctl font install     # Fira Codeをcode-server自身から配信する（後述）
  csctl help             # 全コマンドのヘルプ
  ```

- **エディタ設定とテーマ**

  設定は`code-server/settings.json`で管理し、`csctl`が各インスタンスの
  `User/settings.json`からシンボリックリンクを張るため全インスタンスで共有される。
  code-server上で設定を変更するとリポジトリ側のファイルが直接書き換わる。

  `vscode/settings.json`（デスクトップ版）とは別ファイルにしている。ブラウザ版では
  拡張機能を入れ直す必要があり、外部アプリ連携も動かないため、
  **拡張機能に依存しない設定だけ**を持たせている。

  - テーマは組み込みの`Monokai`とアイコンテーマ`vs-seti`を使う（拡張機能不要）
  - Monokai Proを使いたい場合はcode-server上で拡張機能`monokai.theme-monokai-pro-vscode`を
    インストールし、`code-server/settings.json`の`workbench.colorTheme`を書き換える
  - 拡張機能は`~/.local/share/csctl/extensions`に置かれ**全インスタンスで共有**されるため、
    インストールは一度だけでよい

- **Fira Codeを全端末で使う**

  `editor.fontFamily`はブラウザが動いている端末のフォントを参照するため、
  Fira Codeが入っていないiPadなどでは効かずフォールバックされる。
  以下を実行するとcode-server自身がWebフォントとして配信するようになり、どの端末でも適用される。

  ```zsh
  csctl font install   # 有効化（実行後、起動中のインスタンスはrestartが必要）
  csctl font status    # 状態確認
  csctl font remove    # 元に戻す
  ```

  この処理はcode-server本体のCSSに`@font-face`を追記し、`~/Library/Fonts`のFira Codeを
  配信ディレクトリへコピーする。**code-serverを更新すると失われる**が、
  一度有効にしておけば次回の`csctl start`時に自動で貼り直される。

- **動作のカスタマイズ**

  | 環境変数 | 説明 |
  | --- | --- |
  | `CSCTL_PORT_START` | ポート自動選択の開始番号（既定: 18080、そこから20個スキャンする） |
  | `CSCTL_AUTO_UP` | `0`を指定すると自動`tailscale up`を無効化する |
  | `CSCTL_AUTO_DOWN` | `0`を指定すると自動`tailscale down`を無効化する |
  | `CSCTL_CODE_SERVER_BIN` | code-serverのパスを明示する |
  | `CSCTL_TAILSCALE_BIN` | tailscaleのパスを明示する |

Tailscaleの自動接続について:

- Tailscaleを常駐させる必要はありません。`csctl start`が未接続（Stopped）を検出すると自動で`tailscale up`し、
  最後のインスタンスを停止した時点で自動的に`tailscale down`します
- 自動切断は**csctlが接続した場合のみ**行われます。自分で`tailscale up`した接続はcsctlが切ることはありません
- サインインが必要な状態（NeedsLogin）ではブラウザ操作が要るため自動接続しません。手動で`tailscale up`してください

補足:

- 証明書は起動のたびに有効期限をチェックし、残り30日を切っていれば自動で更新されます
- 拡張機能と`settings.json`は全インスタンスで共有されますが、開いているタブやウィンドウ状態などの
  ユーザーデータはインスタンスごとに分離されます（VS Codeは同じuser-data-dirを複数のサーバーで同時に使えないため）
- Macがスリープするとインスタンスも応答しなくなります。常時アクセスしたい場合は`caffeinate`などで抑止してください
- Macを再起動するとインスタンスは終了します（自動起動はしないため、再度`csctl start`が必要）

### システム設定

- iCloud

  各種必要に応じて設定

- アクセシビリティ > ディスプレイ

  ポインタの枠線のカラー > 白
  ポインタの塗りつぶしカラー > オレンジ
  
- キーボード > キーボードショートカット…

  スクリーンショット**以外のショートカットをすべて削除**  
  「F1、F2などのキーを標準のファンクションキーとして利用」はオン

## Ubuntu環境構築

Ubuntu 26.04 LTSを、macOSからSSHで入って使う**コーディングエージェント用の開発環境**として整えます。
ヘッドレスでの利用を想定しているので、エディタ・フォント・iTerm2のプロファイルなどGUIの設定は扱いません。

### 構成

`init-ubuntu.zsh`が初期化します。`init-mac.zsh`と共通の処理（mise・Java・Git・エージェント設定）は
`init-common.zsh`にまとめてあり、両方のスクリプトがそれを読み込みます。

パッケージは次の優先順で入れます。

| 順 | 入れ方 | 対象 |
| --- | --- | --- |
| 1 | Ubuntuのarchive（apt） | zsh, git, jq, fzf, ripgrep, tmux, poppler-utils, ビルド依存, openssh-server, bubblewrap, socat など |
| 2 | 開発元のaptリポジトリ | gh（archive版は古すぎる）, mise（extrepoで登録）, Docker Engine, ngrok, Stripe CLI |
| 3 | mise | 言語ランタイム（macOSと共通）, ghq（archiveに無い）, gitleaks（archive版は古すぎる） |
| 4 | 公式インストーラ | Claude Code, Codex CLI, AWS CLI v2（`~/.local`へユーザー単位）, AWS SAM CLI, SDKMAN |

macOSとの主な違いは次のとおりです。

| 項目 | macOS | Ubuntu |
| --- | --- | --- |
| コミット署名の鍵 | Secure Enclave（`gen-mac-git-signkey`） | ファイルのed25519鍵（`gen-linux-git-signkey`） |
| GitHubとの通信 | SSH（署名と同じ鍵で認証） | HTTPS（fine-grained tokenで認証。SSHの認証鍵は置かない） |
| `authorized_keys` | リポジトリの内容で上書き | 足りない鍵を追記するだけ（締め出しを防ぐため） |
| sshdの設定 | `/etc/ssh/sshd_config`を置き換え | `/etc/ssh/sshd_config.d/10-dotfiles.conf`をドロップインで追加 |

### 構築手順

1. macOSから接続に使う公開鍵を、Ubuntuに登録する

    `init-ubuntu.zsh`はパスワード認証を止めるため、先に鍵でログインできるようにしておく。
    リポジトリの`ssh/authorized_keys`には複数の端末で共有している鍵が入っているが、
    接続元のmacOSがそれを持っているとは限らない。
    この端末に登録された鍵がリポジトリの一覧にあるものだけの間は、スクリプトはsshdの変更を見送る

    ```zsh
    # macOSで実行
    ssh-copy-id <user>@<ubuntu-host>
    ```

2. SSHで入り、zshを入れてからリポジトリをHTTPSでcloneし、初期化スクリプトを実行する

    ```zsh
    sudo apt install -y zsh git
    git clone https://github.com/nrhrhysd616/dotfiles.git
    zsh dotfiles/init-ubuntu.zsh
    ```

    一般ユーザーで実行する（rootで実行すると中断する）。sudoのパスワードは最初に一度だけ聞かれる。
    sshdの設定を反映したら、**今のセッションを閉じずに**、別の端末から新しくログインできることを確かめる

3. fine-grained tokenを作ってghに渡す

    後述の[GitHubとの通信（fine-grained token）](#githubとの通信fine-grained-token)を参照

4. `.gitconfig.user.local`を編集する（macOSの手順4と同じ）

    `user.signingkey`は`gen-linux-git-signkey`が、GitHubとの通信に使う`credential.helper`は
    `init-ubuntu.zsh`が書き込む（手で設定しない）

5. `init-ubuntu.zsh`をもう一度実行する

    手順3のトークンで`agent-knowledge-private`を取得し、手順4のメールアドレスで
    署名鍵を`git/allowed_signers`へ追記する。追記された差分はcommitしてpushする

6. 署名鍵をGitHubに**Signing Key**として登録する

    `gen-linux-git-signkey`が公開鍵と登録先を表示する。
    後述の[コミット署名（ed25519）](#コミット署名ed25519)を参照

7. 一度ログアウトしてログインし直す

    ログインシェル（zsh）とdockerグループへの追加は、ログインし直すまで反映されない

8. Claude Codeのサンドボックスが動くことを確かめる

    Claude Codeを起動して`/sandbox`を開き、依存関係のタブでエラーが出ないことを確認する。
    Ubuntuは非特権ユーザーの名前空間作成をAppArmorで制限しているが、bubblewrap用のプロファイルが
    標準で入っているため、通常は追加の設定は要らない。
    AppArmorのエラーが出た場合は[公式の対処](https://code.claude.com/docs/en/sandbox-troubleshooting)に従う

9. AWS CLIの認証設定（macOSの手順9と同じ）

### GitHubとの通信（fine-grained token）

UbuntuからのfetchとpushはHTTPSで行い、認証には**対象のリポジトリと権限を絞ったfine-grained token**を使います。
SSHの認証鍵を置かないのは、端末の中で動くエージェントに、GitHub上で何でもできる状態を渡さないためです。

トークンは[設定画面](https://github.com/settings/personal-access-tokens/new)で作ります。

- Repository access: **Only select repositories** で、この端末で触るリポジトリだけを選ぶ
  - `dotfiles`（`git/allowed_signers`の追記をpushするため）
  - `agent-knowledge-private`（private層のナレッジ）
  - エージェントに作業させるリポジトリ
- Repository permissions: 作業に要るものだけを付ける。目安は次のとおり
  - Contents: Read and write
  - Pull requests: Read and write
  - Issues: Read and write（`create-tasks`スキルや[linux-issue-runner](#linux-issue-runnerの使い方)を使う場合）
  - Workflows: Read and write（GitHub Actionsの定義を編集させる場合）
- 有効期限を設定し、切れたら作り直して同じ手順で渡し直す

ghにトークンを渡します。貼り付けたあと`Ctrl-D`で入力を終えます。

```zsh
gh auth login -h github.com --with-token
gh auth status
```

`init-ubuntu.zsh`が`~/.gitconfig.user.local`へ`credential.https://github.com.helper`を書き込み、
gitはghに渡したトークンで認証します（`gh auth setup-git`と同じ設定です。
`gh auth setup-git`自体は`~/.gitconfig`を書き換え、それがこのリポジトリへのリンクのため使っていません）。

- **トークンは端末上のファイルに平文で保存される**

  キーリングの無いヘッドレス環境では、ghはトークンを`~/.config/gh/hosts.yml`に保存します。
  この端末で動くエージェントは読めるので、権限を絞ることがそのまま被害の上限になります

- **ブランチ保護の確認フックについて**

  Claude Codeの起動時に`github-protection-check.zsh`がrulesetを確認します。
  トークンの権限でrulesetを読めないと「確認できませんでした」と警告が出ます。
  その場合も、保護されていない前提で動くよう`additionalContext`で指示されます

### コミット署名（ed25519）

署名には、端末ごとに作るパスフレーズ無しのed25519鍵（`~/.ssh/id_git_sign`）を使います。
macOSと鍵のパスとgitconfigの構造は同じで、違うのは鍵の置き場所と、**署名専用**である点です。

| 要素 | 役割 |
| --- | --- |
| `bin/gen-linux-git-signkey` | 鍵の生成、gitconfigへの反映、GitHubへの登録状況の確認、状態確認 |
| `git/allowed_signers` | 全端末の公開鍵を集めた署名者リスト（macOSと共有） |
| `~/.ssh/id_git_sign` | 秘密鍵そのもの（ファイル） |

- **GitHubへの登録は手作業で行う**

  トークンにSSH鍵を書き込む権限を持たせないため、`gen-linux-git-signkey`は登録を行いません。
  表示された公開鍵を[SSH鍵の追加画面](https://github.com/settings/ssh/new)で
  **Key type: Signing Key**として登録します。Authentication Keyとしては登録しません

- **状態を確認する**

  ```zsh
  gen-linux-git-signkey --status
  ```

- **鍵を作り直す**

  ```zsh
  gen-linux-git-signkey --recreate
  ```

  古い鍵は`*.bak.<timestamp>`として残ります。漏えいを疑って作り直す場合は、
  GitHubから古い鍵を削除します（その鍵で署名したコミットは`Unverified`になります）

- **セキュリティ上の前提**

  秘密鍵はただのファイルなので、この端末で同じユーザーとして動くプロセスなら読めます。
  Claude Codeの`deny`に`Read(**/id_git_sign)`を入れてありますが、シェル経由の読み取りまでは防げません。
  漏れても署名を偽造されるだけで、リポジトリへの書き込みはできません（認証鍵として登録しないため）

### Dockerについて

`init-ubuntu.zsh`は、sudo無しでdockerを使えるよう、ユーザーを`docker`グループへ追加します。
**`docker`グループはroot相当の権限**を持つため、この端末で動くエージェントは事実上rootで操作できます。
エージェント用の使い捨てに近い端末という前提での選択です。避けたい場合は
[rootlessモード](https://docs.docker.com/engine/security/rootless/)への切り替えを検討してください。

### linux-issue-runnerの使い方

`linux-issue-runner`は、この端末にcloneしてあるリポジトリのGitHub Issueを5分おきに確認し、
**自分が作成してラベル`claude`を付けたIssue**をClaude Codeに実装させて、ドラフトPRを作るコマンドです。
systemdのuserタイマーで動くため、Linux（この端末）専用です。

Issueを**Claude Codeのセッション**として扱います。確認したいことがあると、推測で実装せずにIssueへ質問をコメントして止まり、
コメントで答えると同じセッションの続きから再開します。答えが足りなければ、また質問が来ます。

#### Issueの状態

```mermaid
stateDiagram-v2
    state "実行" as running
    state "回答待ち" as waiting
    state "完了" as done
    state "中止" as cancelled
    [*] --> running: ラベル claude を付ける
    running --> waiting: 確認事項がある（質問をコメントし、ラベル claude-waiting を付ける）
    running --> done: 実装した（push してドラフトPRを作る）
    running --> done: 変更なし（Claudeの説明をコメント）
    running --> done: 失敗（理由とログの場所をコメント）
    waiting --> running: Issueにコメントする（同じセッションを再開）
    waiting --> running: ラベル claude を付け直す（最初からやり直す）
    waiting --> cancelled: ラベル claude-waiting を外す / Issueを閉じる
    done --> [*]
    cancelled --> [*]
```

- 実行を始めるとラベル`claude`を外します（同じIssueを二重に実行しないため）
- 作業はIssueごとのworktree（ブランチ`claude/issue-<番号>`、`origin/develop`か、無ければデフォルトブランチから作る）で行います。
  回答待ちの間はworktreeとClaude Codeのセッションを残し、完了・中止で片付けます
- 完了したあとでやり直すときも、ラベル`claude`を付け直します

#### 1回の実行（5分おき）

```mermaid
flowchart TD
    A[タイマーが起動] --> B{前回の実行が動いている}
    B -- はい --> Z[何もしない]
    B -- いいえ --> C[回答待ちのIssueを順に見る]
    C --> D{Issueが閉じた / claude-waiting が外れた}
    D -- はい --> E[中止して片付ける]
    D -- いいえ --> F{質問より後に自分のコメントがある}
    F -- はい --> G[claude-waiting を外して再開]
    F -- いいえ --> H[そのまま待つ]
    E & G & H --> I[ラベル claude の付いたIssueを古い順に見て、最初から実行する]
```

回答待ちの再開と新しい実行を合わせて、1回に`MAX_ISSUES_PER_RUN`件（既定1件）まで処理します。

#### 質問への答え方

- **1つのコメントにまとめて答えます。** 質問より後に付いた最初のコメントで再開するため、
  分けて書くと2つ目以降は次の質問の後回しになります
- 答えた内容はClaude Codeのセッションにそのまま渡ります。セッションを再開できないとき（Claude Codeの履歴が消えたなど）は、
  Issueの本文とやり取りをすべて渡して新しいセッションで続けます
- 指示として読むのは**Issueの本文と自分のコメントだけ**です。他人のコメントは読みません

#### 準備

1. ghに渡すfine-grained tokenに、対象のリポジトリと次の権限を含める
   （[GitHubとの通信（fine-grained token）](#githubとの通信fine-grained-token)）
   - Contents: Read and write（pushするため）
   - Pull requests: Read and write（PRを作るため）
   - Issues: Read and write（ラベルを付け外しし、コメントするため）
2. 対象のリポジトリを`ghq get`でcloneしておく（既定ではghqの管理下だけを探す。`REPO_ROOT`で変えられる）
3. Claude Codeにログインし、`git config user.name`・`user.email`が設定されていることを確かめる
4. 質問やPRの通知を受け取るなら、GitHub Appを用意する（次の節）

#### 通知を受け取る（GitHub App）

gh に渡したトークンで書き込むと、コメントもPRも**自分の操作**になり、自分には通知されません。
またGitHub Mobileのプッシュ通知は、メンション・アサイン・レビュー依頼・デプロイ承認依頼に限られます。

そこで、自分用のGitHub Appを作って`APP_CLIENT_ID`を設定すると、コメント・ラベル・PRの作成を**Appのボットの名義**で行います。
質問・PR作成・失敗のコメントで自分を`@`メンションし、PRでは自分にレビューを依頼するため、GitHub Mobileに通知が届きます。
PRがボットの名義になるので、自分でApproveもできます。

```mermaid
sequenceDiagram
    participant R as linux-issue-runner
    participant G as GitHub
    participant M as GitHub Mobile
    R->>R: 秘密鍵でJWTを作る（10分有効）
    R->>G: リポジトリのinstallationを調べ、インストールトークンを発行（1時間有効）
    R->>G: ボットの名義で質問をコメント（@自分）
    G-->>M: メンションの通知
    Note over R,G: Issueの読み取りとgit pushは、今までどおり gh の自分のトークンで行う
```

1. [GitHub Appの作成画面](https://github.com/settings/apps/new)で、次のとおりAppを作る
   - GitHub App name: 任意（ボットの名前になる）
   - Homepage URL: 任意（このリポジトリのURLなど）
   - Webhook: **Active のチェックを外す**（使わない）
   - Repository permissions: **Issues** と **Pull requests** を Read and write（Metadata は自動で Read-only になる）。
     Contents は付けない（pushは自分のトークンで行う）
   - Where can this GitHub App be installed?: Only on this account
2. 作成後の画面で **Client ID** を控え、**Generate a private key** で秘密鍵（`.pem`）をダウンロードする
3. 左の **Install App** から自分のアカウントへインストールし、runnerに扱わせるリポジトリだけを選ぶ
4. 秘密鍵をUbuntuへ置き、設定ファイルにClient IDを書く

    ```zsh
    # macOSで実行
    scp ~/Downloads/<app-name>.*.private-key.pem <user>@<ubuntu-host>:.config/linux-issue-runner/app.pem

    # Ubuntuで実行
    chmod 600 ~/.config/linux-issue-runner/app.pem
    echo 'APP_CLIENT_ID="<Client ID>"' >> ~/.config/linux-issue-runner/config
    linux-issue-runner status   # 「書き込みの名義」に GitHub App: <app-name>[bot] と出れば完了
    ```

    ダウンロードした秘密鍵はmacOSから消しておく
5. GitHub Mobileの通知設定で、**Direct mentions** と **Review requests** を有効にする

補足:

- Appをインストールしていないリポジトリや、秘密鍵を読めないときは、自分の名義で書き込みます（通知は届きません）
- 秘密鍵は、同じユーザーで動く`claude -p`からも読めます（ghのトークンと同じ）。Claude Codeの`deny`の`Read(**/*.pem)`で
  Readツールからは読めませんが、シェル経由の読み取りまでは防げません。漏れたときの被害の上限は、
  インストール先のリポジトリでのIssueとPRへの書き込みです。疑わしいときはAppの設定画面で鍵を削除し、作り直します

#### インストールと確認

`init-ubuntu.zsh`は`~/.local/bin/linux-issue-runner`へリンクを張るだけで、定期実行は有効にしません。
準備が済んだら、ターミナルで次を実行します。

```zsh
linux-issue-runner install         # 設定ファイルとsystemdのユニットを作り、タイマーを有効にする
linux-issue-runner run --dry-run   # 対象になるIssueを表示するだけ（何も変更しない）
linux-issue-runner status          # タイマーの状態、書き込みの名義、回答待ちのIssue、直近10件の実行履歴
linux-issue-runner run             # 定期実行を待たずに1回だけ実行する
```

`install`はログアウト中もタイマーが動くよう`loginctl enable-linger`を実行します。
権限が足りないとsudoのパスワードを聞かれます。

止めるときは次を実行します。

```zsh
systemctl --user disable --now linux-issue-runner.timer
```

#### 設定

`~/.config/linux-issue-runner/config`（`install`が雛形を作る）で上書きします。中身はbashとして読み込まれます。

| 変数 | 既定値 | 説明 |
| --- | --- | --- |
| `LABEL` | `claude` | 対象にするIssueのラベル |
| `WAITING_LABEL` | `claude-waiting` | 回答を待っている間に付けるラベル。リポジトリに無ければ作る |
| `REPO_ROOT` | 空 | リポジトリを探すフォルダ。空ならghqの管理下 |
| `PREFERRED_BASE` | `develop` | PRの向き先。このブランチが無ければデフォルトブランチ |
| `BRANCH_PREFIX` | `claude/issue-` | 作業ブランチ名の前に付ける文字列 |
| `MAX_ISSUES_PER_RUN` | `1` | 1回の実行で処理するIssueの数（新しい実行と再開の合計） |
| `TIMEOUT_MINUTES` | `60` | Claude Code 1回の実行の制限時間（分） |
| `CLAUDE_ARGS` | `(--permission-mode auto --permission-prompts none)` | `claude -p`に渡すオプション |
| `APP_CLIENT_ID` | 空 | GitHub AppのClient ID。空なら自分の名義で書き込む |
| `APP_PRIVATE_KEY` | `~/.config/linux-issue-runner/app.pem` | GitHub Appの秘密鍵 |

設定ファイルと状態の置き場は、環境変数`LINUX_ISSUE_RUNNER_CONFIG`・`LINUX_ISSUE_RUNNER_STATE`で変えられます。

#### ファイルの置き場

| パス | 中身 |
| --- | --- |
| `~/.config/linux-issue-runner/config` | 設定 |
| `~/.config/linux-issue-runner/app.pem` | GitHub Appの秘密鍵（使う場合） |
| `~/.config/systemd/user/linux-issue-runner.{service,timer}` | `install`が書き出すユニット |
| `~/.local/state/linux-issue-runner/runs.jsonl` | 実行履歴（`status`が表示する） |
| `~/.local/state/linux-issue-runner/logs/` | 実行ごとのログと、Claude Codeの出力（JSON） |
| `~/.local/state/linux-issue-runner/worktrees/` | 作業中・回答待ちのworktree（完了・中止で消える） |
| `~/.local/state/linux-issue-runner/sessions/` | 回答待ちのIssueごとの状態（ブランチ、worktree、Claude CodeのセッションID、質問した時刻） |

タイマーから起動したときの標準出力は`journalctl --user -u linux-issue-runner.service`で見られます。

補足:

- **Issueの本文と自分のコメントはそのままClaude Codeへの指示になります。** 他人が書いたものを読むと、
  その人がこの端末のエージェントを操作できてしまうため、トークンの持ち主が作成したIssueと、そのIssueへの自分のコメントだけを読みます
- runnerのコメントは、末尾の隠しコメント`<!-- linux-issue-runner -->`（Appを使うときはボットの名義）で自分のコメントと区別します
- 権限の確認はauto modeの自動判定に任せ、判定で止まった操作は人に聞かずに拒否されます（`--permission-prompts none`）
- pushに失敗したときは、作業内容をこの端末のローカルブランチに残します。PRの作成に失敗したときは、ブランチはpush済みです。
  回答待ちのあとで失敗したときも、それまでのコミットがあればローカルブランチに残します
