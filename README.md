# XiCall —— 汐

一个自用的 iOS 伙伴 App：聊天、语音、视频、表情包，全都在一起。

- iOS 17+
- SwiftUI
- 通过 GitHub Actions（macOS runner）产出**未签名 IPA**，用 SideStore / AltStore 签名安装
- 后端：PC 上的 companion 服务（见 `server/`，后续加）

## 构建

push 到 `main` 即触发 `.github/workflows/ios.yml`；产物在 Actions → 对应 run → Artifacts → `XiCall-unsigned-ipa`。

## v0.1

- SwiftUI 聊天界面骨架（本地消息，未接后端）
- 设置里可填服务器地址
