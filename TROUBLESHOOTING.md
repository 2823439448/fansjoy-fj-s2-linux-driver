# Fansjoy FJ-S2 troubleshooting history and diagnosis

本文档记录本机已经实际发生过的问题、证据、根因和诊断顺序。排查新问题时
应先看这里的“当前不变量”，不要把历史文档中的旧矩阵或旧轴范围当作现状。

## 当前不变量

截至 2026-12-03 的已验证状态：

```text
内核：      7.0.0-44-generic
驱动：      fans-joy-s2/1.0.0，通过 DKMS 安装
真实 X：    0..16800
真实 Y：    0..10500
X 分辨率：  39
Y 分辨率：  39
udev 矩阵： 1 0 0 0 1 0
KWin 方向： 0（Default）
KDE 矩阵：  1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1
映射：      MapToWorkspace=true，OutputArea=0,0,1,1
恢复服务：  不使用，并应由安装器清理
```

一次性检查：

```bash
cd /home/dlc/fansjoy-fj-s2-linux-driver
./verify_mapping.sh
```

必须得到：

```text
RESULT: PASS - driver, udev, KDE and KWin mapping are consistent
```

## 历史问题时间线

### 1. 轴范围被不完整测试误判

设备报告描述符声明：

```text
X: 0..16800
Y: 0..10500
```

但历史上曾因为笔没有扫到最右侧，把真实 X 范围误判为：

```text
X: 0..4704
```

描述符中的 `16800` 实际是正确的。初始仓库曾同时出现两种矛盾记录：

- 校准 md 记录 X 为 `0..4704`，需要 90°/270° 旋转。
- 驱动源码使用描述符的 `0..16800`。

后续尝试又将 `4704` 和 `8191` 当成真实上限。完整原始 evdev 扫描最终证明
硬件确实会发送到 `16800`；把上限设小时会让真实 X 值溢出 libinput 的归一化
范围，产生跳变、撞边和错位。

### 2. 错误范围导致“只画一部分”

实际出现过的错误值和症状：

| 驱动 X 最大值 | 用户态附加处理 | 结果 |
|---|---|---|
| `4704` | 无 | 真实 X 值最多溢出约 3.57 倍 |
| `8191` | 无 | 真实 X 值最多溢出约 2.05 倍 |
| `4704` | 又乘 2 | 边界、跳变和半区映射进一步恶化 |
| `16800` | 单位矩阵 | 正确，完整覆盖 |

### 3. 方向和矩阵被多层同时处理

方向曾经同时存在于：

- libinput/udev 的 `LIBINPUT_CALIBRATION_MATRIX`
- KDE `kcminputrc` 的 `CalibrationMatrix`
- KWin 的 `Orientation`
- 用户级恢复服务写入的 D-Bus 矩阵

KWin 在设备加入时会执行 `setOrientation(Qt::PrimaryOrientation)`。如果 KDE
又保存了非零 Orientation，随后再由服务写入另一个方向，就会重复旋转。

实际出现过的状态：

```text
Orientation=1（纵向）
Orientation=4（纵向翻转）
矩阵 identity
矩阵 270°
270° 矩阵再叠加 Orientation
```

对应症状包括方向突然相差 90°、180°，上半屏和下半屏来回切换。

### 4. 设备节点编号不稳定

`/dev/input/eventN` 的编号在重启、拔插和模块重载后会变化。本机实际见过：

```text
event10
event11
event23
event24
```

旧恢复服务写死读取 `/dev/input/event10`。设备变成 `event23` 后读取失败，
错误回退到旧版大范围分支，应用了 2× 矩阵。已验证的故障链条：

```text
重启后 event10 -> event23
服务仍读 event10
读取失败
错误假设 ABS_X.max=16800
选择 2× 兼容矩阵
数位板只有部分区域能到达屏幕边界
```

### 5. udev 权限问题

最初的校准规则没有给热插拔后的新 event 节点提供当前用户 ACL。设备存在于
`/dev/input`，但 KWin 无法打开，表现为 KWin 设备列表里没有数位板。解决方式：

```udev
TAG+="uaccess", RUN{builtin}+="uaccess"
```

必须同时保留这两个动作。只在 99 规则里添加 `TAG+="uaccess"` 可能晚于
`73-seat-late.rules`，不会立即建立 ACL。

### 6. 内核升级后模块消失

早期安装方式只把 `.ko` 安装到当前内核目录，没有 DKMS。本机从
`7.0.0-43-generic` 升级到 `7.0.0-44-generic` 后，自定义驱动消失，退回
`hid-generic`，但 KDE 仍保留了自定义驱动使用的矩阵，造成新组合异常。

现在使用 `dkms.conf`，正常内核升级会自动重编译。

### 7. 无效的恢复服务

曾经使用用户级 `fansjoy-orientation.service` 在设备加入后重新写矩阵。这个
方案虽然短期能补偿 KWin 重置，但引入了：

- 依赖 KWin D-Bus 可用时序
- 依赖设备名和 event 编号
- 依赖模块版本
- 配置读取和设备加入之间的竞态
- 多写一份 `kcminputrc`

最终已删除该服务和脚本。现在 KWin 的目标方向本来就是 Default `0`，与 KWin
设备加入时的重置结果一致，因此不需要恢复服务。

## 为什么不能只依赖 udev 矩阵

