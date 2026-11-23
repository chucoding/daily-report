# 개인 설정 예시. config.sh 로 복사해 값을 채운다 (config.sh 는 git 에 올리지 않음)

# git 커밋 작성자 이름에 들어가는 문자열 (git log --author 패턴)
GIT_AUTHOR=""
# 내 GitHub 로그인
GH_LOGIN=""
# 내 PR 을 찾을 GitHub 조직이나 사용자
GH_OWNER=""
# git 커밋을 찾을 상위 폴더 (각 폴더 아래 3단계까지 .git 을 찾음)
REPO_ROOTS=("$HOME/work")
# Jira 사이트 주소 (예: example.atlassian.net). Atlassian MCP 의 cloudId 와 티켓 링크에 씀
JIRA_SITE=""
# 보고를 DM 으로 받을 Slack 사용자 ID
SLACK_USER_ID=""
# 시도할 claude 계정 설정 폴더. 앞에서부터 시도하고 빈 값은 기본 ~/.claude 계정
CLAUDE_ACCOUNTS=(
  ""
)
