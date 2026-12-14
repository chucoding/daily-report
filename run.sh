#!/bin/bash
# 평일 13:20 일일 작업 보고 루틴 (launchd에서 실행)
# 집계 구간: 전 영업일 14:00 ~ 당일 13:20, 월요일은 금요일 14:00부터
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
DIR="$(cd "$(dirname "$0")" && pwd)"
# 개인 설정(계정, 저장소 위치, Jira, Slack)은 git 에 올리지 않는 config.sh 에 둠. 예시는 config.example.sh
if [ ! -f "$DIR/config.sh" ]; then echo "config.sh 가 없음. config.example.sh 를 복사해 채울 것" >&2; exit 1; fi
. "$DIR/config.sh"
. "$DIR/lib.sh"
export GIT_AUTHOR GH_LOGIN GH_OWNER SLACK_USER_ID JIRA_SITE
# Jira REST 인증 파일. 비우면 Jira 를 조회하지 않고, 조회하지 않았다는 안내만 원자료에 남김
export JIRA_CONFIG="${JIRA_CONFIG:-}"
export REPO_ROOTS_LIST="$(printf '%s\n' "${REPO_ROOTS[@]}")"
TODAY=$(date "+%Y-%m-%d")
LOG="$DIR/logs/$TODAY.log"

# 주말에는 실행하지 않음
DOW=$(date "+%u")
[ "$DOW" -ge 6 ] && exit 0

if [ "$DOW" -eq 1 ]; then BACK=3; else BACK=1; fi
START="$(date -v-${BACK}d "+%Y-%m-%d") 14:00"
END="$TODAY 13:20"

{
  echo "=== $(date) 실행: $START ~ $END"
  RAW=$("$DIR/collect.sh" "$START" "$END")
  PROMPT=$(START="$START" END="$END" RAW="$RAW" JIRA_SITE="$JIRA_SITE" python3 -I -c '
import os, sys
t = open(sys.argv[1], encoding="utf-8").read()
for k in ("START", "END", "RAW", "JIRA_SITE"):
    t = t.replace("{{%s}}" % k, os.environ[k])
print(t)
' "$DIR/prompt.md")
  cd "$HOME"
  # 본문 추출에 실패하면(사용량 한도, 로그아웃 등) 다음 계정으로 재시도
  # 원자료는 collect.sh 가 모두 모으므로 도구와 MCP 는 끔. Atlassian MCP 는 Rovo 크레딧을 쓸 수 있어 쓰지 않음
  for ACCOUNT in "${CLAUDE_ACCOUNTS[@]}"; do
    if [ -n "$ACCOUNT" ]; then ACCOUNT_ENV=(CLAUDE_CONFIG_DIR="$ACCOUNT"); else ACCOUNT_ENV=(-u CLAUDE_CONFIG_DIR); fi
    # 평소 3~4분이 걸리므로 15분을 넘기면 멈춘 것으로 보고 다음 계정으로 넘어감
    OUT=$(with_timeout 900 env "${ACCOUNT_ENV[@]}" claude -p "$PROMPT" \
      --strict-mcp-config --tools "" \
      --disallowedTools "mcp__atlassian" "mcp__claude_ai_Atlassian_MCP" "mcp__claude_ai_Atlassian_Rovo" \
      --output-format text < /dev/null)
    CODE=$?
    echo "=== claude 종료 코드 $CODE (계정: ${ACCOUNT:-기본 ~/.claude})"
    echo "$OUT"
    REPORT=$(printf '%s\n' "$OUT" | sed -n '/^<<<REPORT$/,/^REPORT>>>$/{//!p;}')
    [ -n "$REPORT" ] && break
  done
  # 모든 계정에서 본문 추출 실패 시 실패 사실과 마지막 claude 출력 첫 줄(사용량 한도 등 원인)을 알림
  if [ -z "$REPORT" ]; then
    REASON=$(printf '%s\n' "$OUT" | sed -n '/./{p;q;}')
    [ "$CODE" -eq 124 ] && REASON="claude 응답 15분 시간 초과${REASON:+, $REASON}"
    REPORT="*일일 작업 보고* 생성 실패 ($START ~ $END, 종료 코드 $CODE)${REASON:+
원인: $REASON}
로그: $LOG"
  fi
  printf '%s' "$REPORT" | python3 -I "$DIR/post.py"
  echo "=== 발송 종료 코드 $?"
} >> "$LOG" 2>&1
