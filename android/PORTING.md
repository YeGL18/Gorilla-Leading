# Gorilla Leading Android 對照及分階段交付

Swift 參照係目前工作區，包括未提交嘅 F Mode、LPG 同相機／地圖改動。Android 起點係 `com.gorilla.leading` 0.3-test、Java Views、Android 15+。泊車互助沿用現有 `MainActivity`、`ScannerActivity`、`Session`、`Api`、`PushService` 同伺服器。既有 iOS、Android 試用 APK 同後端檔案留喺原位。

| 功能 | iOS 入口、流程與資料 | Android 試用版缺口 |
|---|---|---|
| 首頁地圖、縮放、地址膠囊 | 主頁 `ContentView` → `MapView` / MapKit。手勢移動、縮放、方向跟隨、地圖／衛星／展開，地址膠囊展開地址、速度、狀態同泊車記憶。座標 WGS84，地址來自反查，地圖相機動畫在 `MapCameraMotion`。 | 無地圖或本機定位。 |
| 泊車記憶、樓層、相片 | 地址膠囊 → 泊車記憶／地圖泊車標記 → 地點、樓層、車位、相片、尋車／分享、離場、歷史。氣壓曲線、每地點或每次樓層、範圍和群組、最近刪除。共享 defaults 用 `parking_floor_store_v1` 編碼停車場／點／範圍；點含 UUID、經緯度、日期、樓層、氣壓、咪錶、識別欄位。照片 metadata 在 `parking_photos_list`，JPEG 存 Documents。 | 無個人泊車記憶；現有相機只供車牌 OCR。 |
| 到訪及行程回看 | 設定 → 到訪記錄；地圖 → 行程回看。Core Location visits、移動分類同 GPS 時序，`visit_records`、`motion_segments`、`trip_replays_v1`（版本化 JSON，點、事件、預測、時間、保留日數）。回看可拖時間軸同檢視事件。 | 無本機歷史。 |
| 路線、目的地同預測 | 地圖搜尋／目的地／咪錶、膠囊 → MapKit 路線、時間、返回／繼續。 `Destination` 存命名座標；`TripPredictor` 用時段、地點同到訪序列做預測，資料在 `trip_predict_*_v1`。 | 無。 |
| 咪錶 | 地圖圖層／目的地附近提示、車型篩選、咪錶詳情及路線。運輸署位置及佔用 CSV 以車位 ID join；空置、佔用、暫停、舊資料、未知要分開，跟 Swift 費用／時段／刷新策略。 | 有「入返咪錶」提醒範本，無咪錶圖層。 |
| 機場落客 | 地圖搜尋 → 航空公司（IATA、中文、英文）→ 客運大樓、行段、落客區及座標。用 `airport_drop_off.json`，含未有建議同近似座標。 | 無。 |
| LPG 加氣站 | 地圖搜尋／圖層 → 站點詳情／導航。`lpg_stations.json` 有中英文名址、座標、專用同開放狀態。 | 無。 |
| 交通相機 | 地圖圖層、相機詳情同設定。 `traffic_cameras.json` 有 SEC/RLC、座標、方向文字同部分限速。`CameraApproachPolicy` 按車速、朝向、精度、接近方向同冷卻判定，再提示／讀出。 | 無。 |
| 時速儀表、遊戲遙測 | 時速頁；GPS、km/h 或 mph、HUD／旋轉、G-force、加速／性能場次、F Mode、遊戲儀表。Assetto Corsa UDP 9996，little-endian 12-byte 命令、328-byte 行車樣本、408-byte UTF-16 握手。 | 無。 |
| 設定、備份 | 設定 → 外觀、地圖、泊車、到訪、音效、時速、資料備份、語言；有 20 個 `*.lproj`。iOS `GorillaLeadingBackup` v1 binary plist envelope（SHA-256、defaults 白名單、照片、回滾）。 | 有互助連線／帳戶設定，無駕駛或備份設定。 |
| 泊車互助 | 地圖掃描入口 → OCR／手輸 → 確認收件人 → 範本或自訂提醒 → 對話、回覆、檢舉、封鎖；可綁多用戶同車牌。iOS 有 Apple 登入／連結及電郵 OTP。 | Android 已有 CameraX／ML Kit、OTP、車牌綁定、訊息、FCM 及帳戶管理。Android 暫用現有電郵登入。 |
| 其他程式碼入口 | 初次介紹、App 資料頁、iOS 背景／Live Activities／Widget、CarPlay、Duo 版面、車藍牙離場判斷、天氣／日夜時相、Haptics／SFX、快捷指令及 Apple Intelligence 車位辨識、香港的士地點／測試工具。 | Android 有互助 onboarding 同玻璃 tab bar。其餘需要按平台及用途逐個對照。 |

