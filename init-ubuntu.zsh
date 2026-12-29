#!/usr/bin/env zsh
#
# init-ubuntu.zsh - Ubuntu 26.04 LTSの開発環境を初期化する
#
# macOSからSSHで入って使う、コーディングエージェントが自走するための
# ヘッドレスな開発環境を想定している（GUIのアプリ・フォント・エディタ設定は扱わない）。
# 再実行しても同じ状態に収まる（冪等）。手順と背景はdocs/ubuntu.mdを参照。
#
# 一般ユーザーで実行する。root権限が要る操作だけを中でsudoする。
# Ubuntuのパッケージは次の優先順で入れる（CLAUDE.mdの「パッケージマネージャーの使い分け」）:
#   1. Ubuntuのarchive(apt)
#   2. 開発元のaptリポジトリ・PPA（archiveに無い、または古すぎるもの）
#   3. mise（aptで手に入らない単体バイナリのツール）
#   4. 開発元の公式インストーラ

SCRIPT_DIR=$(cd $(dirname $0); pwd)
# Output helpers, link_config, install_command and the sections shared with init-mac.zsh
source $SCRIPT_DIR/init-common.zsh

# ---------------------------------------------------------------------------
# Ubuntu専用の部品
# ---------------------------------------------------------------------------

# sudo-rs(26.04の既定のsudo)は環境変数を常にリセットするため、
# apt-getへ渡す変数はenv経由で指定する
APT_GET=(sudo env DEBIAN_FRONTEND=noninteractive apt-get)

# systemdがPID 1で動いているか（コンテナではfalseになる）。
# サービスの再読み込みや時刻設定はsystemdが無いと実行できないので飛ばす
function has_systemd() {
  [[ -d /run/systemd/system ]]
}

# 開発元のaptリポジトリを登録する。既に登録済みなら書き直さない。
# 鍵は/etc/apt/keyrings、リポジトリ定義は/etc/apt/sources.list.dに置く
# (Ubuntu・Debianで推奨されている、リポジトリごとに鍵を限定する置き方)
# @param name 表示名
# @param key_url 署名鍵のURL
# @param key_path 鍵の保存先（.ascならそのまま、.gpgならバイナリ形式で保存する）
# @param list_path リポジトリ定義ファイルのパス
# @param list_line リポジトリ定義の1行（signed-byでkey_pathを指す）
# @return 0 登録済み・登録成功 / 1 失敗
function add_vendor_apt_repo() {
  local name=$1 key_url=$2 key_path=$3 list_path=$4 list_line=$5

  if [[ -f "$key_path" && -f "$list_path" ]] && grep -qxF -- "$list_line" "$list_path"; then
    print_success "$name apt repository already registered"
    return 0
  fi

  sudo install -d -m 0755 /etc/apt/keyrings
  local tmp=$(mktemp)
  if ! curl -fsSL "$key_url" -o "$tmp"; then
    rm -f "$tmp"
    print_error "Failed to download the $name signing key"
    return 1
  fi
  # .gpgで保存する鍵がASCII armor形式で配られているときはバイナリに変換する
  if [[ $key_path == *.gpg ]] && grep -q -- '-----BEGIN PGP' "$tmp"; then
    gpg --dearmor < "$tmp" > "$tmp.gpg" && mv "$tmp.gpg" "$tmp"
  fi
  sudo install -m 0644 "$tmp" "$key_path"
  rm -f "$tmp"
  echo "$list_line" | sudo tee "$list_path" >/dev/null
  print_success "$name apt repository registered"
}

# 指定したパッケージのうち、インストール済みのものだけを返す
# @param ... パッケージ名
function installed_packages() {
  local pkg
  for pkg in "$@"; do
    dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed' && echo "$pkg"
  done
}

# ---------------------------------------------------------------------------
# Environment check
# ---------------------------------------------------------------------------

print_section "Environment Check"
if [[ $(uname) != Linux || ! -r /etc/os-release ]]; then
  print_error "Not Linux!"
  exit 1
fi

# ID・VERSION_ID・VERSION_CODENAMEなどを読み込む
source /etc/os-release
if [[ $ID != ubuntu ]]; then
  print_error "Not Ubuntu! ($PRETTY_NAME)"
  exit 1
fi
if [[ $VERSION_ID != 26.04 ]]; then
  print_warning "Written for Ubuntu 26.04 LTS, running on $PRETTY_NAME - continuing anyway"
