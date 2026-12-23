#!/usr/bin/env bash
# macOS basic desktop environment

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
. "$SCRIPT_DIR/lib/init"

task "macOS basic desktop environment"

paragraph "macOS basic desktop environment"

# 关闭所有卷宗的索引
sudo mdutil -a -i off

# ---------------------------------------------------------------
# Hammerspoon
# ---------------------------------------------------------------

# 配置文件路径改为 ~/.config/hammerspoon/init.lua:
defaults write org.hammerspoon.Hammerspoon MJConfigFile "$HOME/.config/hammerspoon/init.lua"

# 窗口操作和模拟按键需要辅助功能权限，无法用脚本授权:
note "Hammerspoon 需要辅助功能权限：open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility'"

# 释放 ⌘Space 给 Hammerspoon 打开 Apps（见 ~/.config/hammerspoon/init.lua）:
# 系统快捷键优先于 Hammerspoon 热键，必须先关闭 Spotlight 的快捷键（System Settings -> Keyboard -> Keyboard Shortcuts -> Spotlight）:
#   64: Show Spotlight search（⌘Space，1048576 = ⌘）
#   65: Show Finder search window（⌥⌘Space，1572864 = ⌥⌘）
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 64 \
    "<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>1048576</integer></array><key>type</key><string>standard</string></dict></dict>"
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 65 \
    "<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>1572864</integer></array><key>type</key><string>standard</string></dict></dict>"
# 立即应用快捷键变更（否则需注销重新登录）:
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u 2>/dev/null || true
note "⌘Space 已从 Spotlight 释放：Hammerspoon 若已在运行，需按 ⌘⌃R 重载配置后才会接管 ⌘Space 打开 Apps"

# Alacritty + Tmux 需要释放 ⌘H（Kitty + Tmux 不需要）:
# defaults write NSGlobalDomain NSUserKeyEquivalents -dict-add "Hide alacritty" nil

# ---------------------------------------------------------------
# Appearance & Language/Region
# ---------------------------------------------------------------

# Dark Mode:
defaults write NSGlobalDomain AppleInterfaceStyle -string Dark

# Language & Region：English (Singapore):
defaults write NSGlobalDomain AppleLanguages -array en-US
defaults write NSGlobalDomain AppleLocale -string "en_US@rg=sgzzzz"
sudo defaults write /Library/Preferences/.GlobalPreferences Country -string SG

# ---------------------------------------------------------------
# Dock & Hot Corners
# ---------------------------------------------------------------

# 自动隐藏 Dock:
defaults write com.apple.dock autohide -bool true

# Hot Corner：右下角 -> Quick Note（modifier 0：无需修饰键）:
defaults write com.apple.dock wvous-br-corner -int 14
defaults write com.apple.dock wvous-br-modifier -int 0

# Hot Corner：左下角 -> Show Desktop:
defaults write com.apple.dock wvous-bl-corner -int 4
defaults write com.apple.dock wvous-bl-modifier -int 0

killall Dock 2>/dev/null || true

# ---------------------------------------------------------------
# Keyboard
# ---------------------------------------------------------------

# 按键重复：最快速率、最短延迟（System Settings -> Keyboard -> Key repeat rate / Delay until repeat）:
defaults write NSGlobalDomain KeyRepeat -int 2
defaults write NSGlobalDomain InitialKeyRepeat -int 15

# ---------------------------------------------------------------
# Trackpad
# ---------------------------------------------------------------

# Tap to click、Dragging 与 Drag Lock（Dragging style 在 System Settings -> Accessibility -> Pointer Control -> Trackpad Options）:
# Dragging style 三选一，Dragging + DragLock 为「With Drag Lock」，需同时关闭 Three Finger Drag。

