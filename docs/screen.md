# 座標系とスクリーンショット

タップなどの座標系と画面の向き、スクリーンショットの縮小、iPad のウィンドウ表示、表示が複数ある端末（iPhone Duo）の扱いについて説明します。全体の入口は [README](../README.ja.md) です。

## 座標系と画面の向き

- 座標は **前面アプリの表示の向き（interface orientation）での、画面左上を原点とするポイント単位** です。縦向きなら 402×874、横向きなら 874×402 の範囲で指定します（iPhone 17 Pro の場合）。
- 画面の外の座標（`0 ≤ x < screen.width`、`0 ≤ y < screen.height` の外）への `/tap`・`/press`・`/swipe`・`/drag` は、何も送らずに `400` になります（「[画面の外の座標](http-api.md#エンドポイント)」）。縦向きの (500, 100) は iPhone 17 Pro では画面の外ですが、横向き（874×402）では中です。
- `/health` の `screen.width` / `screen.height` はこの向きでの値です。`orientation` は表示の向きを `/orientation` と同じ名前（`portrait` / `portraitUpsideDown` / `landscapeLeft` / `landscapeRight`）で返します。`/orientation landscapeLeft` の後は `"orientation":"landscapeLeft"` になります（UIKit の interface orientation としては `landscapeRight` にあたります。デバイスとインターフェースで左右の名前が逆になるためです）。
- 表示の向きは、端末の向き（`XCUIDevice.orientation`）と一致するとは限りません。横向きの iPhone でもホーム画面は縦のままですし、iPhone のアプリは `portraitUpsideDown` に回転しません。そのため、端末の向きではなく、リクエストのたびに前面アプリの向きを読み直します。`/orientation` を使わずに端末を手で回した場合や、アプリを切り替えた場合にも追従します。
- `/orientation portraitUpsideDown` の後も、`/health` の `orientation` が直前の向きのままになることがあります。iPhone のアプリの多くは上下逆さに回転しないためです。表示が逆さになった場合の座標変換は実装していますが、検証していません。
- 向きの取得には非公開 API を使います（約 1 ms）。使えない場合は、スクリーンショットの向きで代用します（約 90 ms。「[表示の向き](private-api.md#表示の向き)」）。
- `/screenshot` の画素も表示の向きにそろえます。横向きなら幅 > 高さになり、`width = screen.width × scale`、`height = screen.height × scale` です。ただし iPhone 14 Pro 実機では、XCUI のスクリーンショット自体が 1178×2556 px で、393 pt × 3 = 1179 より短辺が 1 px 足りません（向きの正規化を入れる前から同じです）。XCUI のスクリーンショットは画素が常に縦向きで、回転は向きのメタデータとしてだけ付いているので、縦向き以外では描き直します。そのぶん時間が増えます（p50 で、シミュレータは png +50 ms・jpeg +7 ms、実機は png +30 ms・jpeg はほぼ変わらず）。
- 共有シートの中の要素は、スナップショットではシートからの相対座標で返るので、要素の frame はシートの位置を足して画面の座標にそろえます（「[共有シートの中の要素](elements.md#共有シートの中の要素)」）。
- `maxSize` / `scale` で縮小した画像では、画素 = ポイント × `X-Relay-Image-Scale` です（下の「スクリーンショットの縮小」）。タップなどの座標は、縮小してもポイントのままです。
- タッチ: `xcui` 経路では、XCTest が SpringBoard 基準の座標を表示の向きで解釈します。`private` 経路の合成イベントは `XCSynthesizedEventRecord` の向きの指定では座標が変換されない（縦向きの画面座標として扱われる）ため、ランナーが表示の向きの座標を縦向きの画面座標に変換し、`portrait` として送ります。どちらの経路でも同じ座標が同じ位置に当たります。

`/pinch` のprivate経路もこの座標系を使います。2本の指は表示の水平軸に並び、4端点を確認してから、対象表示の縦向き座標へそれぞれ変換します。自動半径の余白と端付近の制約は[ピンチ](http-api.md#ピンチpinch)を参照してください。

## 画面が落ち着くまで待つ

`relay wait --stable` は、画面の描画が一定時間変わらなくなるまで待ちます。画面遷移やアニメーションの後に使います。

```sh
relay wait --stable --for 0.5 --timeout 10 --require
relay run --step 'tap --id next' --step 'wait --stable --require' --step 'screenshot -o next.png'
```

| オプション | 範囲・既定値 |
| --- | --- |
| `--for <秒>` | 0.1〜5 秒、既定 0.5 秒の静止区間を待ちます。 |
| `--timeout <秒>` | 0〜10 秒、既定 10 秒で待機を打ち切ります。0 は 1 回だけ取得して `stable:false` です。 |
| `--require` | 時間切れを `screen_not_stable`、終了コード 6 にします。省略時は終了コード 0 です。 |
| `--bundle-id <id>` | 指定アプリが前面であることを毎回確認し、違えば終了コード 6 です。前面のアプリを判定できない場合も、確認できなかったという内容のエラーで終了コード 6 にします。`host` も使えます。 |

応答は `{"ok":true,"stable":true,"waitedMs":650}` の形です。時間切れでは `stable:false`、`--require` の失敗でも `stable` と `waitedMs` を残します。
`waitedMs` は画像取得を含む、ランナー内で待った時間です。待機中は他の操作が busy になります。

長辺 256 px の画像を約 0.1 秒の休止を挟んで取得し、静止区間の最初の画像と比較します。各画素の各チャンネルで 8/255 以下の差を許します。
画像は端末のメモリ内だけで比較し、保存・転送しません。
ツリーに出ない描画も検出しますが、小さい変化や取得の間だけに起きる変化は見逃す場合があります。

スピナー・動画・カーソルの点滅・時計など、画面内の動くものも判定に含みます。
これは静かな区間の観測で、将来の読み込み完了を保証しません。表示される内容が分かるときは `find --timeout` を使います。

開始済みの XCTest の画像取得は中断しないので、応答が `--timeout` を超える場合があります。
CLI は表示の取得と最後の画像取得に備えて 180 秒、さらに通信に 30 秒を足して待ちます。
`/wait` を持たない古いランナー（404）の場合や、応答に有効な `stable`・`waitedMs` がない場合は `runner_bad_response`、終了コード 8 です。`relay start --rebuild` で更新してください。

`relay tap --settle`・`relay press --settle` も同じ静止の判定と縮小画像を使い（既定 0.5 秒、打ち切り 3 秒）、タッチ直前の画像との差分を `settle` に返します。応答の項目と限界は「[画面の変化と静止を待つ（settle）](http-api.md#画面の変化と静止を待つsettle)」を参照してください。

### ホストアプリでの確認結果

次の表は、静止区間を 0.5 秒にしたときの `waitedMs` です。時間にはランナー内の画像取得を含み、通信と CLI の起動は含みません。`relay run` の行だけは静止区間を 0.2 秒にしています。
タイムアウトは通常 3 秒です。静止画面のシミュレータと `relay run` は 10 秒、`--require` のスピナーは 1 秒にしています。

| 場面 | 結果 | シミュレータ | 実機 |
| --- | --- | --- | --- |
| 最初から静止、3 回 | `stable:true`、終了コード 0 です。 | 653 / 668 / 707 ms | 708 / 710 / 712 ms |
| 描画だけの 1.8 秒の移動 | 移動が止まった後に `stable:true` です。 | 2323 ms | 2374 ms |
| 1.5 秒後の内容表示 | `stable:true` になり、`Loaded` の表示も確認できました。 | 2208 ms | 2189 ms |
| 連続スピナー | `stable:false`、終了コード 0 です。 | 3042 ms | 3002 ms |
| 連続スピナー、`--require` | `stable:false`、`screen_not_stable`、終了コード 6 です。 | 1063 ms | 1001 ms |
| push 後 | `stable:true`、終了コード 0 です。 | 1028 ms | 1180 ms |
| モーダル表示後 | `stable:true`、終了コード 0 です。 | 1065 ms | 1189 ms |
| `relay run` の wait と find | `wait --stable --for 0.2 --require` と次の `find --require` が成功しました。 | wait 471 ms | wait 309 ms |

遅延表示の画面は、待機中にスピナーが回る作りです。描画が変わらないまま後から内容が出る画面の完了を保証するものではありません。

確かめた環境: Xcode 27.2、iPhone 18 Pro シミュレータ iOS 27.2、iPhone 14 Pro 実機 iOS 26.7.3。実機の確認日は 2026-11-16 です。

## スクリーンショット

実機では、DRM 付きの映像がスクリーンショットに黒く写ることがあり、映像の中身は確かめられません（利用者からの報告で、relay では確かめていません）。

### スクリーンショットの縮小

`GET /screenshot` は、フル解像度（iPhone 17 Pro の縦向きで 1206×2622 px）のほかに、端末側で縮小した画像を返せます。エージェントに画像を渡すとき（転送量と画像のトークン）を減らすためのものです。

| クエリ | CLI | 内容 |
| --- | --- | --- |
| `maxSize=<px>` | `--max-size <px>` | 長辺をこの画素数以下にします（16 以上の整数） |
| `scale=<px/pt>` | `--scale <px/pt>` | 1 ポイントあたりの画素数をこの値以下にします（0.1–10。`/health` の `screen.scale` と同じ単位）。`scale=1` なら画像の画素とタップのポイントが一致します |

- 両方を指定すると、小さくなる方に合わせます（`--scale 1 --max-size 1024` なら、iPhone は 402×874、長辺が 1024 pt を超える iPad では 1024 px）。縦横比は保ち、拡大はしません（元の大きさ以上の指定や、端末の scale 以上の `scale` では縮小しません）。範囲外・数値以外は `400` です。
- 縮小は、表示の向きへの正規化と同じ 1 回の描画で行います（向きのメタデータつきの画像を、縮小後の大きさのキャンバスに描きます）。正規化の後に縮小すると、フル解像度で描き直してからもう一度描くことになり、縮小を先にしても向きを直す描画は別に要るので、1 回にまとめるのがいちばん速く、エンコーダーには小さな画像だけが渡ります。横向きでは正規化のための描き直しがもともと要るので、縮小した方がエンコードが軽いぶん速くなります。縦向きのフル解像度の png は XCUI の PNG をそのまま返す（描き直さない）ので、縦向きで縮小すると画像の展開と描画のぶん少し遅くなります（下の表）。
- 応答には、画像と座標の対応を示すヘッダーを付けます（縮小しないときも付きます）。

| ヘッダー | 内容 |
| --- | --- |
| `X-Relay-Image-Width` / `X-Relay-Image-Height` | 返した画像の画素数 |
| `X-Relay-Screen-Width` / `X-Relay-Screen-Height` | 表示の向きでの画面の大きさ（ポイント）。`/health` の `screen.width` / `height` と同じ値 |
| `X-Relay-Image-Scale` | 1 ポイントあたりの画素数（画像の幅 ÷ 画面の幅。小数点以下 3 桁）。フル解像度なら `/health` の `screen.scale`（実機では 1 px の差で 2.997 などになることがあります） |
| `X-Relay-Display` | 撮った表示の ID（`/health` の `display`）。表示が複数ある端末でだけ付きます（下の「[表示が複数ある端末](#表示が複数ある端末iphone-duo)」） |

- 画像上の位置 (px) をタップの座標にするには `X-Relay-Image-Scale` で割ります（`maxSize=1024` の縦向きなら 471×1024 px、402×874 pt、`1.172`。画像の (120, 375) は (102, 320) pt）。`/tap` などの座標は、縮小した画像でも常にポイントです。
- `relay screenshot --max-size` / `--scale` は、保存先のパスを stdout に 1 行出すのは変えずに（`-o -` なら画像だけを stdout に出します）、stderr に `relay: image 471x1024 px, screen 402x874 pt, 1.172 px/pt (tap in points: px / 1.172)` と出します。どちらも付けないときは、これまでどおりパスだけです。
- 既定（どちらも付けない）は、これまでどおりフル解像度です。画素 = ポイント × `screen.scale` という関係や、細部を確かめたい人やスクリプトの使い方を変えないためです。エージェントスキルでは `--scale 1` を勧め、細部が要るときだけフル解像度を使うように案内しています。

計測（iPhone 17 Pro シミュレータ、iOS 27.0。`curl` で 10 回の p50。縦は設定アプリのトップ、横は RelayRunnerHost の landscapeLeft）:

| リクエスト | 縦: 画像 | 縦: 時間 | 縦: 大きさ | 横: 時間 | 横: 大きさ |
| --- | --- | ---: | ---: | ---: | ---: |
| png（既定） | 1206×2622 | 68 ms | 289 KB | 94 ms | 81 KB |
| jpeg（q=0.7） | 1206×2622 | 82 ms | 207 KB | 83 ms | 104 KB |
| png `maxSize=1024` | 471×1024 | 88 ms | 85 KB | 83 ms | 24 KB |
| jpeg `maxSize=1024` | 471×1024 | 87 ms | 55 KB | 81 ms | 24 KB |
| png `scale=1` | 402×874 | 87 ms | 69 KB | 82 ms | 19 KB |
| jpeg `scale=1` | 402×874 | 86 ms | 43 KB | 83 ms | 19 KB |

画像のトークン（画素数に比例）は、`scale=1` でフル解像度の 9 分の 1 です。RelayRunnerHost の `maxSize=1024` の画像で、入力欄の位置を 1.172 で割った座標をタップすると、その欄にフォーカスが移ることを確かめました（縦向きの Password 欄 (236, 229) px → (201, 195) pt、横向きの Second field 欄 (512, 102) px → (437, 87) pt）。

## iPad のウィンドウ表示

iPadOS 26 以上の「ウィンドウ表示のアプリ」や Stage Manager、Slide Over では、アプリは画面の一部に表示されます。座標（`/tap`・`/press`・`/swipe`・`/drag` の `x`・`y`、スクリーンショット、`screen`）はウィンドウが何であっても画面全体の座標のままで、要素の frame も画面の座標に変換して返します。

- **アプリのスナップショットは画面の座標を返しません**: window は常に `(0, 0)` から始まり、要素はその中の座標です。XCUI の値をそのまま使うと、要素指定の `/tap` は `ok: true` のまま別の場所に送られます。
- **ウィンドウの位置**: SpringBoard の要素ツリーで、ウィンドウごとにある `card:<バンドル ID>:sceneID:<シーン>` の要素の frame を読みます（`SBSwitcherWindow:` で始まる先頭の window だけをスナップショットし、そこになければ SpringBoard 全体を読みます）。この frame は横向きでも縦向きの座標で返るので、表示の向きに変換します。識別子は非公開です（「[ウィンドウの位置](private-api.md#ウィンドウの位置)」）。
- **倍率**: `画面の座標 = ウィンドウの原点 + (要素の座標 × ウィンドウの大きさ ÷ アプリの大きさ)` です。リサイズできるアプリでは倍率は 1 です。`UIRequiresFullScreen` のアプリはリサイズできず、シーンは画面の大きさのまま、SpringBoard が縮小して表示します（1133×744 のシーンを 957×629 で表示すると 0.845 倍）。
- **変換するもの**: `/find`・`/source`（`format=text` を除く）の frame と、要素指定の `/tap`・`/press` の `frame`・`point`、要素で指定した端がある `/drag` の `from`・`to`（`/adjust` は、XCUI の要素を探すときにこの画面の座標を使います）。経路（`private`・`xcui`）によらず同じ座標を送ります。変換したときは、応答に `window`（`{"x","y","width","height","scale"}`）が付きます。全画面のアプリの応答は変わりません。`/health` には足していません（速さを変えないためです。位置は `relay find --type window` でわかります）。
- **タップ位置**: frame と「画面の中に見えているウィンドウ」の重なりの中心です。ウィンドウの外にスクロールした要素や、画面の外にあるウィンドウ（Stage Manager の脇のサムネイルなど）の要素は `offscreen`（`element_not_hittable`）になります。
- **キーボード**: リサイズできるアプリのキーボードはウィンドウの外にはみ出して画面いっぱいに出るので、別の window として扱い、ウィンドウの原点や倍率は掛けません。横向きでは frame が縦向きの座標で返るので変換します（全画面のアプリでも同じです）。`UIRequiresFullScreen` のアプリのキーボードはウィンドウの中に縮小して出ます。

ほかのウィンドウに隠れた要素の frame は、見えているものと同じように返り、タップは手前のウィンドウに当たります。`card` の順序で手前はわかりますが、重なりの判定はしていません。

`UIRequiresFullScreen` のアプリをリサイズすると、シーンが縦のまま SpringBoard 側が横になり、大きさの形が合わず `422` になることがありました。このときはシミュレータの画面の一部が黒くなりました。

上下逆さ（`portraitUpsideDown`）では、キーボードのキーの frame が縦向きの座標のままで、アプリの window と見分けられないので変換しません。キーを要素で指定すると外れるため、文字入力は `/type` を使ってください。

外部ディスプレイの Stage Manager は確かめていません。

位置が決まらないときは、黙って外れないようにします。

| 状況 | 要素指定の `/tap`・`/press` | `/find`・`/source` |
| --- | --- | --- |
| SpringBoard のツリーを読めない、位置を示す要素がない（ウィンドウが画面より小さいとき）、大きさの形が合わない | 何も送らずに `422`、`window_position_unknown`（`timeout` の間は待ちます） | frame はウィンドウの中の座標のまま。`window: null` と `warning` が付き、`format=compact` は先頭に `warning …` の行が付きます |
| 同じアプリのウィンドウが 2 つ以上開いている | 同上。ツリーからは要素がどのウィンドウのものかわかりません。ウィンドウを 1 つにするか、スクリーンショットから座標で指定します | 同上 |

座標を直接指定するタッチは、この判定を通らず、そのまま送ります。

- **対象の端末とモード**: 補正は `UIDevice.model` が iPad の端末だけで働きます。iPhone は判定の 1 行だけです。「全画面のアプリ」モードでは、アクティブなアプリに SpringBoard が入らないので、アプリが画面いっぱいなら SpringBoard を調べません。「ウィンドウ表示」のモードでは、大きさが画面と同じでも縮小表示のことがあるので毎回調べます。

実機と、報告のあった iOS 26.4 では確かめていません。RelayRunnerHost（`UIRequiresFullScreen`）と、ビルド設定だけ変えてリサイズできるようにした同じアプリで、次のとおり確かめました。どれも `private`・`xcui` の両方です。

| 状況 | 修正前 | 修正後 |
| --- | --- | --- |
| リサイズできるアプリ。window (0, 0, 533×756)、画面上は (100, 207) | `point` (266.5, 97)、`ok: true` で当たらない（座標で (366.5, 304) を指定すると当たる） | 同じ形の (20, 134, 631×727.5) で `point` (335.5, 231) に当たる |
| `UIRequiresFullScreen`。シーン 1133×744、画面上は (28, 283, 689×452)、0.608 倍 | `point` (380, 119)、当たらない | `point` (372.5, 355.3) に当たる |
| 4 つの向きでのリサイズ後（(296, 72, 542×486) など）と、Left・Right・Top・Quarters・Slide Over | – | 当たる |
| キーボードのキーを要素で指定（縦・横のウィンドウと全画面） | 横向きの全画面でも外れる | 当たる |
| 同じアプリの 2 つのウィンドウ（Safari） | – | `422`、終了コード 6 |

速さ（9〜11 回の p50。設定アプリで。iPhone の `/tap` は RelayRunnerHost）:

| 端末とモード | `/find`（修正前 → 修正後） | 要素指定の `/tap` | `/health` |
| --- | ---: | ---: | ---: |
| iPad、ウィンドウ表示のモード（全画面表示のアプリ） | 79 → 96 ms | 400 → 413 ms | 2.7 → 2.7 ms |
| iPad、全画面のアプリのモード | 80 → 86 ms | 404 → 404 ms | 2.5 → 2.5 ms |
| iPhone 17 Pro（iOS 26.2） | 49 → 45 ms | 353 → 350 ms | 3.1 → 2.7 ms |

確かめた環境: Xcode 27.2、iPad mini (A17 Pro) シミュレータ（iOS 26.5）。

## 表示が複数ある端末（iPhone Duo）

iPhone Duo には表示が 2 つあります。外側（cover。`XCUIScreen.main`）と内側（inner）で、点くのは使っている方だけです。ランナーは、前面アプリが載っている表示（以下「アプリの表示」）に合わせて動きます。そのための非公開 API は「[非公開 API の一覧](private-api.md)」にまとめています。

実機の Duo は確かめていません。

- **要件**: Xcode 27.1 以上と、iOS 27.1 以上の iPhone Duo（シミュレータ）。
- Xcode 27.2 が既定でなければ、`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer relay start --device "iPhone Duo"` のように、Xcode 27.2 の Developer ディレクトリを `DEVELOPER_DIR` で指定します（パスは Xcode を置いた場所に合わせます）。
- **表示**: `/health` の `displays` に一覧（ID、縦向きのポイント、scale、`main`）を、`display` にアプリの表示の ID を返します。iPhone Duo のシミュレータでは、外側が ID 1（466×678 pt、main）、内側が ID 3（669×951 pt）です。ID は `xcrun devicectl device info displays --device <udid>` の `displayId` と同じです。内側はふつう横向きで使うので、内側にいるときの `screen` は 951×669、`orientation` は `landscapeRight` になります。表示が 1 つの端末でも、`displays` は 1 件、`display` はその ID です。一覧は端末に組み込まれた表示だけで、ワイヤレス（AirPlay）の表示は含めません（iPhone 14 Pro 実機の `XCUIScreen.screens` には `wireless, airplay` の表示も並んでいました。非公開の `-[XCUIScreen traits]` で見分けます）。
- **合わせるもの**: `/health` の `screen`、`/screenshot`（アプリの表示を撮ります。以前は内側を開いていても外側を撮り、真っ黒な画像が返りました）、画面の外の座標の判定、タッチ（`/tap`・`/press`・`/swipe`・privateの`/pinch`、要素指定を含む）、`/button home`、要素の frame（`/source`・`/find`・要素指定のタップ）。
- **判定**: アプリの window のスナップショットが持つ表示の ID（非公開の `-[XCElementSnapshot displayID]`）で決めます。SpringBoard は両方の表示に window を持つので、SpringBoard が前面のとき（ホーム画面）は、点いている表示で決めます（暗い表示のスクリーンショットは真っ黒です）。どちらでも決まらない場合（両方とも暗いなど）は、タッチとスクリーンショットを何も送らずに `422`（`cannot tell which display … is on`）にし、`/health` は `display` を `null`、`screen` を外側の大きさにします。ランナー自身のシーンの画面（`UIWindowScene.screen`）は、折りたたみを変えても追従しなかったので使いません。
- **タッチ**: `private` 経路は、合成イベントに表示の ID を付け（非公開の `-[XCSynthesizedEventRecord initWithName:displayID:interfaceOrientation:]`）、座標をその表示の縦向きのポイントに変換して送ります。外側にも ID を付けます。ID を付けないイベントは、内側には届かず、いったん開いてから閉じた後は外側にも届きませんでした。`xcui` 経路は、外側では従来どおり SpringBoard を基準にし、内側では前面アプリの最初の window を基準に、その原点からの差で送ります（SpringBoard やアプリの要素を基準にした座標は、成功を返して何も起きませんでした。内側では、アプリが回転して (282, 0) から始まる window になることがあります）。内側で SpringBoard が前面のときと、回転しないアプリ（縦向きの window のまま回転して表示されるもの）が前面のときは、`xcui` の座標タッチを何も送らずに `422` にします（`use mode private`）。
- 表示を指定できない Xcode では、`private` 経路を使わずに `xcui` に落ちます（`mode: private` の指定は 400）。pinchの座標・半径指定の制約は[ピンチ](http-api.md#ピンチpinch)にあります。
- 内側の回転しないアプリは、window が縦向きかどうかで判定します。その状態でのタッチは確かめていません。
- 内側で RelayRunnerHost が回転表示になったときは、window が横向きの形で (282, 0) から始まっていて、この判定には当たりませんでした。window の原点からの差で送った `xcui` の座標タップ・要素タップが入力欄に届きました。
- **要素の frame**: SpringBoard のツリーからは、ほかの表示の window を除きます。回転するアプリ（設定など）の frame は表示の向きで返りますが、SpringBoard と回転しないアプリは、縦向きの window とその表示の縦向きの座標で返るので、表示の向きに変換します。
- どの要素の frame も `/tap` と `/screenshot` と同じ座標になります。
- `/source?format=text`（XCUI の `debugDescription`）は表示の向きへの変換も、ほかの表示の window の除外もしません。
- **ホーム**: iPhone Duo のシミュレータでは、`XCUIDevice.press(.home)` がどちらの表示でも成功を返して何も起きないので、実機と同じくホームインジケーターのスワイプで代用します。
- **表示を指定するオプションはありません**: 点くのは 1 つだけで、暗い表示への操作やスクリーンショットには意味がないためです。アプリの表示は、`/health` の `display` とスクリーンショットの `X-Relay-Display` で確かめられます。
- **折りたたみの切り替え**: `relay hinge open`（180°）、`close`（0°）、`half`（90°）、または `relay hinge 120` で設定します。引数なしで現在の角度を読みます。HTTP の応答と待機時間は「[ヒンジ](http-api.md#ヒンジhinge)」にあります。
- 設定後は機械角度が指定値の ±0.5° 以内になるまで待ち、少なくとも 2 秒待って表示 ID が 1 秒安定したことも確かめます。0° では外側、180° では内側への切り替えを確認してから応答します。表示を確かめられなければ `hinge_failed` です。
- 中間の角度でどちらが点くかは、直前の姿勢にも依存します。閉じた状態から徐々に開く場合と、開いた状態から閉じる場合で境界が異なるため、角度だけで表示を決めず応答の `display` を使ってください。
- DeviceHub の姿勢コントロールでも Closed・Book・Open に切り替えられます。Xcode 27.2、iOS 27.2 の Duo シミュレータでは、DeviceHub で Closed→Open にすると再起動してランナーが止まることがありました。その場合は `relay start` し直してください。同じ環境の `relay hinge` による開閉では再起動しませんでした。
- 表示の一覧の大きさは姿勢で変わらず、向きはリクエストごとに読み直します。`devicectl device info displays` の `active` は、再起動直後に古いままのことがあるため、点いた表示はスクリーンショットでも確かめられます。
- **姿勢と向き**: `relay orientation` は Duo シミュレータの端末姿勢を変更します。`portrait` / `landscapeLeft` / `landscapeRight` / `portraitUpsideDown` は、それぞれイベント値 `portrait` / `landscape-left` / `landscape-right` / `pud` に対応します。
- 全端末で応答に `requested`（指定した端末姿勢）・`orientation`（変更後の画面方向）・`screenChanged`（画面方向が変わったか）を返します。方向の変化を最大 3 秒待ち、方向と表示サイズが 1 秒変わらないことも確かめます（待機は合計最大 4 秒）。アプリが対応していない向きや現在と同じ向きでは `false` でも成功になります。`/health` の画面方向と大きさも実際の表示を返します。
- 内側は元々横長なので、端末姿勢と画面方向が 90° ずれます。ホストアプリでは端末 `portrait` → 画面 `landscapeRight`、`landscapeLeft` → `portrait`、`portraitUpsideDown` → `landscapeLeft` でした。端末 `landscapeRight` は画面の上下逆さまに相当し、ホストアプリの画面は変わりません。
- 方式の出典は [hinge](https://github.com/artemnovichkov/hinge) と [AXe](https://github.com/cameroncooke/AXe) です。ランナー内から同じ HID イベントを送り、角度は CoreMotion で確認します。非公開 API の一覧は「[ヒンジと Duo の向き](private-api.md#ヒンジと-duo-の向き)」にあります。
- `XCUIDevice.orientation` と `xcrun devicectl device orientation set` / `rotate` では、Duo の画面は回転しませんでした。イベント送信直後の `devicectl device orientation get` は 1 つ前の値を返すことがありました。結果の確認には relay の応答を使ってください。
- どの姿勢でも点く表示は 1 つで、両方が同時に点くことはありませんでした。

折りたたみを何度か切り替えた後、ホーム画面の一部のアイコンで、SpringBoard の frame が画面上の位置と合わないことがありました。要素指定のタップは成功を返して何も起きなかったので、スクリーンショットで位置を確かめてください。

| 表示 | アイコン | 画面上の位置 | SpringBoard の frame の位置 |
| --- | --- | --- | --- |
| 外側 | Watch | (145, 85) | (52, 331) |
| 内側 | Settings | (763, 385) | (516, 287) |

Xcode 27.2、iOS 27.2 の Duo シミュレータで、`XCUIDevice.orientation` による向きの指定を使って確かめた結果です。Duo の回転には、上の HID イベントを送る `relay orientation` を使ってください。

| 姿勢 | 点く表示 | `/health`（XCUI の 4 つの向き指定とも） | スクリーンショット | タップ（private / xcui の座標・要素） | 画面外 | ホーム |
| --- | --- | --- | --- | --- | --- | --- |
| Closed | 外側（ID 1） | `display` 1、466×678、portrait | 外側の画像 | 設定・RelayRunnerHost・ホーム画面のすべてで届いた（ホーム画面の private の座標タップが 1 回だけ届かなかった） | 400 | 効いた |
| Open | 内側（ID 3） | `display` 3、951×669、landscapeRight | 内側の画像 | 設定・RelayRunnerHost（回転表示）で届いた。ホーム画面は private と要素で届き、xcui は 422 | 400 | 効いた |
| Book | 内側（ID 3） | Open と同じ | 内側の画像 | Open と同じ。設定アプリは配置が変わる（Accessibility の行の中心が (160, 332) から (227, 314) に）が、frame どおりに届いた | 400 | 効いた |

- **速さ**: 表示が 1 つの端末では、表示の一覧を最初に 1 回読むだけで、速さは変わりません（iPhone 17 Pro シミュレータの p50 で `/health` 8 → 9 ms、`/screenshot` 76 → 70 ms、`/tap` 295 → 290 ms）。iPhone Duo では、コマンドごとにアプリの表示を調べるぶん遅くなります（`relay health` で、設定アプリが前面なら約 0.15 秒、ホーム画面では約 0.4–0.5 秒）。要素を指定するコマンドは、要素を探すスナップショットで表示もわかるので、余分な調べはありません。

確かめた環境: Xcode 27.2、iPhone Duo シミュレータ（iOS 27.2）。