fi

if (( EUID == 0 )); then
  print_error "Run as your regular user, not root (the script calls sudo where needed)"
  exit 1
fi
print_success "This is $PRETTY_NAME! Execute init-ubuntu.zsh"

# パスワードは最初に一度だけ聞く
sudo -v || exit 1

# 公式インストーラ(Claude Code・Codex・AWS CLI)はここへコマンドを置く。
# PATHに入っていないとシェルの設定ファイルへPATHを追記しようとするインストーラが
# あり、~/.zshrcはこのリポジトリへのリンクなので、先にPATHへ入れておく
mkdir -p $HOME/.local/bin
export PATH="$HOME/.local/bin:$PATH"

# ---------------------------------------------------------------------------
# apt packages (Ubuntu archive)
# ---------------------------------------------------------------------------

print_section "Installing apt packages"

APT_PACKAGES=(
  # シェル・基本ツール
  zsh git curl ca-certificates gnupg
  jq fzf ripgrep tmux less zip unzip
  # エディタ。標準のviはvim-tinyで、vi互換モードのため矢印キーやBackspaceが効かない。
  # vimを入れるとupdate-alternativesでviもvimに切り替わる
  vim
  # PDFユーティリティ (pdftotext, pdftoppm, pdfimages など)
  poppler-utils
  # AWS CLIの実行に要る（公式の要件）
  groff
  # Rubyなどをソースからビルドするときの依存（ruby-buildの公式の一覧）
  # miseはLinuxでもビルド済みのRubyを優先して使うが、無いバージョンでは
  # ソースビルドに切り替わるので、その保険として入れておく
  build-essential autoconf libssl-dev libyaml-dev zlib1g-dev libffi-dev libgmp-dev rustc
  # macOSからSSHで入るためのサーバー
  openssh-server
  # Claude Codeのサンドボックス（Linuxではbubblewrapとsocatが要る）
  bubblewrap socat
)
# 既に入っているパッケージに対しては、apt-get installが更新を兼ねる
${APT_GET[@]} update && ${APT_GET[@]} install -y ${APT_PACKAGES[@]} \
  && print_success "apt packages installed" \
  || print_error "Failed to install apt packages"

# ---------------------------------------------------------------------------
# Vendor apt repositories
# ---------------------------------------------------------------------------

print_section "Installing packages from vendor apt repositories"

# GitHub CLI
# archiveのghはかなり古い(26.04で2.46)ため、公式のaptリポジトリから入れる
# @see https://github.com/cli/cli/blob/trunk/docs/install_linux.md
add_vendor_apt_repo 'GitHub CLI' \
  https://cli.github.com/packages/githubcli-archive-keyring.gpg \
  /etc/apt/keyrings/githubcli-archive-keyring.gpg \
  /etc/apt/sources.list.d/github-cli.list \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main"

# mise
# archiveに無い。公式ドキュメントが案内する方法のうち、PPA(ppa:jdxcode/mise)は
# amd64向けにしかビルドされていない(arm64のパッケージ一覧が空)ため、
# amd64・arm64の両方を配っている公式aptリポジトリをextrepoで登録する
# extrepoは登録済みなら何もしないので、再実行しても問題ない
# @see https://mise.jdx.dev/installing-mise.html
${APT_GET[@]} install -y extrepo && sudo extrepo enable mise >/dev/null \
  && print_success "mise apt repository registered (extrepo)" \
  || print_error "Failed to register the mise apt repository"

# Docker Engine
# archiveのdocker.ioではなく公式リポジトリのdocker-ceを使う（公式の手順）
# @see https://docs.docker.com/engine/install/ubuntu/
add_vendor_apt_repo 'Docker' \
  https://download.docker.com/linux/ubuntu/gpg \
  /etc/apt/keyrings/docker.asc \
  /etc/apt/sources.list.d/docker.list \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME:-$VERSION_CODENAME} stable"

# ngrok
# @see https://ngrok.com/docs/guides/device-gateway/linux/
add_vendor_apt_repo 'ngrok' \
  https://ngrok-agent.s3.amazonaws.com/ngrok.asc \
  /etc/apt/keyrings/ngrok.asc \
  /etc/apt/sources.list.d/ngrok.list \
  "deb [signed-by=/etc/apt/keyrings/ngrok.asc] https://ngrok-agent.s3.amazonaws.com bookworm main"