# 当前使用「Three Finger Drag」（两个触控板域：内置/USB、蓝牙妙控板）:
# 三指移动 = 按住左键移动；Dragging style 三选一，开启三指拖移时须关闭 Dragging / DragLock。
# 在 System Settings 中开启 Three Finger Drag 会自动把三指扫动手势改为四指，defaults write 不会联动，
# 这里手动把三指扫动让给拖移，切换桌面 / Mission Control 只用四指（四指手势为 2）。
for d in com.apple.AppleMultitouchTrackpad com.apple.driver.AppleBluetoothMultitouch.trackpad; do
    defaults write "$d" Clicking -bool true
    defaults write "$d" Dragging -bool false
    defaults write "$d" DragLock -bool false
    defaults write "$d" TrackpadThreeFingerDrag -bool true
    defaults write "$d" TrackpadThreeFingerHorizSwipeGesture -int 0
    defaults write "$d" TrackpadThreeFingerVertSwipeGesture -int 0
    defaults write "$d" TrackpadFourFingerHorizSwipeGesture -int 2
    defaults write "$d" TrackpadFourFingerVertSwipeGesture -int 2
    # 查询与数据检测器：三指轻点（2；0 为关闭）。与三指拖移按手指是否移动区分，可同时开启；
    # 和「用力点按」二选一，开启后单指用力点按不再触发查询
    defaults write "$d" TrackpadThreeFingerTapGesture -int 2
done
unset d
# -currentHost 下另有一份系统维护的对应值，一并写入；重新登录后若仍未生效，
# 到 Trackpad Options 手动切换一次 Dragging style 即可同步。
defaults -currentHost write NSGlobalDomain com.apple.trackpad.threeFingerDragGesture -bool true
defaults -currentHost write NSGlobalDomain com.apple.trackpad.threeFingerHorizSwipeGesture -int 0
defaults -currentHost write NSGlobalDomain com.apple.trackpad.threeFingerVertSwipeGesture -int 0
defaults -currentHost write NSGlobalDomain com.apple.trackpad.fourFingerHorizSwipeGesture -int 2
defaults -currentHost write NSGlobalDomain com.apple.trackpad.fourFingerVertSwipeGesture -int 2
defaults -currentHost write NSGlobalDomain com.apple.trackpad.threeFingerTapGesture -int 2

# 改回「With Drag Lock」（轻触拖移 + 拖移锁定）时，上面循环改为:
#   Dragging / DragLock -bool true，TrackpadThreeFingerDrag -bool false，
#   三指扫动手势恢复为 2；-currentHost 的 threeFingerDragGesture 改为 false

# ---------------------------------------------------------------
# Spoken Content
# ---------------------------------------------------------------

# Accessibility -> Read & Speak -> Spoken Content -> Speak selection：选中文字后按 ⌥⎋ 朗读，再按一次停止
# 两个键来自在 System Settings 中打开该开关前后的 defaults 对比；快捷键用默认值，不另外写入。
# com.apple.universalaccess 在部分系统/终端权限下禁止写入，失败时提示手动打开
defaults write com.apple.universalaccess speakSelectionEnabled -bool true ||
    warn "无法写入 com.apple.universalaccess，请在 System Settings -> Accessibility -> Spoken Content 中手动打开 Speak selection"
defaults write com.apple.speech.synthesis.general.prefs SpokenUIUseSpeakingHotKeyFlag -bool true
# 人声在 Spoken Content -> System voice 中手动选择（Manage Voices… 下载）；不写入脚本，
# 因为所选人声须先下载，新机器上直接写入名字会失效。推荐（按优先级，以 Manage Voices 实际列表为准）:
#   中文为主: Siri 普通话 > Lilian (Premium) > Tingting (Enhanced)  —— 也能读英文单词
#   英文为主: Siri Voice 1–5 > Ava (Premium) / Zoe (Premium) > Samantha (Enhanced)  —— 读不了中文

note "深色模式在应用重启后生效；键盘重复、语言区域、触控板和朗读设置需注销并重新登录后生效"
