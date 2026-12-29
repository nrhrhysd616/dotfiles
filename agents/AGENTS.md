# エージェント共通ガイド

ルール・ナレッジ・スキルは `~/.agents/` 配下にある。Claude Code と Codex で共有している。

応答は日本語で書く。

## 行動ルール

`~/.agents/rules/` 配下の `.md` は守るべき行動ルール。全文がセッション開始時に自動で読み込まれる。

## 参照用ナレッジ

必要になったときだけ本文を読む。索引は3つで、いずれもセッション開始時に自動で読み込まれる:

| 索引 | 範囲 |
| --- | --- |
| `~/.agents/knowledge/shared/INDEX.md` | 公開・全端末同期 |
| `~/.agents/knowledge/private/INDEX.md` | 非公開・全端末同期 |
| `~/.agents/knowledge-local/INDEX.md` | この端末限定 |

各索引は「トピック名 — いつ読むか」の1行で構成される。
トリガーに該当したら、作業前に本文を Read すること。

## 手順・ワークフロー

`~/.agents/skills/<name>/SKILL.md`。Claude Code / Codex とも自動で認識する。
各 `<name>` は shared（dotfiles）か private（`agent-knowledge-private`）のスキルへの symlink。
新しく作るときは `knowledge` スキルの手順に従うこと（ここへ直接書くとどのリポジトリにも入らない）。

## 追加・更新

`knowledge` スキルの手順に従うこと。層（公開範囲）と機構（rules / knowledge / skills）の
判定を誤ると、非公開情報が公開リポジトリに入る。