# Stripe CLI
# @see https://docs.stripe.com/stripe-cli
add_vendor_apt_repo 'Stripe CLI' \
  https://packages.stripe.dev/api/security/keypair/stripe-cli-gpg/public \
  /etc/apt/keyrings/stripe.gpg \
  /etc/apt/sources.list.d/stripe.list \
  "deb [signed-by=/etc/apt/keyrings/stripe.gpg] https://packages.stripe.dev/stripe-cli-debian-local stable main"

# Dockerの公式手順は、archive由来の競合するパッケージを先に外すよう求めている
DOCKER_CONFLICTS=($(installed_packages docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc))
if (( ${#DOCKER_CONFLICTS} > 0 )); then
  print_info "Removing packages that conflict with Docker Engine: ${DOCKER_CONFLICTS[*]}"
  ${APT_GET[@]} remove -y ${DOCKER_CONFLICTS[@]}
fi

# 後続の手順が依存するgh・miseと、それ以外を分けて入れる。
# Dockerなどで失敗しても、gh・miseまで巻き込まれないようにするため
${APT_GET[@]} update
${APT_GET[@]} install -y gh mise \
  && print_success "gh and mise installed" \
  || print_error "Failed to install gh and mise"
${APT_GET[@]} install -y ngrok stripe \
  && print_success "ngrok and Stripe CLI installed" \
  || print_error "Failed to install ngrok and Stripe CLI"
${APT_GET[@]} install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
  && print_success "Docker Engine installed" \
  || print_error "Failed to install Docker Engine"

# sudoなしでdockerを使えるようにする。dockerグループはroot相当の権限を持つ点に注意
# （docs/ubuntu.md「Dockerについて」節を参照）。反映には再ログインが要る
if id -nG "$USER" | tr ' ' '\n' | grep -qx docker; then
  print_success "$USER is already in the docker group"
else
  sudo usermod -aG docker "$USER" && print_success "Added $USER to the docker group (log in again to apply)"
fi

# ---------------------------------------------------------------------------
# Login shell and zsh configuration
# ---------------------------------------------------------------------------

print_section "ZSH Configuration"
ZSH_PATH=$(command -v zsh)
if [[ "$(getent passwd "$USER" | cut -d: -f7)" == "$ZSH_PATH" ]]; then
  print_success "Login shell is already zsh"
else
  sudo usermod -s "$ZSH_PATH" "$USER" && print_success "Login shell changed to zsh (log in again to apply)"
fi

# Dependencies:
# - fzf (historyexec command)
# - mise (multi-language version manager)
# - sdkman (Java version manager)
link_config $SCRIPT_DIR/zsh/.zshrc $HOME/.zshrc
source $HOME/.zshrc

# mise activateはプロンプトを出すたびにPATHを更新する仕組みで、
# プロンプトの無いこのスクリプトでは効かない。miseで入れたコマンド(ghqなど)を
# 後続の手順から呼べるよう、shimsのディレクトリをPATHへ入れておく
export PATH="${MISE_DATA_DIR:-$HOME/.local/share/mise}/shims:$PATH"

# ---------------------------------------------------------------------------
# mise-managed tools
# ---------------------------------------------------------------------------

install_mise_tools

# macOSではHomebrewで入れているが、Ubuntuのarchiveには無い(ghq)か
# 古すぎる(gitleaks。26.04で8.16)ため、miseで入れる
install_command 'ghq' 'ghq' 'mise which ghq' 'mise use -g ghq@latest' 'mise use -g ghq@latest'
# gitleaks: シークレットの混入をpre-commitフックとCIで検査する
# @see https://gitleaks.io/
install_command 'gitleaks' 'gitleaks' 'mise which gitleaks' 'mise use -g gitleaks@latest' 'mise use -g gitleaks@latest'

# ---------------------------------------------------------------------------
# Official installers
# ---------------------------------------------------------------------------

print_section "Installing tools with official installers"

# Claude Code CLI install
install_command 'Claude Code' 'claude' 'claude -v' 'curl -fsSL https://claude.ai/install.sh | bash' 'curl -fsSL https://claude.ai/install.sh | bash'

# Codex CLI install
# インストール先(~/.local/bin)がPATHに無いと、インストーラは~/.zshrcへPATHを追記する
# (止めるオプションは無い)。冒頭でPATHへ入れてあるので追記されない。
# CODEX_NON_INTERACTIVE は curl ではなく sh に渡す（最後の「今すぐ起動するか」に答えないため）
# 再実行すると最新版へ更新される
# @see https://github.com/openai/codex
install_command 'Codex CLI' 'codex' 'codex --version' \
  'curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh' \
  'curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh'

# AWS CLI install
# archiveのawscliは`aws update`に対応する前の版なので、公式インストーラで
# ユーザー単位(~/.local)に入れる
# @see https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html
install_command 'AWS CLI' 'aws' 'aws --version' \
  'curl -fsSL https://awscli.amazonaws.com/v2/install.sh | bash' \
  'aws update'

# AWS SAM CLI install
# インストーラは既存のインストールを見つけると、--update が無ければ失敗する。
# --update は未インストールでも使え、同じ版なら何もしないので、常に付ける
# @see https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/install-sam-cli.html
function install_sam_cli() {
  local arch
  case $(uname -m) in
    x86_64)  arch=x86_64 ;;
    aarch64) arch=arm64 ;;
    *) print_error "Unsupported architecture for AWS SAM CLI: $(uname -m)"; return 1 ;;
  esac

  local tmp=$(mktemp -d)
  curl -fsSL "https://github.com/aws/aws-sam-cli/releases/latest/download/aws-sam-cli-linux-$arch.zip" -o "$tmp/sam.zip" \
    && unzip -q "$tmp/sam.zip" -d "$tmp/sam-installation" \
    && sudo "$tmp/sam-installation/install" --update
  local result=$?
  rm -rf "$tmp"
  return $result
}
install_command 'AWS SAM CLI' 'sam' 'sam --version' 'install_sam_cli' 'install_sam_cli'

