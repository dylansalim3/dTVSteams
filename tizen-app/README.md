# dTVSteams for Samsung Smart TV (Tizen `.wgt`)

此資料夾提供 **Hosted Tizen Web App** 設定，讓你免付費、免越獄（無須 Jailbreak），透過 Samsung 官方開發者模式將 `https://dtvsteams.pages.dev/?tizen=1` 打包為獨立電視 App 安裝到 Samsung Smart TV 上；並支援 **雲端電視配對碼**，讓手機 App 或網頁版可直接推播影片到你的 Samsung 電視。

## 前置準備
1. 下載並安裝 **Tizen Studio**（含 CLI 與 Certificate Manager）。
2. 在 Tizen Package Manager 安裝：
   - **TV Extensions**
   - **Samsung Certificate Extension**

## 步驟一：在 Samsung 電視開啟開發者模式
1. 確保電視與電腦在同一個 Wi-Fi / 區域網路。
2. 打開電視的 **Apps** 畫面，使用遙控器按數字鍵 **`12345`**。
3. 將 **Developer Mode** 切為 **ON**，並輸入你這台電腦的區網 IP（例如 `192.168.1.100`）。
4. 按確定後重新啟動電視（長按遙控器電源鍵重新開機）。

## 步驟二：建立 Samsung 免費開發者憑證
1. 連線電視並檢查裝置代號：
   ```bash
   sdb connect <電視IP>:26101
   sdb devices
   ```
2. 打開 **Tizen Studio → Certificate Manager**：
   - 點 **`+`** → 選 **Samsung**（不要選 Tizen）→ **TV**。
   - 依指示登入免費 Samsung 帳號建立 Author Certificate。
   - 在 Distributor Certificate 選 **Public**，系統會自動帶入已連線電視的 DUID。
   - 記下並啟用這個 Profile 名稱（例如 `dtv-samsung`）。

## 步驟三：打包並安裝 `.wgt` 到電視
在 PowerShell 執行（將 `<電視IP>` 與 `<憑證名稱>` 換成你的值）：

```powershell
.\tizen-app\package-tizen.ps1 -TvIp <電視IP> -Profile <憑證名稱>
```

安裝完成後，「**dTVSteams**」App 會出現在 Samsung TV 的 Apps 清單中。

## 如何用手機／電腦傳送影片到 Samsung 電視？
1. 在 Samsung TV 打開 `dTVSteams`（`.wgt` 或電視瀏覽器打開 `https://dtvsteams.pages.dev`）。
2. 點上方工具列的 **「電視配對」**（若以 `?tizen=1` 啟動會自動啟用接收並記住配對碼），畫面會顯示 **6 位數電視配對碼** 與 QR Code。
3. 在手機 dTVSteams App 或網頁版點 **「傳送到電視」**，輸入該配對碼（或掃描 QR Code 自動帶入）送出後，Samsung 電視即會自動開啟播放該集影片／詳情頁！
