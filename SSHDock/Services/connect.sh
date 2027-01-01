# connect.sh 连接编号 命令…
# 照原样运行 ssh，只多留一份它的报错。连不上时（退出码 255）交给 SSHDock 说明原因。
id=$1; shift
d=$(mktemp -d "${TMPDIR:-/tmp}/sshdock.XXXXXX") && mkfifo "$d/err" || exec "$@"
trap 'rm -rf "$d"' EXIT
tee "$d/log" <"$d/err" >&2 &
"$@" 2>"$d/err"
code=$?
if [ "$code" -eq 255 ]; then
    sleep 0.2       # 等 tee 写完；不用 wait：复用连接的 ssh 会留在后台，一直占着管道
    SSHDOCK_FAILED_ID=$id SSHDOCK_FAILED_LOG=$d/log "${0%/Resources/*}/MacOS/SSHDock"
fi
exit "$code"