# ---------------------------------------------------------------------------
# Java
# ---------------------------------------------------------------------------

# rcupdate=false: SDKMANの初期化は.zshrcに書いてあるので、インストーラに
# シェルの設定ファイルを書き換えさせない（~/.zshrcはこのリポジトリへのリンク）
install_command 'SDKMAN' 'sdk' 'sdk version' \
  'curl -s "https://get.sdkman.io?rcupdate=false" | bash; source "$HOME/.sdkman/bin/sdkman-init.sh"' \
  'sdk selfupdate force'

install_java

# ---------------------------------------------------------------------------
# Configuration files
# ---------------------------------------------------------------------------

print_section "Setting Up Configuration Files"

setup_git_config
setup_aws_config

# GitHubとの通信(fetch・push・ghq get)はHTTPSで行い、認証にはghに渡した
# fine-grained tokenを使う。SSHの認証鍵は置かない（docs/ubuntu.md「GitHubとの通信」節を参照）。
# `gh auth setup-git`は~/.gitconfig（このリポジトリへのリンク）を書き換えるため使わず、
# 同じ設定を端末ごとの~/.gitconfig.user.localへ書く。
# 空の値で先に既定のヘルパーを打ち消し、ghだけが使われるようにする。
# ヘルパーは本物のghではなく、持ち主ごとにトークンを切り替えるラッパー（bin/gh-owner-token）を指す。
# ラッパーは持ち主をリポジトリのパスで判定するため、useHttpPathでパスをヘルパーへ渡す。
# 直後のsetup_agent_configがghq getで取得するので、リンクはここで先に張る
link_config $SCRIPT_DIR/bin/gh-owner-token $HOME/.local/bin/gh
GIT_CREDENTIAL_KEY='credential.https://github.com.helper'
git config --file $HOME/.gitconfig.user.local --unset-all $GIT_CREDENTIAL_KEY 2>/dev/null
git config --file $HOME/.gitconfig.user.local --add $GIT_CREDENTIAL_KEY ''
git config --file $HOME/.gitconfig.user.local --add $GIT_CREDENTIAL_KEY "!$HOME/.local/bin/gh auth git-credential"
git config --file $HOME/.gitconfig.user.local credential.https://github.com.useHttpPath true
print_success "git uses gh for HTTPS authentication to github.com"

setup_agent_config
setup_claude_code_config
setup_codex_config

# Claude Codeのリモートコントロール（任意）
# ~/.claude/settings.jsonはmacOSと共有しているため、この端末だけで有効にする設定は
# 管理設定（/etc/claude-code）のドロップインとして置く。
# 有効にするかは最初の1回だけ確認し、設置済みなら聞かない（無効に戻すにはファイルを消す）
print_section "Claude Code Remote Control"
REMOTE_CONTROL_SRC=$SCRIPT_DIR/claude-code/managed-settings.d/10-remote-control.json
REMOTE_CONTROL_DEST=/etc/claude-code/managed-settings.d/10-remote-control.json
if cmp -s $REMOTE_CONTROL_SRC $REMOTE_CONTROL_DEST; then
  print_success "Remote Control is already enabled"
