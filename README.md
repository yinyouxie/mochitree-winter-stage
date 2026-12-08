# 冬夜奶娃演奏台

[打开网页版](https://yinyouxie.github.io/mochitree-winter-stage/) · [GitHub 发布页](https://github.com/yinyouxie/mochitree-winter-stage/releases/latest)

| 平台 | 下载 | 运行要求 |
| --- | --- | --- |
| 安卓 | [下载 APK](https://github.com/yinyouxie/mochitree-winter-stage/releases/latest/download/MochiTree-Android.apk) | Android 8.0 或更新版本，使用系统 WebView |
| Windows | [下载安装程序](https://github.com/yinyouxie/mochitree-winter-stage/releases/latest/download/MochiTree-Windows-x64-Setup.exe) | Windows 10 或 11 x64，[Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/#download) |

下载后打开文件，按系统提示安装。应用里自带 8 首曲目和冬季雪景，启动时默认选中《平安夜》，点击播放即可离线演奏。通过「音频与 PV」可以导入 MIDI、转换 MP3 或 MP4，或添加静音的背景视频。应用和网页版各自保存导入的曲目，原有曲目可以在新设备或应用里重新导入。

## 从源码打包

从仓库根目录在 Windows PowerShell 里运行 `packaging/Build-Apps.ps1`。将以下依赖解压到 `-ToolDirectory` 指定的目录。

| 用途 | 依赖及目录 |
| --- | --- |
| 两个平台 | `mediapipe-hands/package` 放置 npm `@mediapipe/hands` 0.4.1675469240 的包内容，`mediapipe-LICENSE.txt` 放置 [MediaPipe 许可证](https://github.com/google-ai-edge/mediapipe/blob/master/LICENSE) |
| 安卓 | `build-tools-36.0.0/android-16` 放置 Android Build Tools 36.0.0，`platforms-android-36/android-36-ext19` 放置包含 `android.jar` 的 Android 36 平台。使用 JDK 17 或更新版本，通过 `-JavaHome` 指定安装目录 |
| Windows | `webview2` 放置 `Microsoft.Web.WebView2` 1.0.4370.26 的 NuGet 包内容，`nsis-3.13` 放置 NSIS 3.13，系统需安装 .NET Framework 4.8 |

```powershell
.\packaging\Build-Apps.ps1 -Platform Windows -ToolDirectory .\tooling -OutputDirectory .\dist
```

安卓构建使用发布者自己的签名密钥。将密钥库口令设为 `MOCHITREE_ANDROID_SIGN_PASSWORD`，用 `-AndroidKeyAlias` 指定密钥别名。

```powershell
.\packaging\Build-Apps.ps1 -Platform Android -ToolDirectory .\tooling -OutputDirectory .\dist `
  -JavaHome 'C:\Path\To\JDK' -AndroidKeystore 'C:\Path\To\signing.p12' -AndroidKeyAlias mochitree
```
