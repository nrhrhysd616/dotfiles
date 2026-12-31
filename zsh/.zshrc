# homebrew PATH (Apple Silicon)
# Ubuntuではこのパスが無いので何もしない（Ubuntuはaptとmiseで管理する）
if [ -e /opt/homebrew/bin/brew ]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
fi

# Alias
alias cdproject='cd ~/Documents/Project/github.com'
alias ..='cd ..'
alias ls='ls -F'
alias la='ls -A'
alias ll='ls -lh'
alias lla='ll -A'
# macOS標準のnetworkQualityを使う。Ubuntuには相当するコマンドが無い
[[ $OSTYPE == darwin* ]] && alias speedtest='networkQuality'

# historyexec command
function historyexec() {
  # コマンド履歴を番号なし(-n)降順(-r)直近500件(-500)で取得したものをfzfに渡し、複数選択なし(--no-multi)で選択したコマンドをevalで実行
  eval `history -n -r -500 | fzf --no-multi --prompt="Command history >"`
}

# fetch gitignore
function gitignore() { curl -sLw n https://www.toptal.com/developers/gitignore/api/$@ ;}

# claudeに「org/repository/u00」の形のセッション名を付けて起動する（claude-code/README.mdの「セッション名」）
function claude() {
  local launcher=~/.claude/hooks/session-name.zsh
  if [[ -x $launcher ]]; then
    $launcher --launch "$@"
  else
    command claude "$@"
  fi
}

# 補完機能の初期化（git・ghなどのタブ補完に必要）
autoload -Uz compinit && compinit

# mise (multi-language version manager)
eval "$(mise activate zsh)"

# $HOME/.local/bin PATH
export PATH="$HOME/.local/bin:$PATH"

#THIS MUST BE AT THE END OF THE FILE FOR SDKMAN TO WORK!!!
export SDKMAN_DIR="$HOME/.sdkman"
[[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"

# iTerm2 shell integration load
# macOSのiTerm2からSSHで入ったUbuntuでも機能するため、OSを問わず読み込む
[[ -s "${HOME}/.iterm2_shell_integration.zsh" ]] && source "${HOME}/.iterm2_shell_integration.zsh"

# macOS専用のアプリケーションが置くパス
if [[ $OSTYPE == darwin* ]]; then
  # Herd configurations
  [[ -d "$HOME/Library/Application Support/Herd" ]] # @see https://zsh.sourceforge.io/Doc/Release/Conditional-Expressions.html#Conditional-Expressions
  if [ $? -eq 0 ] ; then
    # Herd injected PHP binary.
    export PATH="$HOME/Library/Application Support/Herd/bin":$PATH
    # Herd injected PHP 8.3 configuration.
    export HERD_PHP_83_INI_SCAN_DIR="$HOME/Library/Application Support/Herd/config/php/83/"
  fi

  # Android Studio PATH
  export ANDROID_HOME=$HOME/Library/Android/sdk
  export PATH=$PATH:$ANDROID_HOME/emulator
  export PATH=$PATH:$ANDROID_HOME/platform-tools
fi

# Prompt
# SSHで入っているときだけ、接続先のOS名を先頭に出し、端末のタイトルも変える。
# macOSからUbuntuへ入ったとき、手元のMacのシェルと見分けるため。
# ホスト名は長いので使わず、/etc/os-releaseのID（ubuntuなど）を出す。読めなければホスト名にする
local p_remote=""
if [[ -n $SSH_CONNECTION ]]; then
  if [[ $OSTYPE == darwin* ]]; then
    typeset -g SSH_PROMPT_LABEL=macos
  else
    typeset -g SSH_PROMPT_LABEL=$(. /etc/os-release 2>/dev/null && print -r -- $ID)
  fi
  : ${SSH_PROMPT_LABEL:=%m}
  p_remote="%B%F{magenta}[$SSH_PROMPT_LABEL]%f%b "

  # 端末(iTerm2のタブ・ウィンドウ)のタイトル。コマンドが書き換えることがあるので、プロンプトのたびに戻す
  function _set_ssh_title() {
    print -Pn "\e]0;ssh: $SSH_PROMPT_LABEL\a"
  }
  autoload -Uz add-zsh-hook
  add-zsh-hook precmd _set_ssh_title
fi
local p_current="%F{green}@%2d%f"
local p_history="%F{yellow}%!%f"
local p_endmark="%B%(?,%F{green}$,%F{red}!!\$!!)%f%b"
PROMPT="$p_remote$p_current $p_history$p_endmark"


# dotfilesとagent-knowledge-privateがorigin/mainより遅れていたら、更新のコマンドを案内する
# fetchは5分に1回まで裏で行う。ログインシェルでは、1回目のログインで気づけるように最大3秒だけ完了を待つ。
# ログインシェル以外と、3秒で終わらなかったときは、手元にあるorigin/mainとだけ比べ、
# fetchの結果は次にzshを開いたときの表示に反映される。更新そのものは自動では行わない
function _notify_dotfiles_update() {
  local dotfiles=${${:-$HOME/.zshrc}:A:h:h}
  local repo behind pid
  local -a repos steps recent fetching
  for repo in $dotfiles $dotfiles:h/agent-knowledge-private; do
    [[ -d $repo/.git ]] || continue
    repos+=($repo)
    # mm-5: 更新から5分以内のファイルだけに一致する。N: 一致しなければ空
    recent=($repo/.git/FETCH_HEAD(Nmm-5))
    if (( ! $#recent )); then
      # 裏で動くので、パスフレーズやホスト鍵の確認で入力待ちにさせない
      GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='SSH_ASKPASS_REQUIRE=never ssh -o BatchMode=yes' \
        git -C $repo fetch --quiet origin </dev/null &>/dev/null &!
      fetching+=($!)
    fi
  done
  if [[ -o login ]] && (( $#fetching )); then
    zmodload zsh/zselect zsh/datetime
    local -F deadline=$(( EPOCHREALTIME + 3 ))
    for pid in $fetching; do
      # zselect -t 5: 0.05秒待つ。kill -0: プロセスが残っているかだけを調べる
      while (( EPOCHREALTIME < deadline )) && kill -0 $pid 2>/dev/null; do
        zselect -t 5
      done
    done
  fi
  for repo in $repos; do
    behind=$(git -C $repo rev-list --count HEAD..origin/main 2>/dev/null)
    if (( behind > 0 )); then
      print -P "%F{yellow}⚠ ${repo:t} が origin/main より $behind コミット遅れています%f"
      steps+=("git -C ${(D)repo} back main")
    fi
  done
  if (( $#steps )); then
    print -r -- "  次を実行してください:"
    printf '  %s\n' $steps "${(D)dotfiles}/bin/sync-agent-config"
  fi
}
# エージェントなどが端末以外から.zshrcを読むときは出さない
[[ -t 1 ]] && _notify_dotfiles_update