else
  ENABLE_REMOTE_CONTROL=''
  if [[ -e $REMOTE_CONTROL_DEST ]]; then
    # 以前に有効化を選んでいるので、確認せずにリポジトリの内容へ揃える
    ENABLE_REMOTE_CONTROL=y
  elif [[ -t 0 ]]; then
    read -r "ENABLE_REMOTE_CONTROL?Enable Claude Code Remote Control for all sessions on this machine? [y/N] "
  fi

  if [[ $ENABLE_REMOTE_CONTROL == [yY]* ]]; then
    # root所有の設定なのでsymlinkにせずコピーする（sshdと同じ理由）
    if sudo install -D -o root -g root -m 0644 $REMOTE_CONTROL_SRC $REMOTE_CONTROL_DEST; then
      print_success "Remote Control enabled ($REMOTE_CONTROL_DEST)"
    else
      print_error "Failed to enable Remote Control"
    fi
  else
    print_info "Skipped enabling Remote Control"
  fi
fi

# Custom commands
# $HOME/.local/bin is already on $PATH via zsh/.zshrc
print_section "Custom Commands"
link_config $SCRIPT_DIR/bin/gen-linux-git-signkey $HOME/.local/bin/gen-linux-git-signkey
link_config $SCRIPT_DIR/bin/sync-agent-config $HOME/.local/bin/sync-agent-config
# リンクを張るだけで、定期実行は有効にしない。ghのトークンとClaude Codeのログインが
# 済んでから、手で`linux-issue-runner install`を実行する（docs/ubuntu.md「linux-issue-runnerの使い方」）
link_config $SCRIPT_DIR/bin/linux-issue-runner $HOME/.local/bin/linux-issue-runner
link_config $SCRIPT_DIR/bin/linux-claude-open $HOME/.local/bin/linux-claude-open

# ---------------------------------------------------------------------------
# SSH
# ---------------------------------------------------------------------------

print_section "SSH Configuration"

