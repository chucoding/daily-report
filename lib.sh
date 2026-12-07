# run.sh 와 collect.sh 가 함께 쓰는 함수

# 명령을 제한 시간 안에만 실행. 넘기면 SIGTERM(5초 뒤 SIGKILL)으로 끝내고 124 를 돌려줌
# macOS 에는 timeout 명령이 없고, gh 같은 Go 프로그램은 SIGALRM 을 무시하므로 perl 로 자식에 직접 신호를 보냄
# 사용법: with_timeout <초> <명령> [인자...]
with_timeout() {
  perl -e '
    my $t = shift;
    my $pid = fork() // die "fork 실패: $!\n";
    if (!$pid) { exec @ARGV or die "exec 실패: $!\n" }
    my $timed_out = 0;
    # 첫 알람에 SIGTERM, 그래도 5초 안에 끝나지 않으면 두 번째 알람에 SIGKILL
    $SIG{ALRM} = sub { if ($timed_out++) { kill "KILL", $pid } else { kill "TERM", $pid; alarm 5 } };
    alarm $t;
    1 while waitpid($pid, 0) == -1 && $!{EINTR};
    exit 124 if $timed_out;
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$@"
}