## 交付順序

1. 主頁地圖及地址膠囊、前景定位、手動泊車記憶、樓層和相片、泊車通知、背景駕駛狀態、基本 GPS 時速、Android 本機備份，保留泊車互助。
2. 機場落客、LPG、交通相機及咪錶圖層。
3. 行程和到訪、路線及目的地預測。
4. 遊戲遙測、進階儀表及設定、iOS 備份交換、泊車自動化及其他平台等效功能。

每次交付列實裝、裝置驗證同限制。階段 1 使用 OpenStreetMap 底圖，Android Geocoder 同系統定位；以使用者由可見畫面啟動嘅 location foreground service 取代背景駕駛狀態；以私密通知及系統計時器顯示泊車狀態。背景通知會受通知權限、鎖屏私隱設定、強制停止同 OEM 省電限制。泊車記憶同駕駛通知同互助後端帳戶獨立。

## 階段 1 · 0.4-stage1（versionCode 4）

Android 15+ 安裝檔係 `android/dist/GorillaLeading-stage1.apk`，沿用試用版嘅本機 debug 簽署。SHA-256 係 `61c530f3d2f13b9f741c66e1663ee9d0549b5fe55ae3b6ccacafb0ee35f0367b`。

- 時速／主頁／設定係三個主要入口。喺主頁左側掃描圖示打開泊車互助，再選掃描、手動輸入車牌、對話或車牌設定。
- 地址膠囊可以展開、複製座標同將地點交俾外部地圖。底圖支援拖移、雙擊、捏合、縮放按鈕，影像喺手勢停止後按畫面載入。固定北向。Android Geocoder 反查未完成或失敗時顯示座標。
- 停車可以用定位或長按地圖選點。地址、樓層、車位及最多三張相片可以修改。有泊車歷史、手動離場及尋車。用 Android 相機或 Photo Picker，將縮小後嘅 JPEG 存到 app 私有資料。
- GPS 時速同背景駕駛狀態用定位權限。喺時速頁啟動背景駕駛狀態之後，前景服務繼續收定位。服務冇重啟自動恢復。泊車計時由系統通知顯示；地址、樓層使用私密通知。大約位置可能冇車速。
- 駕駛設定有跟隨系統／深色／淺色、廣東話／英文。原有泊車互助界面保持廣東話。
- 備份透過 Android 文件選擇器。Android JSON v1 envelope 用 SHA-256 校驗，保存泊車記錄、相片、駕駛外觀同語言。還原先驗證再確認，以原子檔案方式替換本機記錄。互助帳號、token、車牌草稿同訊息資料獨立。Swift 二進位 plist 交換留待後續階段。

iOS 26.1 模擬器用現行 Swift 編譯，地圖展開、拖動大小、縮回預覽測試 1/1 通過。Android 端以 API 35 安裝並運行；既有試用版已驗證可原地升級。8 個 Android JVM 單元測試通過。後端測試 26 項，25 項通過、1 項跳過。Android API 基址、OTP、車牌授權及訊息請求維持原有格式。

