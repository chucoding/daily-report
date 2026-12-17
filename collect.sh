#!/bin/bash
# 일일 작업 보고용 원자료 수집 (git 커밋, 내 PR, Jira 티켓)
# 사용법: collect.sh <시작 "YYYY-MM-DD HH:MM"> <끝 "YYYY-MM-DD HH:MM">  (KST)
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

START="$1"
END="$2"
. "$(dirname "$0")/lib.sh"
# GIT_AUTHOR, GH_LOGIN, GH_OWNER, REPO_ROOTS_LIST, JIRA_SITE, JIRA_CONFIG 는 run.sh 가 config.sh 에서 읽어 넘김
: "${GIT_AUTHOR:?}" "${GH_LOGIN:?}" "${GH_OWNER:?}" "${REPO_ROOTS_LIST:?}" "${JIRA_SITE:?}"

# KST를 UTC ISO 문자열로 변환
to_utc() { TZ=Asia/Seoul date -j -f "%Y-%m-%d %H:%M" "$1" "+%s" | xargs -I{} date -u -r {} "+%Y-%m-%dT%H:%M:%SZ"; }
START_UTC=$(to_utc "$START")
END_UTC=$(to_utc "$END")

COMMITS=$(while IFS= read -r root; do find "$root" -maxdepth 3 -name .git 2>/dev/null; done <<<"$REPO_ROOTS_LIST" | xargs -n1 dirname |
while IFS= read -r d; do
  git -C "$d" log --all --since="$START" --until="$END" --author="$GIT_AUTHOR" --no-merges \
    --format="$(basename "$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/.git$##')")|%h|%ad|%s" \
    --date=format:'%m-%d %H:%M' 2>/dev/null
done | sort -t'|' -k2,2 -u | sort -t'|' -k1,1 -k3,3)
# 응답 없는 gh 가 루틴 전체를 붙잡지 않게 2분으로 제한. launchd 는 이전 실행이 끝나지 않으면 다음 일정을 건너뜀
PRS=$(with_timeout 120 gh search prs --author "$GH_LOGIN" --owner "$GH_OWNER" --updated ">=${START_UTC%%T*}" \
  --json number,title,repository,state,createdAt,closedAt,url --limit 50 \
  --jq ".[] | select((.createdAt >= \"$START_UTC\" and .createdAt <= \"$END_UTC\") or ((.closedAt // \"\") >= \"$START_UTC\" and (.closedAt // \"\") <= \"$END_UTC\")) | \"\(.repository.name)#\(.number) [\(.state)] \(.title) \(.url)\"")
GH_CODE=$?
# 다른 사람 PR 리뷰(승인, 코멘트)는 보고에 넣지 않아 수집하지 않음

echo "# 집계 구간: $START ~ $END (KST)"
echo
echo "## git 커밋 (저장소별, 로컬 미푸시 포함)"
[ -n "$COMMITS" ] && printf '%s\n' "$COMMITS"
echo
echo "## 내 PR (구간 안에 생성되거나 머지됨)"
[ -n "$PRS" ] && printf '%s\n' "$PRS"
[ "$GH_CODE" -ne 0 ] && echo "(내 PR 조회 실패: 종료 코드 $GH_CODE$([ "$GH_CODE" -eq 124 ] && echo ', 2분 시간 초과'). PR 목록은 빠졌을 수 있음)"

# Jira 는 API 토큰 REST 로 조회. Atlassian MCP 는 Rovo 크레딧을 쓸 수 있어 쓰지 않음
# JIRA_CONFIG 파일에서 JIRA_EMAIL, JIRA_API_TOKEN 두 줄만 값으로 읽음(파일을 실행하지 않음)
jira_auth() {
  [ -f "${JIRA_CONFIG:-}" ] || return 1
  JIRA_EMAIL=$(sed -nE 's/^JIRA_EMAIL=//p' "$JIRA_CONFIG" | tail -1 | tr -d "\"'")
  JIRA_API_TOKEN=$(sed -nE 's/^JIRA_API_TOKEN=//p' "$JIRA_CONFIG" | tail -1 | tr -d "\"'")
  [ -n "$JIRA_EMAIL" ] && [ -n "$JIRA_API_TOKEN" ]
}
# 토큰이 프로세스 인자에 드러나지 않도록 curl 설정을 표준 입력으로 넘김
jira_curl() {
  printf 'user = "%s:%s"\n' "$JIRA_EMAIL" "$JIRA_API_TOKEN" |
    curl -sS --fail-with-body --max-time 30 -K - -H 'Accept: application/json' "$@"
}
JIRA_FIELDS='["summary","status","issuetype","description","assignee"]'
# 설명(ADF) 본문 글자만 모아 앞 200자로 자르는 jq 함수. 줄 형식들이 함께 씀
JIRA_DESC='def desc: [.fields.description // {} | .. | objects | select(.type == "text") | .text] | join(" ") | gsub("\\s+"; " ") | .[0:200];'
# 티켓 한 건을 `KEY [상태] 유형 | 제목 | 설명 앞 200자` 한 줄로 변환
JIRA_LINE="$JIRA_DESC"' "\(.key) [\(.fields.status.name)] \(.fields.issuetype.name) | \(.fields.summary) | 설명: \(desc)"'
# 다른 사람이 담당인 티켓은 담당자 이름을 덧붙임
JIRA_LINE_OTHER="$JIRA_DESC"' "\(.key) [\(.fields.status.name)] \(.fields.issuetype.name) | \(.fields.summary) | 담당: \(.fields.assignee.displayName // "-") | 설명: \(desc)"'
# 해야 할 일은 목록으로만 보여 주므로 키와 제목만
JIRA_LINE_TODO='"\(.key) | \(.fields.summary)"'

