# run.sh 와 collect.sh 가 함께 쓰는 함수

# 명령을 제한 시간 안에만 실행. 넘기면 SIGTERM(5초 뒤 SIGKILL)으로 끝내고 124 를 돌려줌
# macOS 에는 timeout 명령이 없고, gh 같은 Go 프로그램은 SIGALRM 을 무시하므로 perl 로 자식에 직접 신호를 보냄
# 자식을 새 프로세스 그룹으로 띄워 그룹 전체에 보냄. 손자 프로세스가 stdout 을 쥐고 남으면 $(...) 가 끝나지 않기 때문
# 사용법: with_timeout <초> <명령> [인자...]
with_timeout() {
  perl -e '
    my $t = shift;
    my $pid = fork() // die "fork 실패: $!\n";
    if (!$pid) { setpgrp(0, 0); exec @ARGV or die "exec 실패: $!\n" }
    my $timed_out = 0;
    # 첫 알람에 SIGTERM, 그래도 5초 안에 끝나지 않으면 두 번째 알람에 SIGKILL
    $SIG{ALRM} = sub { if ($timed_out++) { kill "KILL", -$pid } else { kill "TERM", -$pid; alarm 5 } };
    # 래퍼가 중단 신호를 받으면 그룹에도 전달. 그룹을 분리해 Ctrl-C 나 launchd 정리가 자식에 직접 닿지 않기 때문
    $SIG{$_} = sub { kill "TERM", -$pid; exit 130 } for qw(INT TERM HUP);
    alarm $t;
    1 while waitpid($pid, 0) == -1 && $!{EINTR};
    # 직계 자식이 SIGTERM 에 먼저 끝나 두 번째 알람이 오지 않아도 남은 그룹 프로세스를 정리
    if ($timed_out) { kill "KILL", -$pid; exit 124 }
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$@"
}
