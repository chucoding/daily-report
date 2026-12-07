#!/bin/bash
# 일일 작업 보고용 원자료 수집 (git 커밋, 내 PR)
# 사용법: collect.sh <시작 "YYYY-MM-DD HH:MM"> <끝 "YYYY-MM-DD HH:MM">  (KST)
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

START="$1"
END="$2"
. "$(dirname "$0")/lib.sh"
# GIT_AUTHOR, GH_LOGIN, GH_OWNER, REPO_ROOTS_LIST 는 run.sh 가 config.sh 에서 읽어 넘김
: "${GIT_AUTHOR:?}" "${GH_LOGIN:?}" "${GH_OWNER:?}" "${REPO_ROOTS_LIST:?}"

# KST를 UTC ISO 문자열로 변환
to_utc() { TZ=Asia/Seoul date -j -f "%Y-%m-%d %H:%M" "$1" "+%s" | xargs -I{} date -u -r {} "+%Y-%m-%dT%H:%M:%SZ"; }
START_UTC=$(to_utc "$START")
END_UTC=$(to_utc "$END")

echo "# 집계 구간: $START ~ $END (KST)"
echo
echo "## git 커밋 (저장소별, 로컬 미푸시 포함)"
while IFS= read -r root; do find "$root" -maxdepth 3 -name .git 2>/dev/null; done <<<"$REPO_ROOTS_LIST" | xargs -n1 dirname |
while IFS= read -r d; do
  git -C "$d" log --all --since="$START" --until="$END" --author="$GIT_AUTHOR" --no-merges \
    --format="$(basename "$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/.git$##')")|%h|%ad|%s" \
    --date=format:'%m-%d %H:%M' 2>/dev/null
done | sort -t'|' -k2,2 -u | sort -t'|' -k1,1 -k3,3
echo
echo "## 내 PR (구간 안에 생성되거나 머지됨)"
# 응답 없는 gh 가 루틴 전체를 붙잡지 않게 2분으로 제한. launchd 는 이전 실행이 끝나지 않으면 다음 일정을 건너뜀
with_timeout 120 gh search prs --author "$GH_LOGIN" --owner "$GH_OWNER" --updated ">=${START_UTC%%T*}" \
  --json number,title,repository,state,createdAt,closedAt,url --limit 50 \
  --jq ".[] | select((.createdAt >= \"$START_UTC\" and .createdAt <= \"$END_UTC\") or ((.closedAt // \"\") >= \"$START_UTC\" and (.closedAt // \"\") <= \"$END_UTC\")) | \"\(.repository.name)#\(.number) [\(.state)] \(.title) \(.url)\""
# 다른 사람 PR 리뷰(승인, 코멘트)는 보고에 넣지 않아 수집하지 않음
GH_CODE=$?
[ "$GH_CODE" -ne 0 ] && echo "(내 PR 조회 실패: 종료 코드 $GH_CODE$([ "$GH_CODE" -eq 124 ] && echo ', 2분 시간 초과'). PR 목록은 빠졌을 수 있음)"