# JQL 검색 결과를 한 줄씩 출력하고 JIRA_RES 에 응답을 남김. 실패하면 안내 줄을 출력하고 1 을 돌려줌
# 사용법: jira_search <JQL> <jq 줄 형식> <최대 건수>
jira_search() {
  local lines
  JIRA_RES=""
  if ! JIRA_RES=$(jira_curl -X POST "https://$JIRA_SITE/rest/api/3/search/jql" -H 'Content-Type: application/json' \
    --data "$(jq -nc --arg q "$1" --argjson f "$JIRA_FIELDS" --argjson n "$3" '{jql: $q, fields: $f, maxResults: $n}')"); then
    echo "(Jira 조회 실패: ${JIRA_RES:0:200})"
    JIRA_RES=""
    return 1
  fi
  # 응답이 JSON 이 아니거나 issues 가 없으면 빈 목록이 정상 보고처럼 보이지 않게 실패로 알림
  if ! lines=$(printf '%s' "$JIRA_RES" | jq -er ".issues[] | $2" 2>/dev/null) && ! printf '%s' "$JIRA_RES" | jq -e '.issues == []' >/dev/null 2>&1; then
    echo "(Jira 조회 실패: 응답 해석 오류)"
    JIRA_RES=""
    return 1
  fi
  [ -n "$lines" ] && printf '%s\n' "$lines"
  printf '%s' "$JIRA_RES" | jq -e '.isLast == false' >/dev/null && echo "(결과가 $3건을 넘어 일부 생략)"
  return 0
}

WINDOW="(status CHANGED DURING (\"$START\", \"$END\") OR (created >= \"$START\" AND created <= \"$END\"))"
# 커밋과 PR 제목에 나온 티켓 키. 다른 사람이 담당이어도 내가 코드를 쓴 티켓은 내 작업으로 봄
CODE_KEYS=$(printf '%s\n%s\n' "$COMMITS" "$PRS" | grep -oE '\b[A-Z][A-Z0-9]+-[0-9]+\b' | sort -u)

echo
echo "## Jira 티켓 (내 작업: 담당자가 나이거나 담당자 없이 보고자가 나이고 구간 안에 상태가 바뀌었거나 생성됨)"
# JIRA_CONFIG 를 비운 것은 조회하지 않겠다는 설정이라 실패로 알리지 않음
if [ -z "${JIRA_CONFIG:-}" ]; then
  echo "(Jira 조회 안 함: JIRA_CONFIG 비어 있음)"
  exit 0
fi
if ! jira_auth; then
  echo "(Jira 조회 실패: JIRA_CONFIG 인증 정보 없음. Jira 전 섹션 생략)"
  exit 0
fi
jira_search "(assignee = currentUser() OR (reporter = currentUser() AND assignee IS EMPTY)) AND $WINDOW" "$JIRA_LINE" 100
FOUND=$(printf '%s' "$JIRA_RES" | jq -r '.issues[]?.key' 2>/dev/null)

# 커밋과 PR 제목에 나온 키 중 위 결과에 없는 것. 없는 키(UTF-8 같은 오탐)는 404 라 건너뜀
EXTRA=$(printf '%s\n' "$CODE_KEYS" | grep -vxF -f <(printf '%s\n' "$FOUND"))
if [ -n "$EXTRA" ]; then
  echo
  echo "## Jira 티켓 (커밋이나 PR 에만 나온 키)"
  while IFS= read -r key; do
    # 없는 키(404)만 건너뛰고 인증 오류, 한도 초과, 시간 초과는 실패로 알림
    OUTC=$(jira_curl -G "https://$JIRA_SITE/rest/api/3/issue/$key" --data-urlencode "fields=summary,status,issuetype,description" \
      -w '\n%{http_code}' 2>/dev/null)
    HTTP=${OUTC##*$'\n'}
    if [ "$HTTP" = 200 ]; then
      printf '%s' "${OUTC%$'\n'*}" | jq -r "$JIRA_LINE" 2>/dev/null || echo "(Jira 조회 실패: $key 응답 해석 오류)"
    elif [ "$HTTP" != 404 ]; then
      echo "(Jira 조회 실패: $key HTTP ${HTTP:-000})"
    fi
  done <<<"$EXTRA"
fi

echo
echo "## Jira 티켓 (내가 만들고 다른 사람이 담당: 구간 안에 상태가 바뀌었거나 생성됐고 Backlog 가 아님)"
# 내 커밋이나 PR 에 나온 키는 위에서 내 작업으로 다루므로 여기서 뺌
# 아직 Backlog 인 티켓은 만들어 배정만 한 것이라 다른 사람이 처리한 작업이 아님
jira_search "reporter = currentUser() AND assignee IS NOT EMPTY AND assignee != currentUser() AND status != Backlog AND $WINDOW" "$JIRA_LINE_OTHER" 100 |
  if [ -n "$CODE_KEYS" ]; then grep -vE "^($(printf '%s\n' "$CODE_KEYS" | paste -sd'|' -)) "; else cat; fi

echo
echo "## Jira 해야 할 일 (이번 스프린트에서 Backlog 상태이고 담당자가 나이거나 담당자 없이 보고자가 나임)"
jira_search "(assignee = currentUser() OR (reporter = currentUser() AND assignee IS EMPTY)) AND sprint in openSprints() AND status = Backlog ORDER BY priority DESC, created ASC" "$JIRA_LINE_TODO" 50