# authorized_keys
# macOSと違って上書きしない。今の接続に使っている鍵がリポジトリの一覧に
# 無いと、下でパスワード認証を止めたあとに締め出されるため、足りない鍵を追記するだけにする
mkdir -p $HOME/.ssh
chmod 700 $HOME/.ssh
AUTHORIZED_KEYS=$HOME/.ssh/authorized_keys
touch $AUTHORIZED_KEYS
chmod 600 $AUTHORIZED_KEYS
while IFS= read -r line; do
  [[ -z $line || $line == \#* ]] && continue
  # 種別と鍵本体で照合する（コメント欄の違いは無視する）
  key_body=$(echo "$line" | awk '{ print $1 " " $2 }')
  if ! grep -qF -- "$key_body" $AUTHORIZED_KEYS; then
    # 末尾に改行が無いファイルへ追記すると行が繋がってしまう
    [[ -s $AUTHORIZED_KEYS && -n "$(tail -c1 $AUTHORIZED_KEYS)" ]] && echo >> $AUTHORIZED_KEYS
    echo "$line" >> $AUTHORIZED_KEYS
    print_success "Added a key to authorized_keys ($(echo "$line" | awk '{ print $3 }'))"
  fi
done < $SCRIPT_DIR/ssh/authorized_keys

# sshd configuration
# リポジトリの一覧にある鍵は複数の端末で共有している鍵で、接続元の端末が
# それを持っているとは限らない。それ以外の鍵、つまりssh-copy-idでこの端末に
# 登録した鍵が1つも無いままパスワード認証を止めると、共有の鍵を持たない端末から
# 締め出されるので、sshdの変更を見送る
REPO_KEY_BODIES=$(grep -vE '^[[:space:]]*(#|$)' $SCRIPT_DIR/ssh/authorized_keys | awk '{ print $1 " " $2 }')
OWN_KEY_COUNT=$(grep -vE '^[[:space:]]*(#|$)' $AUTHORIZED_KEYS | awk '{ print $1 " " $2 }' \
  | grep -cvxF -- "$REPO_KEY_BODIES")
SSHD_DROPIN_SRC=$SCRIPT_DIR/sshd/ubuntu/10-dotfiles.conf
SSHD_DROPIN_DEST=/etc/ssh/sshd_config.d/10-dotfiles.conf
if (( OWN_KEY_COUNT == 0 )); then
  print_warning "Skipped the sshd configuration: $AUTHORIZED_KEYS has no key of your own"
  print_info "Register the key you log in with from macOS (ssh-copy-id), then run this script again"
elif sudo cmp -s $SSHD_DROPIN_SRC $SSHD_DROPIN_DEST; then
  print_success "sshd configuration is already up to date"
else
  # root所有の設定なのでsymlinkにせずコピーする（init-mac.zshと同じ理由）
  # バックアップは.confで終わらない名前にして、Includeの対象から外す
  SSHD_BACKUP=''
  if sudo test -e $SSHD_DROPIN_DEST; then
    SSHD_BACKUP="$SSHD_DROPIN_DEST.bak.$(date +%Y%m%d%H%M%S)"
    sudo cp $SSHD_DROPIN_DEST $SSHD_BACKUP
    print_warning "Existing sshd drop-in backed up to $SSHD_BACKUP"
  fi
  sudo cp $SSHD_DROPIN_SRC $SSHD_DROPIN_DEST
  sudo chown root:root $SSHD_DROPIN_DEST
  sudo chmod 644 $SSHD_DROPIN_DEST

  # socket activationではssh.serviceが最初の接続まで起動しないため、
  # 権限分離用の/run/sshdがまだ無いことがある。無いとsshd -tが失敗する
  sudo install -d -m 0755 /run/sshd
  if sudo sshd -t; then
    print_success "sshd configuration copied and validated"
    if has_systemd; then
      # 動いていなければ何もしない（次に起動したときに新しい設定を読む）
      sudo systemctl try-reload-or-restart ssh.service && print_success "sshd reloaded"
      print_warning "Keep this session open and check that a new SSH login works"
    else
      print_warning "systemd is not running - skipped reloading sshd"
    fi
  else
    # 壊れた設定を残すと次のsshd起動で誰も入れなくなるので元に戻す
    if [[ -n $SSHD_BACKUP ]]; then
      sudo mv $SSHD_BACKUP $SSHD_DROPIN_DEST
    else
      sudo rm -f $SSHD_DROPIN_DEST
    fi
    print_error "sshd -t rejected the configuration - restored the previous state"
  fi
fi

# Allowed signers for commit signature verification
# git log --show-signature が参照する署名者リスト（init-mac.zshと同じ）
if [[ -e $HOME/.ssh/allowed_signers && ! -L $HOME/.ssh/allowed_signers ]]; then
  backup_path="$HOME/.ssh/allowed_signers.bak.$(date +%Y%m%d%H%M%S)"
  cp $HOME/.ssh/allowed_signers $backup_path
  print_warning "Existing allowed_signers backed up to $backup_path"
fi
link_config $SCRIPT_DIR/git/allowed_signers $HOME/.ssh/allowed_signers

# ---------------------------------------------------------------------------
# Git signing key
# ---------------------------------------------------------------------------

# Git commit signing key (ed25519)
# 鍵は署名専用で、GitHubへの登録は手作業（gen-linux-git-signkeyの冒頭のコメント参照）。
# user.email が未設定の初回は allowed_signers への追記がスキップされるので、
# ~/.gitconfig.user.local を編集したあとに再実行する
print_section "Git Signing Key (ed25519)"
if ! $HOME/.local/bin/gen-linux-git-signkey; then
  print_warning "Could not finish setting up the git signing key"
  print_info "Edit ~/.gitconfig.user.local, then run: gen-linux-git-signkey"
fi

# ---------------------------------------------------------------------------
# Misc
# ---------------------------------------------------------------------------

# iTerm2 shell integration install
# macOSのiTerm2からSSHで入ったときも、リモート側で読み込めば機能する
install_iterm2_shell_integration

print_section "System Configuration"
if has_systemd; then
  if [[ "$(timedatectl show -p Timezone --value)" == Asia/Tokyo ]]; then
    print_success "Timezone is already Asia/Tokyo"
  else
    sudo timedatectl set-timezone Asia/Tokyo && print_success "Timezone set to Asia/Tokyo"
  fi
else
  print_warning "systemd is not running - skipped setting the timezone"
fi

print_section "Setup Complete"
print_success "Ubuntu environment setup completed successfully!"
print_info "Log in again to apply the login shell and the docker group"
