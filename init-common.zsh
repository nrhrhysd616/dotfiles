#!/usr/bin/env zsh
#
# init-common.zsh - init-mac.zsh と init-ubuntu.zsh が共有する部品
#
# 単体では実行しない。各初期化スクリプトが SCRIPT_DIR（このリポジトリの
# ルートの絶対パス）を設定してから source する。
# OS ごとに違う処理（パッケージの入れ方、SSH、システム設定）は各スクリプトに置き、
# ここには両 OS で同じふるまいをするものだけを置く。

# Define colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Helper functions for better output
function print_section() {
  echo "\n${BLUE}=== $1 ===${NC}"
}

function print_info() {
  echo "${BLUE}ℹ $1${NC}"
}

function print_success() {
  echo "${GREEN}✓ $1${NC}"
}

function print_warning() {
  echo "${YELLOW}⚠ $1${NC}"
}

function print_error() {
  echo "${RED}✗ $1${NC}"
}

# Create a symlink with validation
# Skips when the destination's parent directory does not exist (ex. app not installed)
# and reports failure instead of always printing success
# @param src Source path in this repository (absolute path)
# @param dest Destination path (absolute path)
function link_config() {
  local src=$1
  local dest=$2
  local dest_dir=$(dirname "$dest")

  if [ ! -d "$dest_dir" ]; then
    print_warning "Skipped linking $dest ($dest_dir not found)"
    return 1
  fi

  if ln -nfs "$src" "$dest"; then
    print_success "Linked $dest"
  else
    print_error "Failed to link $dest"
    return 1
  fi
}

# Enhanced install command function
# @param name Display name (ex. 'Git')
# @param command Command name (ex. 'git')
# @param checkCommand Command to check if installed (ex. 'brew list --formula git')
# @param installCommand Command to install (ex. 'brew install git')
# @param updateCommand Command to update if already installed (ex. 'brew upgrade git') [optional]
function install_command() {
  local name=$1
  local command=$2
  local checkCommand=$3
  local installCommand=$4
  local updateCommand=${5:-""}

  print_info "Checking ${name}... "

  if eval "$checkCommand" &>/dev/null; then
    if [[ -n "$updateCommand" ]]; then
      print_info "Already installed. Updating... "
      if eval "$updateCommand"; then
        print_success "Updated successfully!"
        return 0
      else
        print_error "Update failed"
        return 1
      fi
    else
      print_success "Already installed, skipping update"
      return 0
    fi
  else
    print_info "Installing... "
    if eval "$installCommand"; then
      print_success "Installed successfully!"
      return 0
    else
      print_error "Installation failed"
      return 1
    fi
  fi
}

# ---------------------------------------------------------------------------
# mise-managed tools
# ---------------------------------------------------------------------------

function install_mise_tools() {
  print_section "Installing mise-managed tools"

  # Python install via mise
  install_command 'Python (latest)' 'python' 'mise which python' 'mise use -g python@latest' 'mise use -g python@latest'

  # Node.js install via mise
  install_command 'Node.js (latest LTS)' 'node' 'mise which node' 'mise use -g node@lts' 'mise use -g node@lts'

  # pnpm install via mise
  install_command 'pnpm' 'pnpm' 'mise which pnpm' 'mise use -g pnpm@latest' 'mise use -g pnpm@latest'

  # Bun install via mise
  # @see https://bun.sh/docs/installation
  install_command 'Bun' 'bun' 'mise which bun' 'mise use -g bun@latest' 'mise use -g bun@latest'

  # Go install via mise
  install_command 'Go' 'go' 'mise which go' 'mise use -g go@latest' 'mise use -g go@latest'

  # Ruby install via mise (CocoaPodsなどiOSビルドのツールが必要とする)
  # checkCommandに `mise which` を使うのが重要
  # コマンドの有無で判定すると、OS標準の /usr/bin/ruby を拾って
  # 「インストール済み」と誤判定する (Homebrewの判定に brew list を使うのと同じ理由)
  install_command 'Ruby (latest)' 'ruby' 'mise which ruby' 'mise use -g ruby@latest' 'mise use -g ruby@latest'

  # Terraform install via mise
  install_command 'Terraform' 'terraform' 'mise which terraform' 'mise use -g terraform@latest' 'mise use -g terraform@latest'
}

