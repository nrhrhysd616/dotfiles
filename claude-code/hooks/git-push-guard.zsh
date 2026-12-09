#!/bin/zsh
# PreToolUse hook: git push の送り先が main / release / release/* なら確認（ask）を出す。
#
# settings.json の permissions では git push を allow している。権限ルールはコマンド文字列にしか
# マッチしないため、`git push` や `git push origin HEAD` のように送り先ブランチが文字列に
# 現れない push を止められない。そこでこのフックが実際の送り先を解決して判定する。
# フックの ask は権限ルールの allow より先に評価され、auto mode でも分類器ではなく人に確認が回る。
#
# 判定できないとき（git リポジトリ外など）は何も出力せず、通常の権限フローに任せる。
#
# 判定は入力の cwd を起点にし、コマンド中の `cd <dir> && git push` も追う（worktree への cd を
# 追わないと、cwd 側のブランチで誤判定する）。サブシェル `( ... )` の中の cd は外に効かず、
# 追うと判定が複雑になるため、git push を含むコマンドでのサブシェルは deny して書き直させる。

emulate -L zsh
setopt extended_glob

input=$(cat)
cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[[ -n $cmd ]] || exit 0
[[ -n $cwd && -d $cwd ]] && cd -- "$cwd"

decide() {
  jq -n --arg decision "$1" --arg reason "$2" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: $decision,
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}
ask() { decide ask "$1" }
deny() { decide deny "$1" }

is_protected() {
  local ref=${1#+}
  ref=${ref#refs/heads/}
  [[ $ref == (main|release|release/*) ]]
}

# git -C の指定先で git を実行する
# zsh は ${gitdir:+-C "$gitdir"} を単語分割せず '-C <dir>' の1語にするため、-C とパスを別々に展開する
git_in() { git ${gitdir:+-C} ${gitdir:+"$gitdir"} "$@" 2>/dev/null }

# words は引用符を外した後の語で、チルダは展開されていない。cd・git -C に渡す前に先頭の ~ を展開する
expand_tilde() { print -r -- "${1/#\~/$HOME}" }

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

# サブシェル内の cd は外に効かず追えないため、git push と併用されていれば書き直させる
lparen='('
if (( ${words[(Ie)push]} )) && (( ${words[(Ie)$lparen]} )); then
  deny "git push を含むコマンドでサブシェル ( ... ) は使えません（送り先を判定できないため）。cd <dir> && git push か git -C <dir> push に書き直してください"
fi

i=1
while (( i <= ${#words} )); do
  # コマンドの先頭（全体の先頭か演算子の直後）にある語だけを見る。`echo git push` は対象外
  if (( i > 1 )) && (( ! ${operators[(Ie)${words[i-1]}]} )); then
    (( i++ )); continue
  fi
  # cd / pushd は後続の git の実行場所を変えるので、フックも同じ場所へ移動する
  if [[ ${words[i]} == (cd|pushd) ]]; then
    (( i++ ))
    [[ ${words[i]} == -- ]] && (( i++ ))
    if (( i <= ${#words} )) && (( ! ${operators[(Ie)${words[i]}]} )); then
      dir=$(expand_tilde "${words[i]}")
      [[ -d $dir ]] && cd -- "$dir"
    else
      cd ~
    fi
    continue
  fi
  if [[ ${words[i]} != git ]]; then
    (( i++ )); continue
  fi
  (( i++ ))
  gitdir=
  # git のグローバルオプションを読み飛ばす
  while (( i <= ${#words} )) && [[ ${words[i]} == -* ]]; do
    case ${words[i]} in
      -C) gitdir=$(expand_tilde "${words[i+1]}"); (( i += 2 )) ;;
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
