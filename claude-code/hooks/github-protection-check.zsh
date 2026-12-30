#!/bin/zsh
# SessionStart hook: cwd のリポジトリの既定ブランチが、GitHub 側で直 push から守られているかを確かめ、
# 守られていなければ警告する。セッションも push も止めない。
#
# 「守られている」とは、既定ブランチへの直 push を自分（多くは admin）でもすり抜けられずに拒否する設定があること:
# - ruleset: PR 必須（pull_request）か更新禁止（update）のルールがあり、その ruleset の
#   current_user_can_bypass が never
# - classic のブランチ保護: PR 必須で、admin にも適用（enforce_admins）されている。自分が admin でなければ
#   enforce_admins は問わない（既定で admin だけが除外されるため）
#
# 守られていなければ、ユーザーへ systemMessage で警告し、Claude へ additionalContext で申し送る。
# GitHub 以外の remote、git リポジトリ外、gh が無い環境では何も出力しない。
# main へ直接 push する運用のリポジトリ（direct_push_repos）も対象外。

emulate -L zsh

input=$(cat)
cwd=$(jq -r '.cwd // empty' <<<"$input")
[[ -n $cwd && -d $cwd ]] && cd -- "$cwd"

(( $+commands[gh] )) || exit 0
url=$(git remote get-url origin 2>/dev/null) || exit 0
# git@github.com:owner/repo.git / https://github.com/owner/repo(.git) / ssh://git@github.com/owner/repo.git
[[ $url =~ 'github\.com[:/]([^/]+)/([^/]+)$' ]] || exit 0
repo="${match[1]}/${match[2]%.git}"

# 数行の記録が多く、PR にすると手間に見合わないリポジトリ。警告すると直接 push しないよう指示してしまう
direct_push_repos=(nrhrhysd616/agent-knowledge-private)
(( ${direct_push_repos[(Ie)$repo]} )) && exit 0

skill_hint="必要なら protect-github-branches スキルで ruleset を作れます。"

# 警告を出して終える。$1: ユーザー向けの警告、$2: Claude への申し送り
warn() {
  # 見落とさないよう systemMessage を太字・赤にする。ANSI の色が効くのはドキュメントに記載が無く、
  # 2026-12-09 に実測で確かめた挙動。将来の版で効かなくなったら、色コードが文字のまま出ないか確認する
  jq -n --arg msg $'\e[1;31m'"$1"$'\e[0m' --arg ctx "$2" '{
    systemMessage: $msg,
    hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $ctx}
  }'
  exit 0
}
warn_unknown() {
  warn "⚠ ${repo} のブランチ保護を確認できませんでした（$1）" \
    "${repo} の既定ブランチが GitHub 側で保護されているか確認できなかった。保護されていない前提で、既定ブランチへ直接 push しないこと。"
}

api() { gh api "$@" 2>/dev/null }

info=$(api "repos/$repo" --jq '{branch: .default_branch, admin: .permissions.admin}') \
  || warn_unknown "リポジトリ情報を取得できない"
branch=$(jq -r .branch <<<"$info")
admin=$(jq -r .admin <<<"$info")

# ruleset: 既定ブランチに効いている active なルールのうち、直 push を止めるものの出どころを調べる
rules=$(api "repos/$repo/rules/branches/$branch") || warn_unknown "ruleset を取得できない"
ids=(${(f)"$(jq -r '.[] | select(.type == "pull_request" or .type == "update") | .ruleset_id // "unknown"' <<<"$rules")"})
for id in $ids; do
  [[ $id == unknown ]] && warn_unknown "ルールの出どころの ruleset が分からない"
  bypass=$(api "repos/$repo/rulesets/$id" --jq '.current_user_can_bypass // "unknown"') \
    || warn_unknown "ruleset $id を取得できない"
  [[ $bypass == never ]] && exit 0
done

# classic のブランチ保護。保護が無いと 404 になる
reasons=()
(( ${#ids} )) && reasons+=("PR 必須の ruleset はあるが、自分が bypass できる")
if protection=$(api "repos/$repo/branches/$branch/protection"); then
  if [[ $(jq -r '.required_pull_request_reviews != null' <<<"$protection") != true ]]; then
    reasons+=("ブランチ保護が PR を必須にしていない")
  elif [[ $admin == true && $(jq -r '.enforce_admins.enabled' <<<"$protection") != true ]]; then
    reasons+=("ブランチ保護が admin に適用されていない")
  else
    exit 0
  fi
fi
(( ${#reasons} )) || reasons=("PR 必須の ruleset もブランチ保護も無い")
reason=${(j:、:)reasons}
warn "⚠ ${repo} の ${branch} は GitHub 側で直 push から保護されていません（${reason}）。${skill_hint}" \
  "${repo} の既定ブランチ ${branch} は GitHub 側で直 push から保護されていない（${reason}）。${branch} へ直接 push しないこと。作業はブランチを切って PR で出す。"
