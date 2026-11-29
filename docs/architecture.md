# 架构说明

这份短文方便你在现有版本之后继续改。应用是 Flutter 3.50，只发布 Android。

## 目录

- `lib/theme/app_theme.dart`：浅色 / 深色、胶囊按钮和卡片圆角。
- `lib/models/models.dart`：影片、句子、闪卡、收藏、设置等数据结构。
- `lib/data/app_database.dart`：sqflite，数据只放本机。
- `lib/state/controllers.dart`：`SettingsController`、`LibraryController`、`StudyController`（Provider）。
- `lib/services/subtitle_parser.dart`：SRT / VTT / YouTube timedtext。
- `lib/services/organize_json.dart`：整理接口返回的 JSON，只按 id 合并，不改时间戳。
- `lib/services/deepseek_client.dart`：整理（temperature 0.2）和伴学（0.7）。默认带上关闭 thinking 的字段，若服务端拒绝未知字段会自动重试一次。
- `lib/services/asr/asr.dart`：可插拔识别。默认阿里云百炼；OpenAI / Groq / FunASR / WhisperX 走 OpenAI 兼容的 `/v1/audio/transcriptions`。
- `lib/services/youtube_service.dart`：用 `youtube_explode_dart` 取标题、公开字幕（偏好英文字幕）以及无字幕时的音轨（写入应用缓存，不进系统下载目录）。公开字幕和音轨失败时给出中文说明，并把本地视频 + SRT 作为退路。
- `lib/services/user_facing_error.dart`：导入决策（公开字幕 / 转写 / 去配置识别）和去掉 `Bad state:` 等前缀的用户可见错误。
- `lib/ui/player/player_page.dart`：只看和影子跟读共用播放页，用 `PlayerMode` 区分。画面底部有可拖动的胶囊形进度条（`seek_bar.dart`）。导入后若字幕仍在生成，本页显示进度并在句子到达后同步到当前播放位置。AI 伴学是页内底部面板，不会盖住视频。

## 字幕流水线

1. 若有公开时间轴字幕（YouTube timedtext 或本地 SRT / VTT），按 start/end 同步滚动条。优先用官方字幕。
2. DeepSeek 只翻译或轻度清理已经带时间的英文，返回 `{id, en, zh}`，调用方按 id 写回文本，时间戳保持不变。每批约 35 句。
3. 没有字幕时，对**影片自己的音轨**做识别（与播放器同一时间零点）。YouTube 用 `youtube_explode_dart` 在后台拉取音频到应用缓存；本地视频通过 `MainActivity` 的 `vlog_english/media` 通道用 `MediaExtractor` 抽出 m4a。较长音轨可按段切开再转写，先完成的句子会先写入数据库。未配置识别时，界面会说明并引导到「模型与识别」，同时仍可导入 SRT。音轨拉取失败时，再建议本地视频 + SRT。
4. 目前不分析画面，不做多模态「看图」。

## 闪卡规则

卡片的 `lemma` 全局唯一，多部影片里的同一个词会合并到总卡库，并用 `card_videos` 记住来源。来源只有 `tap` / `favorite` / `ai`（且 AI 建议必须点「加入闪卡」）。

## 构建

```bash
export VLOG_ENGLISH_KEY_PROPERTIES=/path/to/key.properties
flutter build apk --release --split-per-abi
```

签名证书指纹写在 GitHub Release 的校验一节，不要把 keystore 或 `key.properties` 提交进 git。