# ---------------------------------------------------------------------------
# Java (SDKMAN)
# ---------------------------------------------------------------------------

# Resolve the latest available Amazon Corretto version for a major version
# Falls back to a pinned version if SDKMAN resolution fails,
# because pinned patch versions eventually disappear from SDKMAN
# @param major Java major version (ex. '11')
# @param fallback Pinned version identifier (ex. '11.0.29-amzn')
function sdk_latest_java() {
  local major=$1
  local fallback=$2
  # 識別子は表の最後の列にあるので、"| " の直後から一致させる。
  # 単に \b で区切ると "26.0.2.0+11.1-amzn" の途中から "11.1-amzn" を拾ってしまう
  local resolved=$(sdk list java 2>/dev/null | grep -oE "\| ${major}(\.[0-9]+)+-amzn" | head -1)
  resolved=${resolved#| }
  echo ${resolved:-$fallback}
}

# Link ~/.local/share/java/jdk-<major> to the newest installed patch version
# エディタ設定(vscode/settings.json)はこのリンクを参照するため、パッチ更新で設定を書き換えずに済む
# リンク先はsdk listの解決結果ではなくインストール済みの最新から選ぶ
# (オフラインでfallbackの古い版が返っても、リンクが古い版へ巻き戻らないようにするため)
# SDKMANのcandidates配下に置かないのは、sdk listがローカルのバージョンとして表示してしまうため
# @param major Java major version (ex. '21')
function link_java_major() {
  local major=$1
  local link_dir="$HOME/.local/share/java"
  # n: 数値順に並べる (11.0.9 < 11.0.29)、/: ディレクトリのみ、N: 一致しなければ空
  local installed=(${SDKMAN_DIR:-$HOME/.sdkman}/candidates/java/${major}.*-amzn(N/n))

  if (( ${#installed} == 0 )); then
    print_warning "Skipped linking jdk-$major (no Java $major installed)"
    return 1
  fi

  mkdir -p "$link_dir"
  link_config "${installed[-1]}" "$link_dir/jdk-$major"
}

# Install Amazon Corretto 11/17/21 and make 21 the default
# Requires the sdk command (SDKMAN is installed and sourced via .zshrc)
function install_java() {
  print_section "Installing Java"

  # Java 18はサポート終了済み(セキュリティ修正が出ない)のため導入しない
  local java11=$(sdk_latest_java 11 11.0.32-amzn)
  local java17=$(sdk_latest_java 17 17.0.20-amzn)
  local java21=$(sdk_latest_java 21 21.0.12-amzn)
  install_command 'Java 11' 'java11' "sdk home java $java11" "sdk install java $java11"
  install_command 'Java 17' 'java17' "sdk home java $java17" "sdk install java $java17"
  install_command 'Java 21' 'java21' "sdk home java $java21" "sdk install java $java21"
  link_java_major 11
  link_java_major 17
  link_java_major 21
  sdk default java "$java21"
}

# ---------------------------------------------------------------------------
# Configuration files
# ---------------------------------------------------------------------------

function setup_git_config() {
  link_config $SCRIPT_DIR/git/.gitconfig $HOME/.gitconfig
  link_config $SCRIPT_DIR/git/.gitignore_global $HOME/.gitignore_global
  # 全リポジトリ共通のフック置き場 (.gitconfigのcore.hooksPathが指す)
  link_config $SCRIPT_DIR/git/hooks $HOME/.git-hooks
  if [ ! -f $HOME/.gitconfig.user.local ]; then
    cp $SCRIPT_DIR/git/.gitconfig.user.local $HOME/
  fi
  print_success "Git configuration files created"
}

# AWS CLI configuration
# Copy instead of symlink: the config holds an account-specific ARN
# and this repository is public
function setup_aws_config() {
  mkdir -p $HOME/.aws
  if [ ! -f $HOME/.aws/config ]; then
    cp $SCRIPT_DIR/aws/config $HOME/.aws/config
    print_success "AWS configuration file created"
  else
    print_success "AWS configuration file already exists"
  fi
}

# iTerm2 shell integration
# .zshrcが読み込むファイルなので、HTTPエラーのページや途中で切れた内容を置かないよう、
# 一時ファイルへ取得し、成功したときだけ置き換える
function install_iterm2_shell_integration() {
  local dest=$HOME/.iterm2_shell_integration.zsh
  local tmp=$(mktemp)
  if curl -fsSL https://iterm2.com/shell_integration/zsh -o "$tmp" && cat "$tmp" > "$dest"; then
    print_success "iTerm2 shell integration installed"
  else
    print_warning "Skipped iTerm2 shell integration (download failed)"
  fi
  rm -f "$tmp"
}

# ---------------------------------------------------------------------------
# Agent shared configuration (Claude Code / Codex)
# ---------------------------------------------------------------------------

# Create an empty knowledge index when one does not exist yet.
# The private and local layers are not tracked by this repository, but
# ~/.claude/CLAUDE.md and codex/hooks.json read their indexes unconditionally, so
# the files have to exist. Never overwrite: the content is written by hand over time.
function init_knowledge_index() {
  local dest=$1
  local label=$2

  if [ -f "$dest" ]; then
    print_success "Knowledge index already exists ($dest)"
    return 0
  fi

  mkdir -p "$(dirname "$dest")"
  cat > "$dest" <<EOF
# ナレッジ索引（${label}）

<!--
  1トピック1行。「いつ読むか」のトリガーを必ず書く。
  書き方は ~/.agents/README.md と knowledge スキルを参照。
-->
EOF
  print_success "Knowledge index created ($dest)"
}

# Point the private knowledge layer at an empty directory when the private
# repository is unavailable. ~/.claude/CLAUDE.md imports that layer's index
# unconditionally, so the path has to resolve to something.
# It must stay a symlink, never a real directory: `ln -nfs` only refuses to
# follow a *symlinked* directory, so a real one here would swallow the link
# once the repository does become available on this machine.
function link_private_knowledge_fallback() {
  mkdir -p $HOME/.agents/knowledge-private-unavailable
  link_config $HOME/.agents/knowledge-private-unavailable $HOME/.agents/knowledge/private
}

# Link each skill directly under a skills directory the agents scan
# (~/.claude/skills, ~/.agents/skills).
# Both agents document only <dir>/<name>/SKILL.md, with <name> allowed to be a
# symlink; whether nested folders are scanned is undocumented. So each skill
# gets its own link instead of linking the whole folder, which also lets
# several repositories (shared and private) feed the same directory.
# @param dest Skills directory the agent scans (absolute path)
# @param ... Skill source directories; later ones win on a name clash
function link_agent_skills() {
  local dest=$1
  shift

  # Older setups linked the whole directory to agents/skills. Removing a
  # symlink never touches its target, so the repository is left as is.
  if [ -L "$dest" ]; then
    rm "$dest"
  fi
  mkdir -p "$dest"

  # Drop links whose skill was deleted or renamed in its repository
  local link
  for link in "$dest"/*(N@); do
    if [ ! -e "$link" ]; then
      rm "$link"
      print_info "Removed stale skill link $link"
    fi
  done

  local src_dir skill
  for src_dir in "$@"; do
    for skill in "$src_dir"/*(N/); do
      [ -f "$skill/SKILL.md" ] || continue
      # A real directory here is not ours (ex. synced/ from claude.ai);
      # `ln -nfs` would create the link inside it instead of replacing it
      if [ -e "$dest/${skill:t}" ] && [ ! -L "$dest/${skill:t}" ]; then
        print_warning "Skipped linking $dest/${skill:t} (a real directory exists)"
        continue
      fi
      link_config "$skill" "$dest/${skill:t}"
    done
  done
}

# Rules, knowledge and skills live under ~/.agents so both agents share them.
# ~/.claude entries point straight at the repository instead of going through
# ~/.agents: two-level symlinks are not documented as resolvable.
function setup_agent_config() {
  print_section "Agent Shared Configuration"
  mkdir -p $HOME/.agents/rules $HOME/.agents/knowledge $HOME/.agents/knowledge-local
  mkdir -p $HOME/.claude/rules $HOME/.codex

  link_config $SCRIPT_DIR/agents/AGENTS.md $HOME/.agents/AGENTS.md
  link_config $SCRIPT_DIR/agents/AGENTS.md $HOME/.codex/AGENTS.md
  # claude-code/CLAUDE.md などが体系の説明として ~/.agents/README.md を指している
  link_config $SCRIPT_DIR/agents/README.md $HOME/.agents/README.md
  link_config $SCRIPT_DIR/agents/rules $HOME/.agents/rules/shared
  link_config $SCRIPT_DIR/agents/rules $HOME/.claude/rules/shared
  link_config $SCRIPT_DIR/agents/knowledge $HOME/.agents/knowledge/shared

  # Private knowledge repository
  # Holds work/personal knowledge that must not land in this public repository.
  # A machine without access to it still has to finish setup, so failures here
  # are warnings and the layer is simply left empty.
  local private_repo='github.com/nrhrhysd616/agent-knowledge-private'
  local private_dir=''
  if command -v ghq &>/dev/null; then
    private_dir="$(ghq root)/$private_repo"
    if [ ! -d "$private_dir" ]; then
      # Check access with gh first. `ghq get` on a repository that is missing or
      # unreachable blocks waiting for credentials and stalls the whole setup,
      # so it must never be the thing that discovers the repository is absent.
      if gh repo view "${private_repo#github.com/}" &>/dev/null; then
        # GitHub との通信は macOS が SSH（ssh/config）、Ubuntu が HTTPS（gh の credential helper）。
        # ghq の既定は HTTPS で、gh auth login で選んだプロトコルも見ないため、macOS では -p で SSH にする
        local ghq_get_options=()
        [[ $OSTYPE == darwin* ]] && ghq_get_options=(-p)
        GIT_TERMINAL_PROMPT=0 ghq get "${ghq_get_options[@]}" "$private_repo" ||
          print_warning "Skipped private knowledge (clone failed)"
      else
        print_warning "Skipped private knowledge (no access to $private_repo)"
      fi
    fi
    if [ -d "$private_dir" ]; then
      link_config "$private_dir/rules" $HOME/.agents/rules/private
      link_config "$private_dir/rules" $HOME/.claude/rules/private
      link_config "$private_dir/knowledge" $HOME/.agents/knowledge/private
    else
      link_private_knowledge_fallback
    fi
  else
    print_warning "Skipped private knowledge (ghq not found)"
    link_private_knowledge_fallback
  fi

  # Indexes for the layers no repository tracks (created only when missing)
  init_knowledge_index $HOME/.agents/knowledge/private/INDEX.md 'private・非公開'
  init_knowledge_index $HOME/.agents/knowledge-local/INDEX.md 'local・この端末限定'

  # Skills from the shared layer, plus the private one when it is on this machine
  local skill_sources=($SCRIPT_DIR/agents/skills)
  if [ -n "$private_dir" ] && [ -d "$private_dir/skills" ]; then
    skill_sources+=("$private_dir/skills")
  fi
  link_agent_skills $HOME/.claude/skills "${skill_sources[@]}"
  link_agent_skills $HOME/.agents/skills "${skill_sources[@]}"
}

# Claude Code specific configuration
function setup_claude_code_config() {
  print_section "Claude Code User Configuration"
  link_config $SCRIPT_DIR/claude-code/CLAUDE.md $HOME/.claude/CLAUDE.md
  link_config $SCRIPT_DIR/claude-code/settings.json $HOME/.claude/settings.json
  link_config $SCRIPT_DIR/claude-code/statusline.sh $HOME/.claude/statusline.sh
  mkdir -p $HOME/.claude/hooks
  link_config $SCRIPT_DIR/claude-code/hooks/github-protection-check.zsh $HOME/.claude/hooks/github-protection-check.zsh
  link_config $SCRIPT_DIR/claude-code/hooks/session-name.zsh $HOME/.claude/hooks/session-name.zsh
  # Replaced by github-protection-check.zsh. Remove the link left by older setups
  if [ -L $HOME/.claude/hooks/git-push-guard.zsh ]; then
    rm $HOME/.claude/hooks/git-push-guard.zsh
  fi
}

# Codex machine-wide configuration (/etc/codex)
# ~/.codex/config.toml へのリンクにしないのは、Codex 自身がプロジェクトの信頼などの
# 端末固有の値を書き込むため。hooks.json を /etc/codex に置くのは、ユーザーの
# ~/.codex/hooks.json と違って /hooks での承認操作が要らないため。
# root 所有の設定なので symlink にせずコピーする（claude-code/managed-settings.d と同じ）。
# 内容が同じなら sudo を呼ばないので、差分が無い限りパスワードは聞かれない
function setup_codex_config() {
  print_section "Codex Machine-wide Configuration"
  local dest_dir=/etc/codex
  local file src dest backup
  local failed=0 updated=0
  local -a files=(config.toml hooks.json rules/command-policy.rules)
  # RunCat Neo は macOS 専用。共通の hooks.json はスクリプトの存在を確認してから呼ぶ。
  if [[ $OSTYPE == darwin* ]]; then
    files+=(runcat-metrics.py)
  fi
  for file in "${files[@]}"; do
    src=$SCRIPT_DIR/codex/$file
    dest=$dest_dir/$file
    if cmp -s "$src" "$dest"; then
      print_success "$dest is already up to date"
      continue
    fi
    # このリポジトリ以外（会社の端末管理など）が置いた設定を失わないように残す
    if [ -e "$dest" ]; then
      backup="$dest.bak.$(date +%Y%m%d%H%M%S)"
      if ! sudo cp -p "$dest" "$backup"; then
        print_error "Failed to back up $dest - left unchanged"
        failed=1
        continue
      fi
      print_warning "Existing $dest backed up to $backup"
    fi
    # グループは macOS が wheel、Ubuntu が root で名前が違うので番号で指定する。
    # GNU の install -D は macOS に無いので、ディレクトリは先に作る
    if sudo install -d -o 0 -g 0 -m 0755 "$dest_dir" "$(dirname "$dest")" \
      && sudo install -o 0 -g 0 -m 0644 "$src" "$dest"; then
      print_success "Copied $dest"
      updated=1
    else
      print_error "Failed to copy $dest"
      failed=1
    fi
  done
  # 新旧のルールが同じ場合だけ旧名を探索対象外に退避する。独自の変更は残す。
  local legacy=$dest_dir/rules/dotfiles.rules
  if [[ -f $legacy ]] && cmp -s "$SCRIPT_DIR/codex/rules/command-policy.rules" "$dest_dir/rules/command-policy.rules"; then
    if ! cmp -s "$legacy" "$dest_dir/rules/command-policy.rules"; then
      print_warning "Review $legacy manually: it differs from command-policy.rules"
    elif sudo mv "$legacy" "$legacy.bak.$(date +%Y%m%d%H%M%S)"; then
      updated=1
    else
      print_error "Failed to retire $legacy"
      failed=1
    fi
  fi
  # 対話画面の codex がつなぐ常駐プロセスは、起動した時点の設定を使い続ける。
  # 作業中の codex を止めないよう、再起動はせず案内だけする
  if (( updated )); then
    print_info "If Codex is already running, finish your work and restart its background server to apply the changes:"
    print_info "  codex app-server daemon restart"
  fi
  # 1つでも配置できなければ失敗を返す（sync-agent-config の終了コードになる）
  return $failed
}
