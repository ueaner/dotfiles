# https://specifications.freedesktop.org/basedir-spec/latest/
export XDG_CONFIG_HOME=~/.config
export XDG_CACHE_HOME=~/.cache
export XDG_DATA_HOME=~/.local/share
export XDG_STATE_HOME=~/.local/state
export XDG_BIN_HOME=~/.local/bin
# Linux 上 systemd/logind 提供 /run/user/$UID（0700）。macOS 没有系统级 runtime dir，
# 改用固定目录（优先放在每用户私有的 $TMPDIR 下），存在即复用。
# 不能用 mktemp 随机名：每个 shell 都会新建一个目录且从不清理（曾累积数万个）。
if [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
    XDG_RUNTIME_DIR="${TMPDIR:-/tmp/}"
    XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR%/}/run-$UID"
    [[ -d "$XDG_RUNTIME_DIR" ]] || mkdir -m 700 -p "$XDG_RUNTIME_DIR"
    # 共享的 /tmp 下可能被他人抢先创建，不是自己的就不用
    if [[ -O "$XDG_RUNTIME_DIR" ]]; then
        export XDG_RUNTIME_DIR
    else
        unset XDG_RUNTIME_DIR
    fi
fi

# https://www.freedesktop.org/wiki/Software/xdg-user-dirs/
USER_DIRS_FILE=~/.config/user-dirs.dirs
if [[ -f "$USER_DIRS_FILE" ]]; then
    # shellcheck source=/dev/null
    . "$USER_DIRS_FILE"
    while IFS='=' read -r name value; do
        [[ "$name" == XDG_*_DIR ]] || continue
        value=${value#\"}
        value=${value%\"}
        # Replace $HOME with actual path
        value=${value/#\$HOME/$HOME}
        [[ -d "$value" ]] || mkdir -p "$value"
        export "$name=$value"
    done <"$USER_DIRS_FILE"
fi

export XDG_BACKUP_DIR=~/backup
