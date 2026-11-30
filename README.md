<div align="center">

<img src="docs/logo.png" width="112" alt="看片跟读 logo">

# 看片跟读

**看懂英文视频，再跟读，把有用的词和句子留下来。**

[![Release](https://img.shields.io/github/v/release/HenryHam88/vlog-english?color=8FA68B&label=release)](https://github.com/HenryHam88/vlog-english/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/HenryHam88/vlog-english/total?color=A3B1BD)](https://github.com/HenryHam88/vlog-english/releases)
[![License](https://img.shields.io/github/license/HenryHam88/vlog-english?color=D9CBB4)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%207.0%2B-8FA68B?logo=android&logoColor=white)](#下载)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white)](https://flutter.dev)

**简体中文** | [English](README.en.md)

</div>

看片跟读是一款开源的 Android 英语学习应用。先把视频看懂（可理解输入），再单独进入影子跟读；遇到有用的词或句子，由你亲手留下来做成闪卡或收藏。学习数据只保存在这台手机上，目前不需要登录。

## 截图

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/1_home_light.png" width="190"><br><sub>首页（浅色）</sub></td>
    <td align="center"><img src="docs/screenshots/2_watch_light.png" width="190"><br><sub>只看</sub></td>
    <td align="center"><img src="docs/screenshots/3_shadow_light.png" width="190"><br><sub>影子跟读</sub></td>
    <td align="center"><img src="docs/screenshots/4_flashcards_light.png" width="190"><br><sub>闪卡</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/5_settings_light.png" width="190"><br><sub>设置</sub></td>
    <td align="center"><img src="docs/screenshots/6_home_dark.png" width="190"><br><sub>首页（深色）</sub></td>
    <td align="center"><img src="docs/screenshots/7_watch_dark.png" width="190"><br><sub>只看（深色）</sub></td>
    <td align="center"><img src="docs/screenshots/8_settings_dark.png" width="190"><br><sub>设置（深色）</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/9_providers_light.png" width="190"><br><sub>服务商</sub></td>
    <td align="center"><img src="docs/screenshots/10_provider_detail_light.png" width="190"><br><sub>服务商详情 · 测试连接</sub></td>
    <td align="center"><img src="docs/screenshots/11_roles_light.png" width="190"><br><sub>模型分配</sub></td>
    <td></td>
  </tr>
</table>

## 功能

**只看**
- 播放本地视频或 YouTube，句子卡片按播放器时钟滚动，英文较大、中文在下、带时间戳
- 粘贴 YouTube 链接后会先尝试公开字幕；没有时在后台拉取音轨并转写，配好识别即可直接进入学习界面
- 此屏没有麦克风，也不会进入跟读

**影子跟读**
- 独立入口，同一部影片和同一条句子滚动
- 播完一句后自动暂停，并留出略长于该句时长的跟读窗口
- 可以录音，再把你的声音和原句对照回放
- 默认不打分；录音结束后不会自动跳到下一句，由你点「下一句」或再次播放
- 可选单句循环

**闪卡与词表**
- 本片卡组和去重后的总卡库
- 对照内置的四级、六级词表（按字母顺序），查看本片或全部词表中尚未掌握的词
- 卡片只来自：你点过的词或短语、你收藏过的表达、你确认过的 AI 建议

**收藏与伴学**
- 手动收藏难句和有用的词，不会自动收藏
- 在只看和跟读页打开 AI 伴学底部面板，视频保持可见；上下文是本片字幕、当前句子和本片已保存的词

**模型配置**
- 固定的三屏：服务商 → 服务商详情 → 模型分配
- 内置 DeepSeek、阿里云百炼、OpenAI、Groq、Deepgram，也可以添加任意 OpenAI 兼容的自定义服务商
- 「拉取模型」从接口读取模型列表；每个配置都有「测试连接」，对话模型发一句短消息，识别模型上传 4 秒测试音频，结果显示耗时和中文原因

**其它**
- 浅色、深色、跟随系统；按钮和主要操作做成胶囊形圆角
- 内置演示短片，不联网、不配密钥即可试用上述流程
- 密钥保存在系统安全存储中

## 下载

从 [Releases](https://github.com/HenryHam88/vlog-english/releases/latest) 下载最新版本：

| 安装包 | 适用设备 |
| --- | --- |
| `vlog-english-<版本>-arm64-v8a.apk` | **绝大多数手机，推荐** |
| `vlog-english-<版本>-armeabi-v7a.apk` | 较老的 32 位设备 |
| `vlog-english-<版本>-x86_64.apk` | 模拟器、x86 平板 |

需要 Android 7.0 及以上。首次安装时需允许「安装未知来源应用」。新版本可直接覆盖安装，数据会保留。

<details>
<summary>签名证书指纹（用于校验 APK）</summary>

```
SHA-256: 0C:96:97:41:BC:ED:A1:A6:06:74:40:AD:CF:3A:46:04:4C:DF:8C:18:CD:5F:CA:A7:0C:65:1C:4B:47:D1:69:31
```

可用 `apksigner verify --print-certs <apk>` 核对。
</details>

## 快速开始

1. 安装后打开「演示短片」，先用「只看」顺着句子听，再从同一部片子进入「影子跟读」。
2. 点句子里的单词，确认后才会加入闪卡；点爱心收藏整句。
3. 若要让 AI 翻译字幕或在片子里伴学，到 **我的 → 模型与识别 → 服务商** 填写密钥（如 DeepSeek，或添加自定义的 OpenAI 兼容服务），点「测试连接」确认能连通；再到 **模型分配** 选择各项工作用的模型。
4. 导入 YouTube 且没有公开字幕时，应用会在后台拉取音轨并交给 **模型分配 → 语音识别** 指定的模型转写（默认阿里云百炼）。也可以随时导入 SRT / VTT。

> [!TIP]
> 不填写任何密钥时，只看、本地字幕、跟读、点词出卡、收藏和词表对照都可以使用。

## 隐私

- 影片记录、字幕、闪卡、收藏和学习统计只保存在本机，项目没有自己的服务器。
- API Key 存放在系统安全存储（Android Keystore）中，不会写入日志，也不会出现在本仓库里。
- 只有在你主动使用整理、伴学或云端识别时，相关文本或音轨才会发送到你配置的服务商。

## 已知限制

- **YouTube**：导入和在线播放需要手机能够访问 YouTube。会先尝试公开字幕；没有时会在后台拉取音轨并转写（需在设置中配置语音识别，密钥只留在本机）。公开字幕和音轨接口都不稳定，并且受使用条款与地区限制；若拉取失败，再改用本地视频 + SRT。这是在大陆网络下更可靠的退路，而不是导入链接的默认步骤。
- **本地视频**不依赖 YouTube。
- **DeepSeek** 与 **阿里云百炼** 在大陆网络通常可用。
- **OpenAI、Groq、Azure、Deepgram** 等识别接口需要设备能够访问其海外服务。
- **语音识别**依赖你配置的服务商。没有公开字幕时必须填写识别密钥才能自动转写。时间戳格式若与预期不符，请改用 SRT / VTT。
- **自动翻译**需要在「模型分配」里给「整理与翻译」配置一个可用的模型；未配置时仍可先用英文字幕学习，稍后使用「整理译文」。
- 只返回整段文本、不带时间的识别接口，句子时间按字数估计；带 segments 的接口时间准确。
- 目前不分析视频画面，也不提供跟读打分。
- 目前仅支持 Android，暂不支持多设备同步。

## 从源码构建

环境要求：Flutter 3.50（stable）、Android SDK、JDK 17。

```bash
git clone https://github.com/HenryHam88/vlog-english.git
cd vlog-english
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

发布签名从 `android/key.properties`（或环境变量 `VLOG_ENGLISH_KEY_PROPERTIES` 指定的文件）读取，未配置时使用 debug 签名。请不要把密钥库提交到 git。

更完整的模块说明见 [docs/architecture.md](docs/architecture.md)。

## 演示短片与词表

- 演示短片《港口咖啡馆的早晨》：文稿、画面与字幕由本项目原创，以 [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) 贡献到公共领域。英文语音使用 [eSpeak NG](https://github.com/espeak-ng/espeak-ng) 合成（合成器为 GPL-3.0）。详见 `assets/demo/ATTRIBUTION.txt`。
- 四级 / 六级词表提取自 [ECDICT](https://github.com/skywind3000/ECDICT)（MIT License，Copyright © 2025 Linwei），按字母顺序排列。说明见 `assets/cet/SOURCE.txt`。

## 反馈

欢迎在 [Issues](https://github.com/HenryHam88/vlog-english/issues) 中提出问题或建议。版本变更记录见 [CHANGELOG.md](CHANGELOG.md)。

## 许可证

本项目基于 [MIT License](LICENSE) 开源。
