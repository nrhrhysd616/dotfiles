"""Codex のフック入力から RunCat Neo の Custom Metrics を更新する。"""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


def recent_events(path):
    # 長い会話でも最新のターンと使用量が見つかった時点で読み取りを終える。
    with path.open("rb") as stream:
        pos = stream.seek(0, os.SEEK_END)
        fragment = b""
        while pos:
            size = min(pos, 65536)
            pos -= size
            stream.seek(pos)
            lines = (stream.read(size) + fragment).split(b"\n")
            fragment = lines.pop(0) if pos else b""
            for line in reversed(lines):
                if b'token_count' not in line and b'turn_context' not in line:
                    continue
                try:
                    yield json.loads(line)
                except (ValueError, UnicodeError):
                    continue  # 末尾の書き込みと重なることがある


def snapshot(path):
    turn = info = limits = None
    for event in recent_events(path):
        payload = event["payload"]
        if event["type"] == "turn_context":
            turn = turn or payload
        elif event["type"] == "event_msg" and payload.get("type") == "token_count":
            info = info or payload.get("info")
            rates = payload.get("rate_limits")
            if rates and rates.get("limit_id") in (None, "codex"):
                limits = limits or rates
        if turn and info:
            break
    return turn, info, limits or {}


def usage(title, percent, suffix):
    return dict(title=title, formattedValue=f"{percent:.0f}%{suffix}",
                normalizedValue=max(0, min(1, percent / 100)))


def reset_text(epoch):
    if not epoch:
        return ""
    minutes = max(0, int((epoch - time.time()) / 60))
    hours, minutes = divmod(minutes, 60)
    days, hours = divmod(hours, 24)
    remaining = f"{days}d{hours}h" if days else f"{hours}h{minutes}m" if hours else f"{minutes}m"
    return f" (resets in {remaining})"


def main():
    hook = json.load(sys.stdin)
    if not hook.get("transcript_path"):
        return
    turn, info, limits = snapshot(Path(hook["transcript_path"]))
    if not turn or not info or not info.get("model_context_window"):
        return

    used = info["last_token_usage"]["total_tokens"]
    window = info["model_context_window"]
    percent = 100 * used / window
    cwd = hook.get("cwd") or turn["cwd"]
    metrics = [
        dict(title="Model", formattedValue=turn["model"]),
        usage("Context", percent, f" ({used}/{window} tokens)"),
        dict(title="Directory", formattedValue=cwd.split("github.com/", 1)[-1]),
    ]
    branch = subprocess.run(["/usr/bin/git", "-C", cwd, "branch", "--show-current"],
                            capture_output=True, text=True, timeout=2).stdout.strip()
    if branch:
        metrics.append(dict(title="Branch", formattedValue=branch))
    for key in ("primary", "secondary"):
        rate = limits.get(key) or {}
        title = {300: "5h Usage", 10080: "7-Day Usage"}.get(rate.get("window_minutes"))
        if title and rate.get("used_percent") is not None:
            metrics.append(usage(title, rate["used_percent"], reset_text(rate.get("resets_at"))))

    data = dict(title="Codex", symbol="terminal", metricsBarValue=f"{percent:.0f}%",
                metrics=metrics, lastUpdatedDate=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
    # 複数セッションの同時更新でも RunCat が書きかけの JSON を読まないようにする。
    dest = Path.home() / ".codex" / "runcat-metrics.json"
    with tempfile.NamedTemporaryFile("w", dir=dest.parent, delete=False) as tmp:
        try:
            json.dump(data, tmp)
            tmp.close()
            os.replace(tmp.name, dest)
        finally:
            if os.path.exists(tmp.name):
                os.unlink(tmp.name)


if __name__ == "__main__":
    main()
