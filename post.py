"""표준 입력의 본문을 Slack 봇 DM으로 발송

사용법: post.py
토큰: 키체인 daily-report/slack-bot-token (scope: chat:write, im:write)
"""
import json
import os
import subprocess
import sys
import urllib.parse
import urllib.request

# 받을 사용자는 run.sh 가 config.sh 에서 읽어 환경변수로 넘김
SLACK_USER_ID = os.environ.get("SLACK_USER_ID", "")


def token():
    return subprocess.run(
        ["security", "find-generic-password", "-a", "daily-report", "-s", "slack-bot-token", "-w"],
        capture_output=True, text=True,
    ).stdout.strip()


def call(method, tok, payload=None, form=None):
    """Slack Web API 호출, ok가 아니면 예외"""
    if form is not None:
        data = urllib.parse.urlencode(form).encode()
        ctype = "application/x-www-form-urlencoded"
    else:
        data = json.dumps(payload or {}).encode()
        ctype = "application/json; charset=utf-8"
    req = urllib.request.Request(
        f"https://slack.com/api/{method}", data=data,
        headers={"Authorization": f"Bearer {tok}", "Content-Type": ctype},
    )
    res = json.load(urllib.request.urlopen(req, timeout=30))
    if not res.get("ok"):
        raise RuntimeError(f"{method} 실패: {res.get('error')} {res.get('needed', '')}")
    return res


def main():
    if not SLACK_USER_ID:
        print("SLACK_USER_ID 가 없음 (config.sh)", file=sys.stderr)
        return 1
    tok = token()
    if not tok:
        print("키체인에 slack-bot-token 이 없음", file=sys.stderr)
        return 1
    text = sys.stdin.read()
    channel = call("conversations.open", tok, form={"users": SLACK_USER_ID})["channel"]["id"]
    call("chat.postMessage", tok, payload={"channel": channel, "text": text, "unfurl_links": False})
    print("본문 ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
