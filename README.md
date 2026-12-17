# 일일 작업 보고

평일 13:20에 전 영업일 14:00부터의 내 작업(git 커밋, 내 PR, Jira 티켓)을 모아 `claude -p`로 요약하고 Slack 봇 DM으로 보낸다. 월요일은 금요일 14:00부터 모은다.

| 파일 | 내용 |
| --- | --- |
| `run.sh` | launchd 진입점. 수집, 요약, 발송. 요약에 실패하면 다음 claude 계정으로 다시 시도 |
| `collect.sh` | git 커밋, 내 PR, Jira 티켓 원자료 수집. Jira는 내 작업, 내가 만들고 다른 사람이 담당한 티켓, 이번 스프린트 Backlog로 나눠 모음 |
| `prompt.md` | 요약 지시문. 섹션은 완료, 진행 중, 해야 할 일(이번 스프린트 Backlog), 내가 만든 티켓 중 다른 사람이 처리한 것(담당자 이름 표시), 기타, 발표 추천(목요일 발표 세션용 주제, 해당 없으면 생략)이고 `배포완료`, `DONE` 티켓과 다른 사람 PR 리뷰는 넣지 않음 |
| `post.py` | Slack DM 발송. 봇 토큰은 키체인 `daily-report/slack-bot-token` |
| `config.example.sh` | 개인 설정 예시. `config.sh`로 복사해 채움(`config.sh`는 git 제외) |
| `launchd/` | launchd 설정 템플릿 |
| `logs/` | 실행 로그(git 제외) |

## 설치

1. `config.example.sh`를 `config.sh`로 복사해 값을 채운다.
2. Slack 봇 토큰(scope `chat:write`, `im:write`)을 키체인에 넣는다.
3. launchd에 등록한다.

```bash
cp config.example.sh config.sh
security add-generic-password -a daily-report -s slack-bot-token -w <xoxb-토큰>
sed "s#__DIR__#$PWD#g" launchd/daily-report.plist.template > ~/Library/LaunchAgents/com.chucoding.daily-report.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.chucoding.daily-report.plist
```

Jira 조회는 `collect.sh`가 API 토큰 REST로 한다. `config.sh`의 `JIRA_CONFIG`가 `JIRA_EMAIL=`과 `JIRA_API_TOKEN=` 줄을 담은 파일을 가리켜야 한다. Atlassian MCP는 Rovo 크레딧을 쓸 수 있어 `claude -p`에서 MCP와 도구를 모두 끄고 실행한다.
