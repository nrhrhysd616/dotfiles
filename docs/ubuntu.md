# Ubuntu環境構築

Ubuntu 26.04 LTSを、macOSからSSHで入って使う**コーディングエージェント用の開発環境**として整えます。
ヘッドレスでの利用を想定しているので、エディタ・フォント・iTerm2のプロファイルなどGUIの設定は扱いません。

## 構成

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

## 構築手順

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

4. `.gitconfig.user.local`を編集する（[macOSの手順4](mac.md#シェル環境構築)と同じ）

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

9. AWS CLIの認証設定（[macOSの手順9](mac.md#シェル環境構築)と同じ）

## GitHubとの通信（fine-grained token）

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

### ほかの持ち主（org）のリポジトリ

fine-grained tokenが届くのは、作成時に選んだ1つの持ち主（自分か、1つのorg）のリソースだけです。
orgのリポジトリも扱うなら、そのorgを持ち主にしたトークンを別に作り、持ち主ごとに使い分けます。

`init-ubuntu.zsh`は`bin/gh-owner-token`を`~/.local/bin/gh`としてリンクします。
これは本物のghより先にPATHで見つかるラッパーで、操作するリポジトリの持ち主を判定し、
`~/.config/gh-owner-tokens/<owner>`があればその中身を`GH_TOKEN`に入れてから本物のghを呼びます。
ファイルの無い持ち主は、ghに渡した既定のトークンのまま動きます。

```mermaid
flowchart LR
    A["gh &lt;args&gt;"] --> W["~/.local/bin/gh<br/>（ラッパー）"]
    B["git fetch / push"] -->|credential helper| W
    W -->|持ち主のトークンがある| T["GH_TOKEN=持ち主別のトークン"]
    W -->|無い| D["既定のトークン"]
    T --> G["本物のgh"]
    D --> G
```

持ち主は次の順に判定し、最初に見つかったものを使います。

1. gitからの認証（`gh auth git-credential`）: gitが渡すリポジトリのパス。
   `init-ubuntu.zsh`が`credential.https://github.com.useHttpPath`を`true`にしてパスを渡させている
2. `-R`・`--repo`の値
3. `gh api`のパス（`repos/<owner>/…`・`orgs/<owner>`）
4. `gh repo view <owner>/<repo>`のように`gh repo`へ渡したリポジトリ（`clone`・`create`・`edit`なども同じ）・`gh repo list <owner>`
5. `gh pr`・`gh issue`へ番号の代わりに渡したURL
6. カレントディレクトリのgitリポジトリの`origin`

`GH_TOKEN`か`GITHUB_TOKEN`が既に設定されていれば、ラッパーは何もせずそちらを使います。
`gh auth login`・`gh auth status`など（`git-credential`以外の`gh auth`）は、常に既定のトークンを対象にします。

1. [設定画面](https://github.com/settings/personal-access-tokens/new)で、Resource ownerにorgを選んでトークンを作る。
   リポジトリと権限の選び方は上と同じ
   - 有効期限はorgの方針に従う（「366日以内」のように上限を決めているorgがある。超えると403になる）
   - orgの設定によっては、orgのオーナーの承認を待つ必要がある
2. 持ち主の名前（小文字）をファイル名にしてトークンを置く。貼り付けたあと`Ctrl-D`で入力を終えます

    ```zsh
    mkdir -p ~/.config/gh-owner-tokens
    (umask 077 && cat > ~/.config/gh-owner-tokens/<org>)
    gh api orgs/<org> -q .login   # orgの名前が出れば完了
    ```

既定のトークンと同じく、トークンは平文のファイルです。期限が切れたら作り直して同じファイルを書き換えます。

## コミット署名（ed25519）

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

## Claude Codeのリモートコントロール

[リモートコントロール](https://code.claude.com/docs/en/remote-control)は、この端末で動いているClaude Codeのセッションを、
claude.aiやスマートフォンのアプリから操作する機能です。
`init-ubuntu.zsh`が有効にするかを確認し、`y`と答えると、対話セッションが起動時に自動で接続するようになります。
既定は無効で、有効にしていない間は再実行のたびに確認します。

`~/.claude/settings.json`はmacOSと共有しているため、設定は管理設定のドロップイン
`/etc/claude-code/managed-settings.d/10-remote-control.json`として、この端末だけに置きます。

- 管理設定はユーザー設定より優先されるので、`/config`でオフにしても無効にならない。
  無効に戻すには、ファイルを消してClaude Codeを起動し直す

  ```zsh
  sudo rm /etc/claude-code/managed-settings.d/10-remote-control.json
  ```

- 特定のリポジトリだけ止めるなら、その`.claude/settings.local.json`に`"remoteControlAtStartup": false`と書く
- claude.aiのアカウントでのログインが要る（APIキーでは使えない）
- 接続できるのは`claude`のプロセスが動いている間だけ。SSHを切ったあとも操作したいなら、tmuxの中で起動する

## リポジトリをClaude Codeで開く（linux-claude-open）

リポジトリのクローンから、tmuxの中での`claude`の起動までをまとめて行います。アタッチはせずに終わります。

```zsh
linux-claude-open <owner>/<repo>
tmux attach -t <repo>   # 操作するとき（Ctrl-b dでデタッチ）
```

- クローン済みならそのまま使い、同じ名前のtmuxセッションがあれば何もしない
- 初めて開くリポジトリでは、`claude`がフォルダの信頼確認で止まる。アタッチして、中身を信頼できるか判断して答える
- クローンしたリポジトリは`linux-issue-runner`の対象にもなる（動くのは、自分がラベルを付けたIssue・PRだけ）

## Dockerについて

`init-ubuntu.zsh`は、sudo無しでdockerを使えるよう、ユーザーを`docker`グループへ追加します。
**`docker`グループはroot相当の権限**を持つため、この端末で動くエージェントは事実上rootで操作できます。
エージェント用の使い捨てに近い端末という前提での選択です。避けたい場合は
[rootlessモード](https://docs.docker.com/engine/security/rootless/)への切り替えを検討してください。

## linux-issue-runnerの使い方

`linux-issue-runner`は、この端末にcloneしてあるリポジトリのGitHub Issueを5分おきに確認し、
**自分が作成してラベル`claude`を付けたIssue**をClaude Codeに実装させて、ドラフトPRを作るコマンドです。
systemdのuserタイマーで動くため、Linux（この端末）専用です。

Issueを**Claude Codeのセッション**として扱います。確認したいことがあると、推測で実装せずにIssueへ質問をコメントして止まり、
コメントで答えると同じセッションの続きから再開します。答えが足りなければ、また質問が来ます。

作られたPRを直してほしいときは、PRに指摘を書いて**PRにラベル`claude`を付けます**。
runnerは指摘を反映したコミットを同じブランチへpushします（[PRの修正を頼む](#prの修正を頼む)）。

### Issueの状態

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
- 完了したあとで**最初からやり直す**ときも、Issueにラベル`claude`を付け直します。
  新しいブランチ（`claude/issue-<番号>-<日時>`）で作り直し、PRも別に作ります。
  できたPRを直してほしいだけなら、次の「PRの修正を頼む」を使います

### PRの修正を頼む

runnerが作ったPRに指摘を書いてから、**PRにラベル`claude`を付けます**。

```mermaid
stateDiagram-v2
    state "修正" as running
    state "回答待ち" as waiting
    state "完了" as done
    state "中止" as cancelled
    [*] --> running: PRにラベル claude を付ける
    running --> waiting: 確認事項がある（PRに質問し、ラベル claude-waiting を付ける）
    running --> done: 修正した（同じブランチへ push し、PRに要約をコメント）
    running --> done: 変更なし / 失敗（PRに説明をコメント）
    waiting --> running: PRにコメントする（同じセッションを再開）
    waiting --> running: PRにラベル claude を付け直す（指摘を読み直して最初から）
    waiting --> cancelled: ラベル claude-waiting を外す / PRを閉じる
    done --> [*]
    cancelled --> [*]
```

- 対象は、自分かGitHub Appのボットが作った、同じリポジトリのブランチから出ているオープンなPRです（forkのPRは対象外）
- Claude Codeに渡すのは、元のIssue（PR本文の`Closes #<番号>`から探す）の本文とやり取り、PRの説明、PRに付いた**自分の**
  コメント・レビュー本文・行コメントです。PRのブランチの最新コミットより後の指摘には「前回のpushより後」の印を付けて渡します
  （解決済みのスレッドはREST APIでは分からないため、印で新旧を区別します）
- 既存のコミットの上に修正を積みます。rebaseやforce pushはしません。作業中にPRのブランチが更新されてpushできなかったときは、
  失敗としてコメントし、作業内容をこの端末のブランチ`linux-issue-runner/pr-<番号>`（重なるときは末尾に日時が付く）に残します
- 質問への答えは、**PRの会話欄**にコメントします（行コメントやレビューでは再開しません）
- さらに直すときは、指摘を書いてから、もう一度PRにラベル`claude`を付けます

### 1回の実行（5分おき）

```mermaid
flowchart TD
    A[タイマーが起動] --> B{前回の実行が動いている}
    B -- はい --> Z[何もしない]
    B -- いいえ --> C[回答待ちのIssue・PRを順に見る]
    C --> D{Issue・PRが閉じた / claude-waiting が外れた}
    D -- はい --> E[中止して片付ける]
    D -- いいえ --> F{質問より後に自分のコメントがある}
    F -- はい --> G[claude-waiting を外して再開]
    F -- いいえ --> H[そのまま待つ]
    E & G & H --> I[ラベル claude の付いたIssue・PRを古い順に見る<br/>Issueは最初から実行し、PRは指摘を反映する]
```

回答待ちの再開・新しい実行・PRの修正を合わせて、1回に`MAX_ISSUES_PER_RUN`件（既定1件）まで処理します。

### 質問への答え方

質問は、どのリポジトリのIssue・PRでも同じ書式で届きます（書式は`bin/linux-issue-runner`の`question_format`で決めている）。
複数のIssueの質問をまとめて読んだり、別のツールで集めたりしやすくするためです。

```markdown
### Q1. 質問を1文で
- **背景**: なぜ決められないか
- **選択肢**:
  - **A**: 内容と影響
  - **B**: 内容と影響
- **推奨**: A（理由）
```

コメントの末尾に質問の数だけ回答欄が付くので、コピーして記入します。

```text
Q1: A
Q2: B 補足があれば続けて書く
```

- 2回目以降の質問は、番号が前回の続きになります
- 書式に沿わない自由な文章で答えても再開します
- **1つのコメントにまとめて答えます。** 質問より後に付いた最初のコメントで再開するため、
  分けて書くと2つ目以降は次の質問の後回しになります
- 再開するときは、まだ渡していない自分のコメントをすべて渡します。Claude Codeの作業中（質問の前）に書いた補足も含みます。
  ただし、質問せずに完了したときは渡す機会がないため、作業中のコメントは読まれません
- 答えた内容はClaude Codeのセッションにそのまま渡ります。セッションを再開できないとき（Claude Codeの履歴が消えたなど）は、
  Issueの本文とやり取りをすべて渡して新しいセッションで続けます
- 指示として読むのは**Issueの本文と自分のコメントだけ**です。他人のコメントは読みません

### 準備

1. GitHub Appを用意し、対象のリポジトリにインストールする（次の節）。
   runnerはAppをインストールしたリポジトリでのGitHubの操作を、すべてAppで行う
2. ghにfine-grained tokenを渡しておく（[GitHubとの通信（fine-grained token）](#githubとの通信fine-grained-token)）。
   runnerがこのトークンで行うのは、自分のログイン名の取得（`gh api user`）だけなので、対象のリポジトリへの権限は要らない
   - Appを使わない場合は、このトークンに対象のリポジトリと次の権限を含める。
     orgのリポジトリは、orgを持ち主にした別のトークンで扱う（[ほかの持ち主（org）のリポジトリ](#ほかの持ち主orgのリポジトリ)）
     - Contents: Read and write（pushするため）
     - Pull requests: Read and write（PRを作り、PRのレビューと行コメントを読むため）
     - Issues: Read and write（ラベルを付け外しし、コメントするため）
3. 対象のリポジトリを`ghq get`でcloneしておく（既定ではghqの管理下だけを探す。`REPO_ROOT`で変えられる）
4. Claude Codeにログインし、`git config user.name`・`user.email`が設定されていることを確かめる

### GitHub Appで操作する（通知）

gh に渡したトークンで書き込むと、コメントもPRも**自分の操作**になり、自分には通知されません。
またGitHub Mobileのプッシュ通知は、メンション・アサイン・レビュー依頼・デプロイ承認依頼に限られます。

そこで、自分用のGitHub Appを作って`APP_CLIENT_ID`を設定すると、runnerはAppをインストールしたリポジトリで
**GitHubの操作をすべてAppのボットの名義**で行います（Issueとコメントの読み取り、コメント・ラベル、`git fetch`・`git push`、PRの作成）。
質問・PR作成・失敗のコメントで自分を`@`メンションし、PRでは自分にレビューを依頼するため、GitHub Mobileに通知が届きます。
PRがボットの名義になるので、自分でApproveもできます。
扱うリポジトリごとに揃えるものが、Appのインストールと権限だけになります（fine-grained tokenの権限は要らない）。

Claude Code（`claude -p`）は開発とローカルのコミットだけを行い、pushとPRの作成はrunnerが行います。
コミットの作成者と署名は手元のgitの設定のままで、pushだけがボットの名義になります。

```mermaid
sequenceDiagram
    participant R as linux-issue-runner
    participant C as claude -p
    participant G as GitHub
    participant M as GitHub Mobile
    R->>R: 秘密鍵でJWTを作る（10分有効）
    R->>G: リポジトリのinstallationを調べ、インストールトークンを発行（1時間有効、45分で作り直す）
    R->>G: Issueとコメントを読み、ラベルを外して着手をコメント（ボット）
    R->>C: worktreeで実行
    C-->>R: コミットと結果（完了 / 質問）
    alt 質問
        R->>G: 質問をコメント（ボット、@自分）
        G-->>M: メンションの通知
    else 完了
        R->>G: git push・ドラフトPRの作成・自分へのレビュー依頼（ボット）
        G-->>M: レビュー依頼の通知
    end
```

1. [GitHub Appの作成画面](https://github.com/settings/apps/new)で、次のとおりAppを作る
   - GitHub App name: 任意（ボットの名前になる）
   - Homepage URL: 任意（このリポジトリのURLなど）
   - Webhook: **Active のチェックを外す**（使わない）
   - Repository permissions: **Contents**・**Issues**・**Pull requests** を Read and write（Metadata は自動で Read-only になる）。
     GitHub Actionsの定義（`.github/workflows/`）を変える作業もさせるなら、**Workflows** も Read and write にする
     （無いと、その変更のpushが拒否される）
   - Where can this GitHub App be installed?: 自分のリポジトリだけなら Only on this account。
     orgのリポジトリにも使うなら Any account にし、orgのオーナーにインストールしてもらう
     （Only on this account のAppは、作った持ち主にしかインストールできない）
2. 作成後の画面で **Client ID** を控え、**Generate a private key** で秘密鍵（`.pem`）をダウンロードする
3. 左の **Install App** から自分のアカウントへインストールし、**runnerに扱わせるリポジトリだけを選ぶ**
   （All repositories にしない。Appはpushの権限を持つため）。orgのリポジトリも同様に選んでもらう。
   あとからAppの権限を増やしたときは、インストール先（自分のアカウントとorg）で新しい権限の承認が要る
4. 秘密鍵をUbuntuへ置き、設定ファイルにClient IDを書く

    ```zsh
    # macOSで実行
    scp ~/Downloads/<app-name>.*.private-key.pem <user>@<ubuntu-host>:.config/linux-issue-runner/app.pem

    # Ubuntuで実行
    chmod 600 ~/.config/linux-issue-runner/app.pem
    echo 'APP_CLIENT_ID="<Client ID>"' >> ~/.config/linux-issue-runner/config
    linux-issue-runner status   # 「GitHub 操作の名義」に GitHub App: <app-name>[bot] と出れば完了
    ```

    ダウンロードした秘密鍵はmacOSから消しておく
5. GitHub Mobileの通知設定で、**Direct mentions** と **Review requests** を有効にする

補足:

- Appをインストールしていないリポジトリや、秘密鍵を読めないときは、ghに渡した自分のトークンで操作します（通知は届きません）
- 秘密鍵は、同じユーザーで動く`claude -p`からも読めます（ghのトークンと同じ）。Claude Codeの`deny`の`Read(**/*.pem)`で
  Readツールからは読めませんが、シェル経由の読み取りまでは防げません。漏れたときの被害の上限は、
  インストール先のリポジトリでのpush（ブランチの書き換え）と、IssueとPRへの書き込みです。
  インストール先を絞るのはこのためです。疑わしいときはAppの設定画面で鍵を削除し、作り直します

### インストールと確認

`init-ubuntu.zsh`は`~/.local/bin/linux-issue-runner`へリンクを張るだけで、定期実行は有効にしません。
準備が済んだら、ターミナルで次を実行します。

```zsh
linux-issue-runner install         # 設定ファイルとsystemdのユニットを作り、タイマーを有効にする
linux-issue-runner run --dry-run   # 対象になるIssueを表示するだけ（何も変更しない）
linux-issue-runner status          # タイマーの状態、GitHub操作の名義、回答待ちのIssue・PR、直近10件の実行履歴
linux-issue-runner run             # 定期実行を待たずに1回だけ実行する
```

`install`はログアウト中もタイマーが動くよう`loginctl enable-linger`を実行します。
権限が足りないとsudoのパスワードを聞かれます。

止めるときは次を実行します。

```zsh
systemctl --user disable --now linux-issue-runner.timer
```

### 設定

`~/.config/linux-issue-runner/config`（`install`が雛形を作る）で上書きします。中身はbashとして読み込まれます。

| 変数 | 既定値 | 説明 |
| --- | --- | --- |
| `LABEL` | `claude` | 対象にするIssue・PRのラベル |
| `WAITING_LABEL` | `claude-waiting` | 回答を待っている間に付けるラベル。リポジトリに無ければ作る |
| `REPO_ROOT` | 空 | リポジトリを探すフォルダ。空ならghqの管理下 |
| `PREFERRED_BASE` | `develop` | PRの向き先。このブランチが無ければデフォルトブランチ |
| `BRANCH_PREFIX` | `claude/issue-` | 作業ブランチ名の前に付ける文字列 |
| `MAX_ISSUES_PER_RUN` | `1` | 1回の実行で処理するIssue・PRの数（新しい実行・再開・PRの修正の合計） |
| `TIMEOUT_MINUTES` | `60` | Claude Code 1回の実行の制限時間（分） |
| `MODEL` | `claude-opus-5-6` | Claude Codeのモデル。空ならClaude Codeの既定のモデル |
| `CLAUDE_ARGS` | `(--permission-mode auto --permission-prompts none)` | `claude -p`に渡すオプション |
| `APP_CLIENT_ID` | 空 | GitHub AppのClient ID。空ならghに渡した自分のトークンで操作する |
| `APP_PRIVATE_KEY` | `~/.config/linux-issue-runner/app.pem` | GitHub Appの秘密鍵 |

設定ファイルと状態の置き場は、環境変数`LINUX_ISSUE_RUNNER_CONFIG`・`LINUX_ISSUE_RUNNER_STATE`で変えられます。

### ファイルの置き場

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
