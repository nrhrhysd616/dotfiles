#!/bin/zsh
# PreToolUse hook: git push の送り先が main / release / release/* なら確認（ask）を出す。
#
# settings.json の permissions では git push を allow している。権限ルールはコマンド文字列にしか
# マッチしないため、`git push` や `git push origin HEAD` のように送り先ブランチが文字列に
# 現れない push を止められない。そこでこのフックが実際の送り先を解決して判定する。
# フックの ask は権限ルールの allow より先に評価され、auto mode でも分類器ではなく人に確認が回る。
#
# 判定できないとき（git リポジトリ外など）は何も出力せず、通常の権限フローに任せる。

emulate -L zsh
setopt extended_glob

input=$(cat)
cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[[ -n $cmd ]] || exit 0
[[ -n $cwd && -d $cwd ]] && cd -- "$cwd"

ask() {
  jq -n --arg reason "$1" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "ask",
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

is_protected() {
  local ref=${1#+}
  ref=${ref#refs/heads/}
  [[ $ref == (main|release|release/*) ]]
}

# git -C の指定先で git を実行する
git_in() { git ${gitdir:+-C "$gitdir"} "$@" 2>/dev/null }

current_branch() { git_in symbolic-ref --quiet --short HEAD }

# refspec を省略した push の送り先。upstream があればそれ、無ければ同名ブランチとみなす
check_default_destination() {
  local push_ref branch
  push_ref=$(git_in rev-parse --abbrev-ref --symbolic-full-name '@{push}')
  branch=$(current_branch)
  if [[ -n $push_ref ]] && is_protected "${push_ref#*/}"; then
    ask "git push の送り先が ${push_ref} です（保護対象: main / release / release/*）"
  fi
  if [[ -n $branch ]] && is_protected "$branch"; then
    ask "現在のブランチ ${branch} を push しようとしています（保護対象: main / release / release/*）"
  fi
}

# 1つの git push の引数を判定する
check_push() {
  local -a positionals=()
  local arg dst branch end_of_opts=0
  while (( $# )); do
    arg=$1; shift
    if (( ! end_of_opts )); then
      case $arg in
        --) end_of_opts=1; continue ;;
        --all|--mirror|--branches)
          ask "git push ${arg} はすべてのブランチ（main / release を含みうる）を送ります" ;;
        -o|--push-option|--repo|--receive-pack|--exec) shift; continue ;;
        -*) continue ;;
      esac
    fi
    positionals+=("$arg")
  done

  # 先頭はリモート、残りが refspec
  if (( ${#positionals} <= 1 )); then
    check_default_destination
    return
  fi
  for arg in "${positionals[@]:1}"; do
    if [[ $arg == *:* ]]; then
      dst=${arg#*:}
    else
      dst=${arg#+}
      if [[ $dst == HEAD ]]; then
        branch=$(current_branch)
        dst=${branch:-HEAD}
      fi
    fi
    if is_protected "$dst"; then
      ask "git push の送り先に ${dst} が含まれています（保護対象: main / release / release/*）"
    fi
  done
}

# コマンド全体をシェルの単語に分割し（演算子も1語になる）、git push ごとに判定する
words=("${(@Q)${(z)cmd}}")
operators=('&&' '||' ';' '|' '|&' '&' ';;' '(' ')' '{' '}')
i=1
while (( i <= ${#words} )); do
  # コマンドの先頭（全体の先頭か演算子の直後）にある git だけを見る。`echo git push` は対象外
  if [[ ${words[i]} != git ]] || { (( i > 1 )) && (( ! ${operators[(Ie)${words[i-1]}]} )) }; then
    (( i++ )); continue
  fi
  (( i++ ))
  gitdir=
  # git のグローバルオプションを読み飛ばす
  while (( i <= ${#words} )) && [[ ${words[i]} == -* ]]; do
    case ${words[i]} in
      -C) gitdir=${words[i+1]}; (( i += 2 )) ;;
      -c|--git-dir|--work-tree|--namespace) (( i += 2 )) ;;
      *) (( i++ )) ;;
    esac
  done
  [[ ${words[i]} == push ]] || continue
  (( i++ ))
  args=()
  while (( i <= ${#words} )) && (( ! ${operators[(Ie)${words[i]}]} )); do
    args+=("${words[i]}")
    (( i++ ))
  done
  check_push "${args[@]}"
done

exit 0
