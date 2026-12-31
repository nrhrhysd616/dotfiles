#!/bin/zsh
# Claude Code のセッションに「org/repository/識別子+番号」の名前を付ける（例: nrhrhysd616/dotfiles/u00）。
# 識別子は Ubuntu が u、macOS が m。Remote Control の一覧で、どの端末のどのリポジトリかを見分けるため。
#
#   session-name.zsh                   SessionStart hook。入力の JSON を読み、sessionTitle を返す
#   session-name.zsh --launch [引数]   番号を取り、--name を付けて claude を起動する（.zshrc の claude 関数が使う）
#
# 起動の経路が2つあるのは、対話セッションの Remote Control では、フックの sessionTitle が最初の発言まで一覧に
# 出ないため（2026-12-31 に v2.1.358 で実測）。--name なら接続した直後から出る。--name を付けない起動
# （再開・サーバーモード・プロンプト付きなど）には、フックが名前を付ける。
#
# 番号は、使っている claude の PID と起動時刻を <状態の置き場所>/org/repository/<番号> に書いて押さえる。
# そのプロセスが居なければ空きとみなすので、終了時の後始末は要らず、異常終了しても番号は残らない。
# /clear ではプロセスが変わらないため、番号もそのまま残る。
#
# 名前を付けられないときは何も出力しない。どの場合もセッションの起動は妨げない。

emulate -L zsh
setopt extended_glob
zmodload zsh/system

state_root=${XDG_STATE_HOME:-$HOME/.local/state}/claude-session-name
[[ $OSTYPE == darwin* ]] && machine=m || machine=u

# $1 のフォルダの org/repository を REPLY に入れる。ghq の管理外なら失敗する。
# git の共通ディレクトリから求めるので、サブフォルダや worktree でも元のリポジトリになる
repo_slug() {
  local common main root
  common=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  main=${${common%%/.git(/*|)}:A}
  for root in ${(f)"$(git config --path --get-all ghq.root 2>/dev/null)"}; do
    REPLY=${main#${root:A}/github.com/}
    [[ $REPLY != $main && $REPLY == [^/]##/[^/]## ]] && return 0
  done
  return 1
}

# PID $1 の起動時刻を REPLY に入れる。プロセスが居なければ失敗する。PID の使い回しを見分けるために使う
process_start() {
  local stat
  if [[ -d /proc/self ]]; then
    # ps の lstart は時計の補正で1秒ずれることがあるので、カーネルの値（22番目）を読む。
    # 2番目のプロセス名は空白や括弧を含みうるため、最後の ) より後ろで数える
    stat=$(cat /proc/$1/stat 2>/dev/null) || return 1
    REPLY=${${=stat##*\) }[20]}
  else
    REPLY=$(LC_ALL=C ps -o lstart= -p $1 2>/dev/null)
  fi
  [[ -n $REPLY ]]
}

# PID $1 が使う番号を決めて押さえ、REPLY に入れる。
# $2: リポジトリの状態を置くディレクトリ、$3: 優先する番号（空なら一番小さい空き番号）
claim_number() {
  local pid=$1 dir=$2 wanted=$3 start lock_fd file n chosen=''
  local -a holder
  local -A used
  process_start $pid || return 1
  start=$REPLY
  mkdir -p $dir && : >>$dir/.lock || return 1
  # 同時に起動しても重ならないようにする。flock コマンドは macOS に無いので zsh の機能を使う。
  # 異常終了すれば OS がロックを外す。再試行の間隔（-i）は既定だと1秒で、数個の同時起動でも時間切れになる
  zsystem flock -t 3 -i 0.05 -f lock_fd $dir/.lock || return 1
  {
    for file in $dir/[0-9][0-9](N); do
      holder=("${(@f)$(<$file)}")
      if [[ $holder[1] != $pid ]] && process_start $holder[1] && [[ $REPLY == $holder[2] ]]; then
        used[$file:t]=1
      else
        # 終了したプロセスの番号と、自分が前に取った番号（/resume で別の会話へ移ったとき）は空きに戻す
        rm -f $file
      fi
    done
    for n in $wanted {00..99}; do
      (( $+used[$n] )) || { chosen=$n; break }
    done
    [[ -n $chosen ]] && print -l -- $pid $start >$dir/$chosen || chosen=''
  } always {
    zsystem flock -u $lock_fd
  }
  REPLY=$chosen
  [[ -n $chosen ]]
}

# --- 起動 -----------------------------------------------------------------
if [[ $1 == --launch ]]; then
  shift
  name_args=()
  # 名前を付けるのは、新しい対話セッションを開くときだけ。先頭がオプションでなければ、サブコマンド
  # （mcp・update など）かプロンプトなので任せる（プロンプトなら発言がすぐ送られ、フックの名前が一覧に出る）。
  # 再開は元の番号に戻すためフックに任せ、名前の指定や -p などがあるときも何も足さない
  skip='--(name|print|resume|continue|from-pr|teleport|fork-session|cloud|bg|background|desktop|remote-control|help|version)(|=*)|-[^-]#[ncprhv]*'
  if [[ -t 0 && -t 1 && ( $# == 0 || $1 == -* ) ]] && (( ! ${#${(M)@:#${~skip}}} )) && repo_slug $PWD; then
    slug=$REPLY
    # このあと exec するので、このスクリプトの PID がそのまま claude の PID になる
    claim_number $$ $state_root/$slug '' 2>/dev/null && name_args=(--name $slug/$machine$REPLY)
  fi
  exec claude $name_args "$@"
fi

# --- SessionStart hook ------------------------------------------------------
[[ $CLAUDE_PID == <-> ]] || exit 0
# claude -p（linux-issue-runner など）は対象外。サーバーモードのセッションも同じ sdk-cli なので、引数で見分ける
if [[ $CLAUDE_CODE_ENTRYPOINT == sdk-* ]]; then
  [[ "$(ps -ww -o args= -p $CLAUDE_PID 2>/dev/null)" == *' --sdk-url '* ]] || exit 0
fi

input=$(cat)
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
title=$(jq -r '.session_title // empty' <<<"$input" 2>/dev/null)
[[ -n $cwd ]] && repo_slug $cwd || exit 0
slug=$REPLY

# このスクリプトが付けた形の名前なら、その番号を優先する。ほかの名前は /rename や --name によるものなので残す
wanted=''
if [[ -n $title ]]; then
  # ${machine} の波括弧は必須。無いと zsh が [0-9] を添字として読む
  [[ $title == $slug/${machine}[0-9][0-9] ]] || exit 0
  wanted=${title: -2}
fi

claim_number $CLAUDE_PID $state_root/$slug $wanted 2>/dev/null || exit 0
name=$slug/$machine$REPLY
# 再開で番号が変わったとき、対話セッションの Remote Control の一覧は元の名前のまま残る（実測）。
# フックからは直せないので、直し方を知らせる
message=''
[[ -n $wanted && $wanted != $REPLY ]] &&
  message="セッション名を $name に変えました（$title は別のセッションが使用中）。Remote Control の一覧にも反映するには /rename $name を実行してください。"
jq -n --arg title $name --arg message "$message" \
  '{hookSpecificOutput: {hookEventName: "SessionStart", sessionTitle: $title}}
    + if $message == "" then {} else {systemMessage: $message} end'
exit 0
