# 💻 Setup Unix Workstation

一个用于 Unix 工作站配置与维护的自动化脚本集合。

## ✨ 主要功能

### ⚙️ 系统配置与维护

支持一键配置与持续滚动更新。

### 🍏 跨平台统一

适配 Fedora (GNOME/Sway) 与 macOS，自动处理 `@platform` 差异。

### 🌿 配置版本控制

基于 Git Bare Repository，实现配置的"时光机"功能。

### 📦 依赖管理

集成 Aqua 声明式 CLI 管理器，告别手动安装。

## 🏗️ 项目结构

### 🔢 阶段式递进

- `0x` 🧱 **系统初始化**：点文件、主机名及包管理器底座。
- `1x` 🖥️ **桌面环境**：字体、快捷键、手势及 UI 细节微调。
- `2x` 💿 **应用程序**：通过 Aqua 和系统包管理器安装生产力工具。
- `3x` 🔋 **服务配置**：后台 Daemon 及虚拟化（Lima）环境。
- `4x` 🐚 **终端环境**：Shell、Man Pages 及交互体验优化。
- `5x` 🛠️ **开发工具**：特定语言辅助工具。

### 📈 递进逻辑

`系统基础 → 界面交互 → 用户应用 → 后台服务 → 开发环境`

### 🧬 任务执行架构

- 🗂️ 阶段系统：按 Prelude、Desktop 等逻辑分组。
- 🔍 平台检测：自动识别系统环境与桌面合成器。
- ⚡ 条件执行：精确匹配 `@platform` 脚本。
- 🎯 交互选择：集成 FZF 实现极速任务过滤。

## ⌨️ 使用方法

### 1. 🚀 主脚本执行

```sh
./main            # 交互式选择 Section (如果安装了 fzf)

./main <section>  # 执行特定阶段任务

./main all        # 按顺序执行全部 Section
```

### 📝 2. 使用 Taskfile

通过 Task 运行器享受更高级的交互式多选 UI。

## 📂 配置文件

- `Taskfile.yml`：交互式任务定义。
- `files/`：包含浏览器 Flags 及 DNF 默认配置。

## 🚩 环境准备

1. 依赖清单

- ✅ Bash (系统自带)
- ✅ Aqua (自动引导)
- 💡 Task / FZF (可选增强)

2. 网络排障

**Intel Mac + Fedora 更新后能扫描 Wi-Fi，但连接多个热点都超时**

2026-12-22 在 Fedora 45 上遇到此问题。Broadcom BCM43602 使用 `brcmfmac` 驱动，
日志中出现 `Associated with`，约 10 秒后报 `Authentication with … timed out`。
先检查认证日志和软件版本，暂不运行驱动修复工具 `libexec/kernel-broadcom-wl`。

```sh
rpm -q wpa_supplicant NetworkManager
journalctl -b -u wpa_supplicant --no-pager | tail -50
dnf list --showduplicates wpa_supplicant
```

本次更新将 `wpa_supplicant` 从 `2.11-13.fc45` 升至 `2.12.1-1.fc45`。
内核和无线固件未变，保留新版 NetworkManager，仅回退认证软件并重启服务后就恢复了连接。
这表明问题很可能与新版 `wpa_supplicant` 有关。

如果版本和症状吻合，可用手机 USB 网络共享下载旧包。确认 DNF 提示的目标版本是此前可用的版本后再继续。

```sh
sudo dnf downgrade wpa_supplicant
sudo systemctl restart wpa_supplicant
nmcli device status
```

确认 Wi-Fi 显示 `connected`，再断开 USB 共享测试上网，避免流量仍走手机网络。
本次无需重启电脑，指定无线接口后能 ping 通网关和公网地址。

如需临时锁定已验证的版本，运行 `sudo dnf versionlock add wpa_supplicant`，
用 `dnf versionlock list` 检查。锁定也会阻止安全更新，准备测试修复版时解除锁定并升级。

```sh
sudo dnf versionlock delete wpa_supplicant
sudo dnf upgrade wpa_supplicant
sudo systemctl restart wpa_supplicant
```

3. 触控板排障

在 `Intel Mac + Fedora` 上，如果内置触控板突然失灵，但设备仍被系统识别，可以重载 `bcm5974` 驱动恢复（已在 MacBook / Sway 环境验证）：

```sh
sudo modprobe -r bcm5974 && sudo modprobe bcm5974
```

该命令会短暂断开并重新加载内置触控板，不影响正在运行的程序。

## 🧰 专用工具集

### 🔌 libexec 工具

- `dnf-util / install-dmg`：增强型安装器。
- `kernel-broadcom-wl`: 一键修复 `Intel Mac + Fedora` 的无线网卡驱动
- `pinyin-dict-import`: 将搜狗词库 (.scel) 转换并导入 fcitx5 内置 pinyin 引擎

### 📚 库文件功能

- `color.sh / platform.sh`：为脚本提供感知与表现力。
- `trap.sh`: 提供异常处理能力。

## 🧩 扩展性

- 遵循约定优于配置（Convention over Configuration）。
  - 命名约定：`XX-purpose[@platform].sh`
- 模块化设计，轻松添加自定义脚本。

## ⚠️ 注意事项

- 权限须知：部分操作需 sudo。
- 非防御式警告：脚本遵循“报错即停止”原则，建议先在虚拟机验证。
