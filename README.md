# StudioSwitch

适用于这台 MacBook 和一台 Apple Studio Display（0xae3a，USB 0x1114）。保持内屏打开，使用扩展桌面。菜单栏的闪电表示已停用外屏，显示器图标表示双屏。默认按 Control + Option + Command + D 切换，等待约 3 秒。点击菜单中的「切换快捷键」可更换组合或关闭快捷键。

停用前记录两块屏幕的原点及外屏 UUID。重新启用后再次提交排列，恢复主屏与相对位置。分辨率由 macOS 管理，不移动单个应用的窗口。系统显示的电源瓦数是适配器协商能力，不是实时功耗。程序不控制 USB、音频或摄像头。

应用记住最后一次成功切换的模式。可选「启动或重连时恢复上次模式」，默认关闭。退出不会切换屏幕。系统升级或重连导致编号变化、无法恢复时，保持内屏开启并重新插拔雷雳线。切换依赖 macOS 私有接口 CGSConfigureDisplayEnabled。

## 构建与排查

运行 ./build.sh 生成本地签名的 StudioSwitch.app。退出旧版后用 ditto StudioSwitch.app ~/Applications/StudioSwitch.app 更新。使用下列命令读取状态或切换，避免在菜单正在切换时执行命令。

```sh
bin=~/Applications/StudioSwitch.app/Contents/MacOS/StudioSwitch
"$bin" --status
"$bin" --on
"$bin" --off
```

UI_TEST 编译条件用于开发时实机往返测试，会实际启用再停用外屏。请只在仅供电模式、正式版已退出时运行。