Android 模擬器實際流程確認拒絕定位後仍可縮放、長按選點、反查地址、儲存 B2／A17 同用相機加入 JPEG。已啟動背景狀態後熄屏，注入速度更新到 41 km/h，返到前景後停止服務。有 PIN 鎖屏時再驗證系統通知內容更新到 28 km/h；該模擬器鎖屏畫面未展示靜音通知卡。系統文件選擇器匯出後刪除測試記錄，從匯出檔案還原，再核對所有欄位同 JPEG 一致。Android 裝置測試 6/6 通過，包括互助對話／草稿／返回／鍵盤同損壞備份拒絕。

地圖快取只取畫面所需底圖，手勢後載入，隱藏地圖時停止更新。駕駛畫面停用持續光球動畫同即時玻璃折射。用模擬器 screenrecord 同 gfxinfo 檢查，記錄到圖層切換及縮放，軟件圖形模擬仍有明顯掉幀。真機流暢度、續航同 OEM 省電行為未量度。

- [OpenStreetMap 底圖使用政策](https://operations.osmfoundation.org/policies/tiles/)
- [Android 定位前景服務](https://developer.android.com/develop/background-work/services/fgs/service-types#location)

## 階段 2 · 0.5-stage2（versionCode 5）

安裝檔係 `android/dist/GorillaLeading-stage2.apk`，可覆蓋安裝階段 1。SHA-256 係 `2a75c5862ffe8b9bf968ad62fdec450108199a52fed6ce62945d00a914117ae3`。

- 主頁地圖工具列加入圖層。機場落客按 IATA、中文或英文名稱搜尋，顯示客運大樓、行段同建議落客區，地圖提示估算座標。未有對照嘅航空公司仍顯示大樓同行段。
- 加氣站及交通相機圖層可搜尋、查看標記同資料來源。加氣站顯示資料所載運作狀態及資料日期；相機顯示 SEC／RLC 同來源提供嘅限速。接近警示同讀出仍待移植。
- 咪錶用運輸署位置及佔用 CSV，按車位 ID 合併。先選車型，再查地圖中心 1.5 公里內最多 100 個車位。可重新查目前地圖範圍。圖層可見時刷新；過期、缺失同運作異常分開顯示。費用、時限同收費時段以供應資料為準。
- 航空公司、加氣站同相機 JSON 由現行 Swift 資源直接打包。地點詳情可交俾外部地圖導航。底圖、地址反查及外部導航結果會按服務供應同網絡而變。

Pixel 9 Pro API 35 模擬器由階段 1 原地升級，B2、A17 同 JPEG 保留。已驗證 CX → T1／B、C 行段 → 1 號落客區，薄扶林加氣站詳情、測速相機詳情、私家車／的士咪錶篩選，以及香港運輸署即時回傳嘅已佔用狀態與收費。駕駛介面切換深色同廣東話後重新載入正常，停止背景服務後離開 App 已確認服務結束。10 個 JVM 單元測試同 6 個 Android 裝置回歸測試通過。最終 APK 已再次睇過深色及淺色系統列。

下一階段仍要處理到訪、行程回看、App 內路線、目的地預測、遊戲遙測、進階儀表、語言及外觀全面覆蓋。自動泊車與離場、氣壓樓層、車位辨識、提醒、分享尋車、相機接近警示、CarPlay 等效方案及 Swift 備份交換亦未齊。實際互助 OTP 郵件及遠端推送待用正式服務及裝置驗證。

- [香港運輸署咪錶位置及佔用資料](https://data.gov.hk/en-data/dataset/hk-td-msd_1-metered-parking-spaces-data)
- [香港國際機場航空公司資料](https://www.hongkongairport.com/en/flights/airlines-information/airlines.page)
- [機電工程署石油氣加氣站資料](https://www.emsd.gov.hk/tc/gas_safety/lpg_vehicle_scheme/publications/general/location_of_lpg_filling_station/index.html)
- [Android 鎖屏通知顯示選項](https://support.google.com/android/answer/9079661)

## 階段 3 · 0.6-stage3（versionCode 6）

安裝檔係 `android/dist/GorillaLeading-stage3.apk`。SHA-256 係 `c32cff58133b8e07312e7e4d52627bc5b43510ec6f314ffed1eeec8a061f8a58`。

- 主頁地圖放喺地址膠囊上面。左側集中掃描、跟隨、搜尋同圖層，角落手柄展開及拖曳改尺寸。地址膠囊可就地展開個人泊車記憶，亦可以進入樓層、相片同尋車操作。
- 主頁右上時鐘進入行程、到訪及泊車記錄。行程同到訪存於本機 SQLite，使用定位樣本嘅時間、座標、精度、車速及高度。回看按日期揀行程、拖時間軸、播放、變速及跟隨地圖。長定位斷點分開畫。
- 地圖搜尋或設定可儲存目的地。Android 用相近出發地、工作日／週末及相近時段嘅已完成行程做推測。選擇目的地後可在 App 查道路路線、路程、時間及分段指示，亦可以交俾系統地圖。
- API 35 模擬器由階段 2 覆蓋安裝，錄到一段 18 秒、最高 50 km/h 嘅合成 GPS 行程，並用時間軸回看。階段 3 將約 290.6 米錯標為 290.6 公里，累積版本已修正公里換算。實際道路路線及新圖表以階段 4 嘅驗證為準。

## 階段 4 · 0.7-android（versionCode 7）

累積安裝檔係 `android/dist/GorillaLeading-Android.apk`，Android 15 或以上，套件名 `com.gorilla.leading`。沿用之前交付嘅本機 debug 簽署，適用於同一簽署嘅試用版原地升級。SHA-256 係 `3f4164aa8e5d1828d8c2258da8e87ac2a35e9f5cab00b07af8f8bb38e5a577d9`。

| 入口 | 累積版本操作及實作 | 同現行 iOS 有差異嘅地方 |
|---|---|---|
| 主頁及地址膠囊 | 下方地圖預覽、捏合及雙擊縮放、拖曳角落改尺寸、點角落縮回、方位／路向跟隨、長按選點。地址膠囊顯示距離、泊車計時、時速同地址，右側係泊車記憶及最佳路線。點擊或垂直拖曳收放。長按地址可複製座標或開導航。底圖只載入可見範圍，縮放期間沿用已快取圖磚。 | 底圖係 OpenStreetMap，反查用 Android Geocoder。文字、交通資料、方位動畫同玻璃效果會有差異。APK 冇內置衛星供應商，Gradle 可透過 `satelliteTileUrl` 同 `satelliteAttribution` 配置授權圖磚。 |
| 行程、到訪及目的地 | 日期庫、行程統計、回看地圖、同步時速／海拔圖、點圖拖動播放位置、到訪到離時間、命名目的地、時段預測。路線使用 FOSSGIS OSRM，按用戶確認先將起終點交俾服務。 | 預測使用單一終點，未重現 Swift 多段到訪序列及完整行程事件資料。路線時間受服務覆蓋影響，未接 Apple 即時交通，逐向導航交俾外部導航。 |
| 咪錶及地圖搜尋 | 香港運輸署位置及佔用、車型、空置及收費；航空公司／行段、LPG 加氣站、交通相機及香港的士考試地點沿用 Swift 資料。可按相機距離、方向及接近狀態播提示，或用系統語音。 | 地圖顯示受網絡、資料更新和定位精度影響；交通相機路段語音仍需實車驗證。 |
| 時速頁及電腦遙測 | 直向三張儀表卡、橫向並排、GPS／mph、隱藏數值、平滑、G-force、性能場次、全屏 F Mode；UDP 9996 接 Assetto Corsa 行車樣本及車款、賽道、圈速、RPM、檔位。 | Android 感應器同 Swift 動畫效果不同。實體電腦同真車 G-force 仍需驗證。 |
| 泊車記憶及背景駕駛 | 駕駛前景服務、GPS 停留／離場、自選已配對車輛藍牙斷開、氣壓參照樓層、泊車提醒、相片／分享尋車、私密通知、計時同桌面小工具。相片頁可用本機文字辨識提出樓層及車位建議，需人手確認。 | 必須先由可見 App 畫面啟動背景駕駛。Android 由系統決定鎖屏卡片同提醒送達時刻。樓層用手動參照值推算，未移植 Swift 多次學習、停車場範圍／群組及 VLM 流程。文字辨識主要支援拉丁字母及數字。未實測 OEM 省電、車藍牙或氣壓感應器。 |
| 設定及備份 | 設定有車輛、泊車、地圖、目的地、主題、光球、音效震動、行程保留、備份及語言。共用 Swift 20 語言表。Android JSON v2 可保存個人記憶、相片、到訪、行程同目的地，兼容 Android v1。可匯入 Swift bplist，或匯出 Swift 可讀嘅 plist。 | 互助現有介面仍以廣東話為主，新介面部分字串用後備翻譯。Swift 交換只映射共同欄位同目前泊車相片。帳戶資料由互助後端管理。未移植 Swift 天氣時相、完整 Duo、完整入門展示及診斷工具。 |
| 泊車互助及車載 | 保留原有電郵 OTP、車牌 OCR／綁定、訊息、對話回覆、回報及封鎖。同一 Android Auto 服務可列出泊車及儲存目的地，並轉交導航。 | Apple 登入／帳戶連結需要額外 OAuth 及後端設定。FCM 需要 Android Firebase 配置同伺服器憑證。Android Auto 使用 host 模板，未在車機驗證。 |

備份用合成樣本驗證。Swift 用現行 `GorillaBackup` 編碼建立測試檔，Android 成功讀取相片、泊車、到訪及行程。Swift 正式解碼器亦讀到 Android 匯出嘅 1 張相片、1 個泊車地點及 2 段行程。路線實測由香港模擬定位查到西九龍一條 6.3 公里、約 8 分鐘嘅道路路線。

API 35 模擬器完成覆蓋安裝。11 項 JVM 測試同 8 項裝置測試通過，涵蓋互助對話和鍵盤、資料還原、目的地預測、Assetto Corsa 合成 UDP 握手／訂閱／123 km/h 儀表，以及停用遙測後切返 GPS。熄屏 GPS 測試確認舊泊車記錄離場，停低後建立新泊車記錄。累積 APK 再核對地圖展開及縮回、縮放按鈕、地址膠囊上下拖動、展開泊車記憶、行程圖表跳轉同播放。拒絕定位權限及 PIN 鎖屏通知內容更新嘅觀察見階段 1。

iOS 26.1 模擬器編譯現行 Swift。三個主頁地圖驗證入面，預覽控制／拉伸同地圖膠囊間距／縮回兩項通過，Swift 原版嘅節能循環測試有一項斷言未通過。Android 流暢度及耗電現時只有模擬器及程式層面觀察，未有真機量度。

- [FOSSGIS 路線服務資料及使用條件](https://routing.openstreetmap.de/about.html)
- [Android Auto 地點模板](https://developer.android.com/training/cars/apps/poi)

## Android 0.8

安裝檔係 `android/dist/GorillaLeading-0.8-android.apk`。Android 15 或以上，沿用 `com.gorilla.leading`、原有本機簽署同 0.7 資料格式。0.7 APK 保留喺原位。SHA-256 係 `8ee93b34031e60dfc3710ffadd7a5b64a95beaf3541dbc810d03c754756dd057`。

| 功能 | 操作 | 實作差異 |
|---|---|---|
| Duo 版面 | 展開摺機或寬視窗，直向工具列靠右、橫向靠左。橫向地圖與地址膠囊並排，設定喺地圖上開側面板。時速先顯示簡潔數字，點擊可展開儀表。橫鉸半摺時地圖及儀表用上半，地址膠囊同設定用下半。分隔式直鉸用兩欄。 | Android 使用 Jetpack WindowManager 回報嘅可分隔鉸位。系統狀態列、導航列同液態玻璃效果按平台顯示。冇鉸位資料嘅寬視窗會按尺寸切換。 |
| 衛星圖 | 地圖模式依次切換普通、衛星同光球。新版預設使用香港地政總署影像及香港地名圖層，跟 App 語言選繁體、簡體或英文地名。地圖角落可查看來源。 | 香港有航拍及地名，大灣區同全球嘅影像解像度由服務覆蓋決定。Android 仍用平面圖磚，Swift 嘅 MapKit Hybrid Flyover 有立體效果。 |
| 停車場範圍 | 泊車記憶 → 停車場範圍，或設定 → 停車場。儲存泊車後自動學習位置分組及範圍。可按準星加點、拖角點、按邊中點插點、復原或取消。新記錄會先配對包含位置嘅手繪範圍。 | 自動範圍用泊車點推算，手繪多邊形會拒絕交叉或過細嘅圖形。氣壓樓層用已確認嘅同一場地讀數。 |
| 多段目的地預測 | 搜尋地圖 → 預測目的地。從反覆連接嘅行程及到訪推算下一站同再下一站，顯示樣本同信心，可只行下一站或計算經兩站嘅道路路線。高信心出發預測會暫時喺主頁出現。 | 預測係本機根據實際記錄重算。需要三個配對樣本先建議第二站，送出路線查詢時使用 FOSSGIS。Swift 用自己嘅學習及回饋模型。 |

0.7 已儲存嘅泊車資料會自動分組。新版 Android 備份保留停車場、範圍及氣壓樣本，Swift 格式會映射停車場同手繪多邊形。

iPhone Duo 模擬器用現行 Swift 原始碼，實際切換直向、橫向、普通及衛星地圖、設定同時速頁。交付 APK 喺 Android 寬視窗驗證咗直向右側工具列、橫向左側工具列、設定側面板返回主頁，以及时速簡潔模式展開儀表。Android 實際載入香港衛星影像同地名，泊車準星加點、復原、儲存及取消亦通過。三次合成行程成功預測兩站，FOSSGIS 回傳按次序途經兩站嘅實際道路路線。Swift 正式解碼器讀到 Android 匯出檔，檔案保留四個泊車範圍頂點。

16 項 JVM 測試通過。10 項 API 35 裝置回歸通過，涵蓋互助、遙測、備份、泊車範圍，以及向 Android 版面注入半摺鉸位事件後檢查地圖及泊車控制分布、設定位置同返回。專用摺機 AVD 反覆出現系統無回應，實體鉸位回報及氣壓讀數未用真機驗證。

- [地政總署影像圖磚](https://portal.csdi.gov.hk/csdi-webpage/apidoc/ImageryMapAPI)
- [地政總署地名圖層](https://portal.csdi.gov.hk/csdi-webpage/apidoc/MapLabelAPI)
- [Android 摺疊裝置配置](https://developer.android.com/codelabs/android-window-manager-dual-screen-foldables)

## Android 0.9

安裝檔係 `android/dist/GorillaLeading-0.9-android.apk`，Android 15 或以上，沿用原有套件名同簽署。SHA-256 係 `20c75ef640937859a57faa7318ad2b8ac06666fb714497d20c654958417b2ea7`。

- 泊車互助用獨立畫面。右上角對話旁邊係「車牌與提醒設定」齒輪。一般設定 tab 用 iOS 原版嘅分組順序，外觀、地圖及泊車功能可以就地展開。車牌、帳戶及連線管理喺互助設定。
- 主頁行程及到訪圖示低過 GPS 膠囊。GPS 會顯示定位權限、定位關閉、等候、就緒、微弱同訊號丟失。膠囊可切換地圖詳情，長按可重新置中。狀態變化用短光暈提示。
- 調整主頁地圖及地址膠囊收放、按壓回彈、tab 選中移動同互助頁出現。系統停用動畫時跳過呢啲過渡。
- 主頁同行程回看可以用官方 Google Maps SDK。有效 key 及 Google Play services 可用時，顯示 Google 普通或混合衛星底圖。交付 APK 冇 Maps API key，繼續載入 OpenStreetMap 同香港地政總署影像。道路路線仍用 FOSSGIS。設定方式見 [Android README](README.md)。

16 項 JVM 測試及 10 項 API 35 裝置回歸通過。模擬器驗證定位關閉及重新接收 GPS，行程掣比定位膠囊低 8dp。核對一般設定展開、泊車互助右上齒輪、車牌設定及完成返回。

Apple 登入、Flyover 立體效果、逐頁動效一致性同真機耗電仍待處理或驗證。車藍牙、氣壓、Android Auto 同實體鉸位亦未用真機驗證。

- [Google Maps SDK for Android 金鑰設定](https://developers.google.com/maps/documentation/android-sdk/get-api-key)


## Android 0.10

安裝檔係 `android/dist/GorillaLeading-0.10-android.apk`。最低 Android 15，沿用 `com.gorilla.leading` 同舊 APK 嘅簽署，可原地覆蓋。SHA-256 係 `89048d238bc2decff76ef810d4c0c8bda319c79821e87d869a063e611b785861`。

- 泊車互助主畫面直接用 CameraX 掃牌，ML Kit 喺裝置辨識。即時結果保留約四秒，拍照結果等用戶確認。開啟設定、對話、手輸或離開 App 會釋放即時相機。拒絕相機權限仍可手輸。
- 車牌與提醒、對話入口、手動車牌鍵盤同電郵登入改用對應嘅分組版面。確認掣會檢查格式同綁定授權。相機相片用完會移除暫存檔。登入、車牌、收件人檢查同訊息沿用原有服務。
- 地址膠囊上下掃時跟手改高度同闊度，底邊保持固定，放手後收起或展開。設定內地圖、泊車同觸感用行內控制，交通相機、到訪記錄及備份有分組子頁。高頻追蹤將前景地圖定位間距由 2.5 秒調到 1 秒，平滑追蹤及 GPS 卡爾曼濾波可獨立設定。
- 此 APK 沿用 OpenStreetMap 同地政總署影像。Google SDK 已接入，啟用需要 Android Maps API key。Swift Flyover、Apple 登入及完整氣壓樓層曲線仍有差異。車藍牙、實體氣壓、摺機鉸位、Android Auto 同長時間耗電未有真機驗證。

17 項 JVM 測試同 12 項 Android API 35 裝置測試通過，包括實際觸控注入驗證地址膠囊拖動期間改高度同底邊位置，以及以合成車牌相片驗證 ML Kit 辨識、確認入口及暫存清理。備份、摺機版面、停車場範圍、遙測及泊車互助回歸通過。iOS 26.1 以最新 Swift 模擬器建置完成首頁、地圖設定同泊車互助逐頁對照。

Android 模擬器另外完成相機拒絕後手動輸入、授權後同頁開啟即時相機、上下掃收放膠囊及熄屏定位測試。熄屏時注入 GPS，駕駛通知更新到約 41 km/h。動效及耗電仍需真機量度。

最終 APK 確認即時相機喺齒輪頁及登入表單釋放，完成返回後重開。Android 原生相機由掃牌頁成功啟動，取消後回到即時掃描。

另核對交通相機開關返回後保持設定，備份匯出及還原入口可用，地圖追蹤、卡爾曼同地圖模式設定可由子頁返回。
