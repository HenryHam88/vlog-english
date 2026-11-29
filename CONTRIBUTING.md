# 参与贡献

欢迎提交 Issue 和 Pull Request。

## 开发

需要 Flutter 3.50（stable）、Android SDK 与 JDK 17。

```bash
git clone https://github.com/HenryHam88/vlog-english.git
cd vlog-english
flutter pub get
flutter analyze
flutter test
```

请不要在 Issue、Pull Request、日志或配置样例里粘贴 API Key。

发布签名从 `android/key.properties` 或环境变量 `VLOG_ENGLISH_KEY_PROPERTIES` 读取，未配置时使用 debug 签名。密钥库不要提交到仓库。

版本变更请写进 [CHANGELOG.md](CHANGELOG.md)。
