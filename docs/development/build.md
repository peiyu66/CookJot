---
layout: cookjot
title: 建置與驗證
permalink: /development/build/
---
# 建置與驗證

[回開發文件索引]({{ '/development/' | relative_url }})

- 在 Mac 用 Xcode 開啟 `CookJot.xcodeproj`，選 CookJot scheme 和可用的 iPhone 模擬器執行。專案最低部署目標為 iOS 17；目前開發與測試以 iPhone 為主。實機安裝請使用自己的簽署設定。
- 在專案根目錄執行 `Tests/check-local-notebook.sh`，可驗證資料模型、儲存和食譜分享文字的規則。另可在 Xcode 執行 CookJotUITests。
- App 沒有外部套件依賴。GitHub Pages 的首頁取自專案 README，其餘公開頁面使用同一套排版。