上游曾出现以下问题：

- [libinput #1303](https://gitlab.freedesktop.org/libinput/libinput/-/work_items/1303)：
  udev `LIBINPUT_CALIBRATION_MATRIX` 在部分 Wayland 环境不生效。
- [libinput #891](https://gitlab.freedesktop.org/libinput/libinput/-/work_items/891)：
  旧版本没有把校准应用到数位板笔事件。
- [libinput #1288](https://gitlab.freedesktop.org/libinput/libinput/-/work_items/1288)：
  独立数位板的方向能力曾未暴露。
- [libinput #1305](https://gitlab.freedesktop.org/libinput/libinput/-/work_items/1305)：
  内核升级使外部数位板校准矩阵失效。
- [KWin #7](https://invent.kde.org/plasma/kwin/-/work_items/7)：
  数位板校准和方向由 KWin 单独管理。

因此本方案让 udev 和 KDE 保存同一个矩阵：

- udev 提供设备默认值和权限。
- KDE/KWin 提供实际桌面会话配置。
- KWin 方向保持 Default，不再增加第二个旋转。
- 两者必须一致，由 `verify_mapping.sh` 检查。

这不是完全免疫上游更新，但能避免本机服务时序和 event 编号造成的随机性。

## 当前问题诊断顺序

### 第一步：检查所有不变量

```bash
cd /home/dlc/fansjoy-fj-s2-linux-driver
./verify_mapping.sh
```

它会检查：

- 当前 Fansjoy event 是否可读
- `ABS_X=16800`、`ABS_Y=10500`
- udev 矩阵是否为 `1 0 0 0 1 0`
- KWin Orientation 是否为 `0`
- KWin 矩阵是否与 udev 一致
- `MapToWorkspace=true`、OutputArea 是否完整
- 自定义模块是否加载
- 旧恢复服务是否已经删除

### 第二步：绕过桌面层测硬件范围

```bash
python3 verify_tablet.py
```

该测试临时使用 identity 矩阵，不受 KDE/KWin 旋转影响。

判定：

- 低于 90%：驱动/HID/轴范围问题。
- 两项接近 100%：继续检查 KWin/KDE 映射。

### 第三步：检查模块和内核升级

```bash
uname -r
modinfo fans_joy_s2
dkms status fans-joy-s2
lsmod | grep fans_joy_s2
```

`modinfo` 必须对应当前内核，DKMS 必须是 `installed`。

### 第四步：检查实际设备节点

```bash
readlink -f /dev/input/by-id/usb-Fansjoy_FJ-S2_*-event-mouse
```

不要假设节点永远叫 `event10`。

### 第五步：检查桌面映射

```bash
event=$(basename "$(readlink -f /dev/input/by-id/usb-Fansjoy_FJ-S2_*-event-mouse)")
gdbus call --session --dest org.kde.KWin \
  --object-path "/org/kde/KWin/InputDevice/$event" \
  --method org.freedesktop.DBus.Properties.Get \
  org.kde.KWin.InputDevice calibrationMatrix
```

正确值：

```text
1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1
```

### 第六步：保留真实日志

如仍无法判断，记录：

```bash
libinput debug-events --device \
  "$(readlink -f /dev/input/by-id/usb-Fansjoy_FJ-S2_*-event-mouse)" \
  --set-calibration="1.0 0.0 0.0 0.0 1.0 0.0"
```

该日志使用 identity 矩阵，可以排除桌面旋转，直接观察驱动输出。

### 如果桌面光标本身也混乱

这可以排除 Xournal++ 等单个应用。继续区分 libinput 输入和 KWin 映射：

1. 确认 `verify_mapping.sh` 仍然通过。
2. 安装测试工具：

   ```bash
   sudo apt install libinput-tools
   ```

3. 用 identity 矩阵测原始覆盖：

   ```bash
   python3 verify_tablet.py
   ```

4. 再记录当前桌面矩阵下的事件：

   ```bash
   TABLET_EVENT="$(readlink -f /dev/input/by-id/usb-Fansjoy_FJ-S2_*-event-mouse)"
   libinput debug-events --device "${TABLET_EVENT}"
   ```

判定：

- identity 覆盖不足：驱动/HID 轴范围问题，优先检查 DKMS 和 ABS 范围。
- identity 覆盖完整，但实际矩阵日志跳变或轴交换：矩阵/方向配置问题。
- libinput 坐标连续且完整，但 KWin 光标仍乱：KWin 输出映射或会话状态问题。

对于最后一种情况，先注销并重新登录，让 KWin 重建所有输入设备。如果重登录
后正常，说明是 KWin 的旧设备实例状态；如果仍异常，应保留
`verify_mapping.sh` 输出和 `libinput debug-events` 日志，再向上游报告或
进一步二分 KWin 的 `MapToWorkspace` 路径。

## 不要重复的旧方案

- 不要恢复 `fansjoy-orientation.service`。
- 不要把 `event10` 写死。
- 不要同时设置 KWin Orientation 和方向矩阵。
- 不要仅凭一次没有扫到四角的移动就把 `16800` 改成更小的 X 上限。
- 不要因为只移动了一部分板面就认定抓包范围正确。
- 不要在未运行 `verify_tablet.py` 的情况下修改轴范围。
- 不要在重新安装后保留旧 KDE 矩阵或旧服务。
