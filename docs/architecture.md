# 架构说明

这份短文方便你在现有版本之后继续改。应用是 Flutter 3.50，只发布 Android。

## 目录

- `lib/theme/app_theme.dart`：浅色 / 深色、胶囊按钮和卡片圆角。
- `lib/models/models.dart`：影片、句子、闪卡、收藏、设置等数据结构。
- `lib/data/app_database.dart`：sqflite，数据只放本机。
- `lib/state/controllers.dart`：`SettingsController`、`LibraryController`、`StudyController`（Provider）。
- `lib/services/subtitle_parser.dart`：SRT / VTT / YouTube timedtext。
- `lib/services/organize_json.dart`：整理接口返回的 JSON，只按 id 合并，不改时间戳。
- `lib/services/models_config/`：模型配置的唯一数据模型（见下文「模型配置（固定结构）」）。`model_config.dart` 是服务商、角色和预设，`model_api.dart` 负责拉取模型和测试连接，`api_error.dart` 把 HTTP 和网络错误翻成中文。
- `lib/services/llm_client.dart`：对话请求，按角色解析出「服务商 · 模型」。整理用 temperature 0.2，伴学用 0.7。默认带上关闭 thinking 的字段；服务端拒绝未知字段或 `response_format` 时，会去掉它们自动重试一次。
- `lib/services/asr/asr.dart`：识别请求，按服务商的接口格式分派：
  - `openai`：`POST {base}/audio/transcriptions`，multipart，先试 `verbose_json` + segment，被拒再退回 `json`；
  - `dashscope`：百炼；
  - `deepgram`：Deepgram。
  只返回整段文本的接口：先把音轨解码成 16 kHz 单声道 WAV，按约 150 秒一窗（边界落在停顿里）上传，窗内的句子按能量/静音检测对齐到真实停顿（见下文「音轨解码与窗口转写」）。
- `lib/services/youtube_service.dart`：用 `youtube_explode_dart` 3.x 取标题、公开英文字幕（人工优先于自动；srv3 > srv1 > srv2）。没有字幕时拉取音轨：
  - 按 VISIONOS → ANDROID → IOS → TV 的顺序依次换客户端；
  - 自己用 2 MB 的 Range 分块下载，每块有超时和重试；
  - YouTube 间歇性返回 unavailable 时，分三轮退避重试；
  - 多语言 AI 配音的视频选原声轨。
  元数据失败时用 oEmbed 取标题。
- `lib/services/user_facing_error.dart`：导入决策（公开字幕 / 转写 / 去配置识别）和去掉 `Bad state:` 等前缀的用户可见错误。
- `lib/ui/player/player_page.dart`：只看和影子跟读共用播放页，用 `PlayerMode` 区分。画面底部有可拖动的胶囊形进度条（`seek_bar.dart`）。导入后若字幕仍在生成，本页显示进度并在句子到达后同步到当前播放位置。AI 伴学是页内底部面板，不会盖住视频。

## 字幕流水线

1. 若有公开时间轴字幕（YouTube timedtext 或本地 SRT / VTT），按 start/end 同步滚动条。优先用官方字幕。
2. 「整理与翻译」角色的模型只翻译或轻度清理已经带时间的英文，返回 `{id, en, zh}`，调用方按 id 写回文本，时间戳保持不变。每批约 35 句。
3. 没有字幕时，对**影片自己的音轨**做识别（与播放器同一时间零点）。YouTube 用 `youtube_explode_dart` 在后台拉取音频到应用缓存；本地视频通过 `MainActivity` 的 `vlog_english/media` 通道用 `MediaExtractor` 抽出 m4a。音轨先由 `MediaCodec` 解码成 16 kHz 单声道 16 位 WAV（原生只做这一步），之后切窗、静音检测、对齐都在 Dart 里完成，先完成的窗口会先写入数据库。未配置识别时，界面会说明并引导到「模型与识别」，同时仍可导入 SRT。音轨拉取失败时，再建议本地视频 + SRT。
4. 目前不分析画面，不做多模态「看图」。

## 模型配置（固定结构）

这是模型配置的**唯一**设计。以后加服务商、加角色或改界面，都在这个结构里改，不要另起一套。界面参考了 Cherry Studio 和 LobeChat：「服务商」和「默认模型 / 角色」分开管理。

### 两层数据

1. **服务商（`ModelProvider`）**
   - 字段：`id`、`name`、`format`（`openai` / `dashscope` / `deepgram`）、`baseUrl`、`apiKey`、`models`（已加入的模型 id 列表）、`builtin`。
   - 内置预设有 DeepSeek、阿里云百炼、OpenAI、Groq、Deepgram：不能删，也不能改名，但地址、密钥和模型列表都能改。
   - 自定义服务商一律按 OpenAI 兼容格式处理，id 形如 `custom-xxxxxx`。
   - `baseUrl` 填到 `/v1` 为止，端点会自动拼上 `/chat/completions`、`/models`、`/audio/transcriptions`。末尾加 `#` 表示地址原样使用，不再拼接。
2. **角色（`ModelRole` → `RoleBinding(providerId, model)`）**

   | 角色 | 用途 |
   | --- | --- |
   | `organize` 整理与翻译 | 字幕整理与翻译，不改时间轴 |
   | `tutor` 伴学对话 | 伴学问答 |
   | `tutorDeep` 讲这句（深入） | 留空时沿用 `tutor` |
   | `asr` 语音识别 | 没有公开字幕时把音轨转成英文句子 |

   代码只通过 `AppSettings.resolve(role)` 拿到 `ResolvedModel(provider, model)`，不直接读服务商。

### 界面（三屏，顺序固定）

```
我的 → 模型与识别
  ├─ 服务商（ProvidersPage）
  │     每行：名称 · 格式 · 已填密钥/未配置 · N 个模型
  │     底部「添加自定义服务商」
  │       └─ 服务商详情（ProviderDetailPage），自上而下固定为：
  │            名称（仅自定义）→ 接口地址 → API Key（可显示/隐藏）
  │            → 模型：「拉取模型」「手动添加」→ 模型列表（点选一个用于测试，可移除；标注 识别/对话）
  │            → 「测试连接 · 当前模型」+ 结果卡
  │            → 「保存」→（仅自定义）「删除服务商」
  └─ 模型分配（RolesPage）
        每个角色一张卡：当前「服务商 · 模型」、「更换」、「测试连接」+ 结果卡
        「更换」弹出底部面板：先选服务商，再选模型（识别角色把像识别模型的排在前面），也可直接输入模型名
```

### 拉取模型与测试连接

- **拉取模型**：`GET {base}/models`，Bearer 鉴权。解析 OpenAI 的 `data[].id`，也兼容 `models[]`。结果在可搜索的多选面板里勾选，然后加入列表。百炼和 Deepgram 没有公开的列表接口，会给出说明，并保留预设的模型。
- **测试连接**（`ModelApi.test`）对每个配置都真实发请求，并显示耗时：
  - 对话模型发一条 `max_tokens: 16` 的极短消息，显示「连接成功 · N ms」和模型回复；
  - 识别模型上传内置的 4 秒英文测试音频 `assets/asr/connection_test.m4a`，显示识别出的文字。
- **错误分类**（`ApiErrorKind`）：
  - 401，以及与模型无关的 403 →「密钥或权限有问题」；
  - 404 或 `model_not_found` →「模型或地址不对」；
  - 400/422 →「请求被拒绝」；
  - 429 →「请求太频繁或额度不足」；
  - 5xx →「服务端出错」；
  - Socket/TLS →「网络不通」；
  - 超时 →「超时」；
  - 返回的不是 JSON →「地址可能少了 /v1」。

  服务端原话会附在后面（去掉 request id）。测试按钮永远不会卡在加载状态：取样本失败也会显示结果卡。

### 存储与迁移

- 服务商（不含密钥）以 JSON 存在 SharedPreferences 的 `model_providers_v2`，角色存在 `model_roles_v2`。
- 密钥只存在系统安全存储里，键名是 `provider_key_<id>`，不会写进 prefs。
- 首次启动时如果没有 `model_providers_v2`，执行一次 `migrateLegacy`：
  - 旧的 DeepSeek 密钥、地址和三个模型名，迁到 `deepseek` 服务商和三个对话角色；
  - 旧的识别设置按原来的 `asrProvider` 迁到对应服务商和 `asr` 角色。FunASR、WhisperX 和其它自建地址迁成「自定义识别（旧设置）」服务商；
  - 旧的键全部保留不删，回退版本也不会丢数据。

## 闪卡规则

卡片的 `lemma` 全局唯一，多部影片里的同一个词会合并到总卡库，并用 `card_videos` 记住来源。来源只有 `tap` / `favorite` / `ai`（且 AI 建议必须点「加入闪卡」）。

## 测试

- `flutter test`：单元测试，加上 `test/qa_*_test.dart` 的 QA 用例。QA 用例驱动真实的页面和数据库（sqflite ffi），平台插件用假的实现（`test/support/fake_plugins.dart`），HTTP 用 `MockClient`。要出截图，运行 `QA_SHOTS=1 flutter test test/qa_settings_test.dart test/qa_app_test.dart --update-goldens`，图会写到 `docs/screenshots/qa/`。
- `tool/harness/`：需要真实网络的测试，不在 CI 里跑。
  - `audio_pull_test.dart`：拉取音轨，并用 ffprobe 检查和完整解码。
  - `audio_repeat_test.dart`：重复拉取的压力测试。
  - `pipeline_e2e_test.dart`：导入 → 字幕 / 音轨 → 识别 → 整理翻译 → 写库，整条链路都用真实服务。测试接口从环境变量读取，密钥不打印。
- 测试报告见 `docs/test-report-v0.1.3.md`。

## 构建

```bash
export VLOG_ENGLISH_KEY_PROPERTIES=/path/to/key.properties
flutter build apk --release --split-per-abi
```

签名证书指纹写在 GitHub Release 的校验一节，不要把 keystore 或 `key.properties` 提交进 git。


## 音轨解码与窗口转写（v0.1.4）

```
音轨 (m4a/mp4/webm)
  └─ 原生 MediaCodec 解码 → 16 kHz 单声道 WAV（PcmConvert：混音、抗混叠重采样、float/16 位）
       └─ Dart: Pcm16 → planWindows（≈150 s，边界取附近最长停顿）
            └─ 每窗：能量检测 → 全静音则不上传 → WAV 上传 → 文本
                 ├─ 带 segments：直接用，加窗口偏移
                 └─ 纯文本：splitSentences → 音节权重映射到「语音累计时长」→ DP 单调匹配停顿 → 句子起止
```

- 护栏：每窗上传前检查能量；连续 2 段有声音却返回空文本就停止并给出中文报错；每窗生成一行诊断（大小、秒数、返回字数）显示在进度里。
- 解码失败时的最后手段：整段文件一次上传（超过上限则报错并建议 SRT）。
- 原生 `sliceAudio`（MediaMuxer 切 m4a）已不再被管线使用。
