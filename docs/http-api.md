# HTTP API

ランナーが端末上で提供する HTTP API の仕様です（エンドポイント、認証、同時リクエスト、前面アプリ、文字入力）。全体の入口は [README](../README.ja.md) です。

## エンドポイント

ベース URL は `http://<host>:8100`（以下の例はシミュレータ）。座標は「[座標系と画面の向き](screen.md#座標系と画面の向き)」で説明する、表示の向きでのポイント単位です。POST のボディは JSON です。すべてのリクエストに `Authorization: Bearer <token>` が必要です。

| メソッド / パス | ボディ / クエリ | 説明 |
| --- | --- | --- |
| `GET /ping` | – | 生存確認。busy ゲートもメインスレッドも通らずに即答します（`{"ok":true,"busy":<bool>,"busyForMs":<ms or null>,"runner":{…}}`）。詳しくは「生存確認（/ping）」と「ランナーの版（runner）」 |
| `GET /health` | – | 端末情報、表示の向きでの画面サイズ（points / scale）、`orientation`、`touchSynthesis`、文字入力の経路 `typeSynthesis`（「文字入力と特殊キー」）、`foreground`、表示の一覧 `displays` と前面アプリの表示 `display`（下の「表示が複数ある端末」）、ランナーの版 `runner`（下の「ランナーの版（runner）」） |
| `GET /foreground` | – | 前面アプリの `bundleId` と `pid`、取得経路 `source`（`private` / `fallback`）。詳しくは「前面アプリ」 |
| `GET /screenshot` | `?format=png\|jpeg&quality=0.05–1.0&maxSize=<px>&scale=<px/pt>`（既定は png、jpeg の既定 quality は 0.7。範囲外・数値以外の quality と、png への quality の指定は 400。`maxSize`・`scale` は省略時は縮小なし） | 画面全体のスクリーンショット（表示の向きに正規化済み）。`maxSize`・`scale` で端末側で縮小します。画像と座標の関係を `X-Relay-*` ヘッダーで返します。詳しくは「[スクリーンショットの縮小](screen.md#スクリーンショットの縮小)」 |
| `GET /source` | `?format=json\|text\|compact&filter=interactive&maxDepth=<n>&bundleId=`（既定は json、bundleId の既定は前面アプリ） | XCUI の要素ツリー。json は要素ごとの属性と frame、text は `debugDescription`、compact は 1 行 1 要素。`filter=interactive` で操作できる要素だけに絞ります。詳しくは「[要素ツリー（/source）](elements.md#要素ツリーsource)」 |
| `POST /tap` | `{"x":200,"y":120}`、または `{"element":{"identifier":"relay.input"}}`（`"taps":2` でダブルタップ。省略は 1。`"settle":{"for":0.5,"timeout":3}` で変化と静止の確認） | タップ。`element` で要素を指定すると、その frame の中心をタップします（「[要素セレクタ](elements.md#要素セレクタ)」）。座標が画面の外なら `400`（下の「画面の外の座標」）。`taps` は下の「ダブルタップ（taps）」、`settle` は「[画面の変化と静止を待つ（settle）](#画面の変化と静止を待つsettle)」 |
| `POST /pinch` | `{"x":201,"y":500,"scale":2,"radius":50,"duration":0.6}` または `{"element":{…},"scale":0.5}` | 2本指のピンチ。値・mode・応答は「[ピンチ](#ピンチpinch)」 |
| `POST /press` | `{"x":200,"y":120,"duration":1.0}`、または `{"element":{…},"duration":1.0}`（`"settle":{"for":0.5,"timeout":3}` も可） | 長押し。`taps` は受け付けません（`400`）。`settle` は「[画面の変化と静止を待つ（settle）](#画面の変化と静止を待つsettle)」 |
| `POST /find` | `{"element":{"type":"button"},"limit":20,"bundleId":"…","timeout":0,"gone":false}`（`limit`・`bundleId`・`timeout`・`gone` は省略可） | セレクタに一致する要素の一覧（type / identifier / label / value / frame / enabled / onscreen）。ツリー全体を読まずに要素を探せます（「[要素セレクタ](elements.md#要素セレクタ)」）。`element` に `"onscreen": true` / `"hittable": true` を付けると、画面の中の要素 / 押すと当たる要素だけを返します（「[画面の中・押せる要素だけに絞る](elements.md#画面の中押せる要素だけに絞るonscreen--hittable)」。`/tap`・`/press`・`/adjust` のセレクタも同じ）。`labelMatch` / `valueMatch` で label / value を正規表現で探せます（「[正規表現で探す](elements.md#正規表現で探すlabelmatch--valuematch)」）。`gone: true` で、一致する要素がなくなるのを待ちます（「[消えるのを待つ（gone）](elements.md#消えるのを待つgone)」） |
| `POST /wait` | `{"stable":true,"for":0.5,"timeout":10,"bundleId":"…"}`（`stable` 以外は省略可） | 画面の描画が変わらなくなるまで待ち、`stable` と `waitedMs` を返します。時間切れも HTTP 200 です。値・制約は「[画面が落ち着くまで待つ](screen.md#画面が落ち着くまで待つ)」。未知のキーや不正な値は 400、前面アプリが `bundleId` と違えば 422 です。 |
| `POST /drag` | `{"from":{"element":{"identifier":"card"}},"to":{"x":180,"y":220}}` | 長押し、移動、静止、指を離す。[両端の指定と時間](#ドラッグdrag) |
| `POST /swipe` | `{"from":{"x":200,"y":700},"to":{"x":200,"y":200},"duration":0.3,"hold":0.05}` | スワイプ（ドラッグ）。`from`・`to` のどちらかが画面の外なら `400` |
| `POST /adjust` | `{"element":{"identifier":"volume"},"position":0.5}`、または `{"element":{"type":"pickerWheel","index":0},"pickerValue":"June"}`（`timeout`・`bundleId` は省略可） | スライダーの位置（0〜1）か、ピッカーのホイールの値を設定し、設定した後の値を返します。詳しくは下の「スライダーとピッカー（/adjust）」 |
| `POST /type` | `{"text":"hello","keys":["return"],"bundleId":"com.apple.Preferences","clear":false}`（`keys`・`bundleId`・`clear` は省略可。`keys` か `clear: true` があれば `text` は省略・空文字でも可。`text` が文字列以外なら `keys` があっても 400） | キーボードのフォーカスがある要素への文字入力。`clear: true` なら先に入力欄を空にし（下の「入力欄を空にする（clear）」）、`text` の後に `keys` を順に送ります。対象の既定は前面アプリ |
| `POST /key` | `{"key":"return","bundleId":"…"}`（bundleId は省略可） | 特殊キー（`return` / `delete` / `space`）を 1 つ送ります。それ以外のキー名は 400。詳しくは「文字入力と特殊キー」 |
| `POST /button` | `{"name":"home"}`（tvOS では `"count":3`、`"duration":1.0` も可） | iOS のハードウェアボタン、または tvOS のリモコン。`home` は実機では画面下端からのスワイプで代用します（「[ホームと音量ボタン](device.md#ホームと音量ボタン)」を参照）。`count`・`duration` は下の「tvOS シミュレータ」 |
| `POST /focus` | `{"element":{"identifier":"relay.item.20"},"select":true,"direction":"right"}` | tvOS: リモコンの方向ボタンで、要素までフォーカスを動かします。詳しくは「[フォーカスの移動（/focus）](#フォーカスの移動focus)」 |
| `GET /hinge` | – | Duo シミュレータの `angle`、`mechanicalAngle`、`display` を読む |
| `POST /hinge` | `{"angle":90}` | 0〜180°の機械角度を確認し、表示が落ち着くまで待つ。応答は下の「ヒンジ」 |
| `POST /orientation` | `{"orientation":"portrait\|portraitUpsideDown\|landscapeLeft\|landscapeRight"}` | iOS 端末の姿勢を設定し、 `ok`・`requested`・`orientation`・`screenChanged` を返す。画面方向の変化を最大 3 秒、その後の安定を最大 1 秒待つ（下の「向き」） |
| `POST /launch` | `{"bundleId":"com.apple.Preferences"}` | アプリの起動・前面化（`activate()`）で、入っていないアプリの扱いは「[アプリの指定と起動](cli.md#アプリの指定と起動)」を参照してください。 |
| `POST /open` | `{"url":"myapp://title/42","bundleId":"…"}`（`bundleId` は省略可） | URL を開きます。`bundleId` を省くと、システムが選ぶ登録済みのアプリで開きます。詳しくは下の「URL を開く（/open）」 |
| `POST /terminate` | `{"bundleId":"com.apple.Preferences"}` | アプリの終了。終了するまで `/launch` と同じだけ待ちます |
| `POST /shutdown` | – | ランナーを停止（テストメソッドから抜ける） |

### アプリの起動（/launch）

`/launch` は、アプリが前面になるまで XCTest のアプリの状態の待ち時間（60 秒、戻せないランナーでは 120 秒）まで待ってから応答します。

`activate()` は、起動したアプリのプロセスがすぐに終わっても失敗しません。そこで `/launch` は、`activate()` が返った後にアプリの状態（`XCUIApplication.state`）を読み、動いていなければ `422`、`app_exited` で答えます。
止まっていたアプリを起動したときは、1 秒間、0.1 秒おきに読みます。この 1 秒は、起動の度に応答が遅くなる分です。もともと動いていたアプリを前面に出したときは、1 回だけ読みます。状態を読めなかったとき（XCUI が失敗を記録した）は、動いているとみなします。
`notRunning` と読めても、非公開 API が前面のアプリとして挙げるアプリは動いているとみなします。Apple TV の実機で、URL で起動した直後のアプリが、前面にいてプロセスもあるのに `notRunning` と読めたためです。
`/open` も、URL を開いたアプリを同じように確かめます（「[URL を開く（/open）](#url-を開くopen)」）。
iOS シミュレータで次のアプリを試した結果です。

| アプリ | 応答 | 応答までの時間 |
| --- | --- | --- |
| `application(_:didFinishLaunchingWithOptions:)` で落ちる | `app_exited` | 1.63 秒 |
| シーンの接続の直後に落ちる | `app_exited` | 1.77 秒 |
| シーンの接続の 0.5 秒後に落ちる | `app_exited` | 1.70 秒 |
| シーンの接続の 2 秒後に落ちる | `{"ok":true}`（捉えられない） | 2.74 秒 |
| 落ちない（止まっていた） | `{"ok":true}` | 2.73 秒（この確認の前は 1.75 秒） |
| 落ちない（バックグラウンドにあった） | `{"ok":true}` | 0.48 秒 |

ここまでに落ちたアプリは、`activate()` が返った時にはもう動いていませんでした。`activate()` が返るまでに約 1.7 秒かかるためです。

### tvOS シミュレータ

Apple TV シミュレータでは `GET /ping`、`/health`、`/foreground`、`/screenshot`、`/source` と、`POST /find`、`/wait`、`/focus`、`/launch`、`/open`、`/terminate`、`/shutdown` を使えます。`/open` は URL を扱うアプリが必要です。Apple TV の実機でも同じです（[Apple TV の実機](device.md#apple-tv-の実機)）。

- `POST /button` の `name` は `up`、`down`、`left`、`right`、`select`、`menu`、`playPause`、`home` です。押下が完了すると `{"ok":true}` を返します。Home の画面遷移には数秒かかることがあるため、遷移先は `GET /foreground` で確認します。
- `POST /button` の `count`（1–20）で同じボタンを続けて押し、`duration`（0.05–10 秒）で 1 回ずつその秒数押し続けます（`select` の長押しでコンテキストメニューを開くなど）。送ったときは応答に `count`・`duration` が付きます（`{"ok":true,"count":3}`）。iOS では `422 unsupported_on_platform` です。知らない古いランナーは 1 回だけ押して `{"ok":true}` を返すので、CLI は `runner_bad_response`（終了コード 8）にします。
- `POST /focus` は、目的の要素までフォーカスを動かします（下の「[フォーカスの移動（/focus）](#フォーカスの移動focus)」）。iOS では `422 unsupported_on_platform` です。
- `/find` の `element` に `"hasFocus": true` を付けると、フォーカスのある要素だけを返します（「[要素セレクタ](elements.md#要素セレクタ)」）。
- `POST /type` は、入力欄を `select` して開いたキーボードに文字を送ります。`clear: true` は XCTest の文字・キー合成が使えるときに利用できます。
- `POST /tap`、`/press`、`/swipe`、`/drag`、`/pinch`、`/adjust`、`/key`、`/orientation` と、`GET /hinge`、`POST /hinge` は `422 unsupported_on_platform` です。`/find` の `scroll`、`/type` の空でない `keys`、`/button` の `volumeUp` / `volumeDown` も同じです。
- `/find` の `hittable: true` は、タッチ位置の判定がリモコンのフォーカスを表さないため `422 hit_test_unavailable` です。`onscreen: true` で画面内を絞り、`/source` の `hasFocus` でフォーカスを確認できます。

### URL を開く（/open）

`/open` は `url` を、`bundleId` があればそのアプリで、なければシステムが選ぶアプリで開き、前面アプリを返します（`{"ok":true,"foreground":{"bundleId":…,"pid":…,"source":…}}`。`foreground` は `/foreground` と同じ形）。

- `url` は絶対 URL（スキーム付き）で、パーセントエンコードした形で送ります。空白・制御文字・URL に使えない文字を含む値と、スキームのない値は `400`、`invalid_request` です。ランナーは URL を書き換えません。
- URL を開くアプリが前面に来るまで、最大 5 秒待ってから応答します。`bundleId` があればそのアプリ、なければ送る前と違うアプリが前面に来た時点で応答します。前面のアプリ自身が開くときは前面が変わらないので、5 秒待ちます。
- アプリのアイドルは待ちません（「[URL を開く](private-api.md#url-を開く)」）。システムが受け付けたかの答えは最大 30 秒待ち、答えがなければ `422`、`open_failed` です。
- スキームを扱うアプリがない、`bundleId` のアプリで開けない場合は `422`、`open_failed` です。
- `bundleId` のアプリが入っていないときも `open_failed` ですが、`relay open` は送る前に確かめて `app_not_installed` にします（「[URL を開く（relay open）](cli.md#url-を開くrelay-open)」）。
- 前面に来るのを待った後、URL を開いたアプリ（`bundleId`。なければ前面に来たアプリと、送ったときに前面にいたアプリ。ホーム画面は除く）の状態を 1 秒間、0.1 秒おきに読みます。動いていなければ `422`、`app_exited` です。アプリは前面に来た後に URL を処理するので、もともと動いていたアプリも 1 秒見ます。そのため、成功した `/open` は 1 秒遅くなります。
- `bundleId` がなく、アプリが前面に来る前に落ちたときは、どのアプリが開いたのか分からないので確かめません。5 秒待って `{"ok":true}` を返し、`foreground` はホーム画面です。

確かめた環境: iPhone 17 シミュレータ（iOS 27.2、Xcode 27.2）、iPhone 14 Pro（iOS 26.7.1、Xcode 27.2）。

### 画面の外の座標

`/tap`・`/press` の `x`・`y` と `/swipe`・`/drag` の座標の `from`・`to` は、前面アプリの表示の向きでの画面（`/health` の `screen`）の中、つまり `0 ≤ x < screen.width` かつ `0 ≤ y < screen.height` でなければなりません（小数も可。`x = screen.width` は画面の外です）。外なら何も送らずに `400` と `{"ok":false,"code":"point_offscreen","error":"invalid field: x, y: (500, 100) is outside the screen, which is 402x874 points in portrait (0 <= x < 402, 0 <= y < 874; relay health shows the screen)"}` のように返します（`/swipe` では `from:` / `to:`）。以前は画面の外のタッチも `200` を返し、何も起きませんでした。`422`（XCUI で操作に失敗）ではなく `400` にしたのは、操作を試す前に値の範囲で判定でき、ほかの範囲外の値と同じ扱い（CLI では終了コード `7`）にするためです。画面は向きを変えると縦横が入れ替わるので、`relay orientation` の後は `/health` を読み直します。要素を指定したタップ（`element`）は、要素の frame の画面内の部分の中心に当たるので、この判定はありません（画面の外の要素は `422` の `offscreen`）。画面の大きさを SpringBoard から取れず `UIScreen` の値で代用している間（実機では 320×480 の互換モードの値になります）は、正しい座標を拒否しないよう判定を省きます。

**ダブルタップ（taps）**: `/tap` の `"taps": 2` で、同じ点を続けて 2 回タップします（地図や写真の拡大、単語の選択など）。`taps` は整数の `1` か `2` で、それ以外（`3`、`1.5`、文字列、真偽値）は `400`、`invalid_request` です。座標・要素の指定、覆われているときの `covered_by_other_app`、別のコントロールに当たるときの `element_point_covered`、`timeout` は 1 回のタップと同じです。2 回とも、要素を 1 回解決した同じ点に送ります。応答には `"taps": 2` が付きます（1 回のときは付きません）。

- `private` の経路は、1 つのイベント記録に、指の上げ下げを 2 本の経路として入れて送ります。指は 0.05 秒押して離し、最初に押してから 0.15 秒後にもう一度押します（離してから 0.1 秒後）。
- `xcui` の経路は `XCUICoordinate.doubleTap()` です。
- `UITapGestureRecognizer`（`numberOfTapsRequired = 2`）が、どちらの経路でもダブルタップとして認識しました。
- `/tap` を 2 回送る代わりにはなりません。2 回の間隔がランナーとの往復の時間で決まり、ダブルタップと認識される間隔の上限に近いためです。シミュレータでは、続けて送った 2 回の `/tap`（1 回 約 300 ms）はダブルタップと認識されましたが、間に 0.1 秒待つと 2 回の単発のタップになりました。実機（iPhone 14 Pro）では、要素を指定して続けて送った 2 回の `relay tap`（1 回 約 470 ms）は、3 回とも 2 回の単発のタップになりました。座標で続けて送るとダブルタップになりましたが、間に 0.1 秒待つと単発 2 回でした。
- 3 回以上は受け付けません。`XCUICoordinate` には `tap()` と `doubleTap()` しかなく、2 つの経路で同じ回数を送れないためです。
- `taps` を知らない古いランナーは、`taps` を無視して 1 回だけタップし、`taps` のない応答を返します。`relay tap --count 2` はこの応答を `runner_bad_response`（終了コード `8`）にします。`relay start --rebuild` で今のランナーを作り直してください。

確かめた環境: iPhone 18 Pro シミュレータ（iOS 27.2、Xcode 27.2）と iPhone 14 Pro（iOS 26.7.1、Xcode 27.2）。実機でも、要素・座標の指定、`private`・`xcui` の経路とも、`taps: 2` はダブルタップと認識されました（`private` は 434–534 ms、`xcui` は 727–813 ms）。

`/tap` `/press` `/swipe` `/drag` は `"mode": "private" | "xcui" | "auto"` を受け付けます（`auto` は省略と同じで、使えれば `private`。`relay` の `--mode` は `private` と `xcui` だけで、省略すると `auto` と同じになります）。応答の `mode` に実際に使った経路が入り、`/health` の `touchSynthesis` で端末側の既定経路がわかります。詳しくは「[タッチ合成の経路](design.md#タッチ合成の経路)」を参照してください。

### 画面の変化と静止を待つ（settle）

`/tap`・`/press` のボディに `"settle": {"for": 0.5, "timeout": 3}`（`for`・`timeout` はどちらも省略可。`for` は 0.1–5 秒・既定 0.5、`timeout` は 0–10 秒・既定 3）を付けると、タッチの直前に 1 枚画像を撮り、タッチを送ったあとに `/wait` と同じ静止の判定で待って、応答に `settle` を付けます。`settle` がオブジェクトでない場合、未知のキー、型の違い、範囲外の値は `400`、`invalid_request` です。座標・要素の指定、`taps: 2`、`scroll` と併用できます。tvOS では `/tap`・`/press` と同じく `422`、`unsupported_on_platform` です。`settle` を付けないときの本文・応答・待ち時間は変わりません。

```json
{"ok":true,"mode":"private","bundleId":"…","point":{…},
 "settle":{"changed":true,"stable":true,"waitedMs":640,"changedArea":{"x":0,"y":88,"width":402,"height":700}}}
```

| 項目 | 意味 |
| --- | --- |
| `changed` | タッチの直前の画像と、タッチのあとのどれか 1 枚でも違えば `true`（変化を見る前に画像がとれなくなれば `null`） |
| `stable` | `for` 秒のあいだ描画が変わらなかったか（`/wait` と同じ判定） |
| `waitedMs` | タッチのあと待った時間（ms） |
| `changedArea` | 違った画素を囲む範囲（表示の向きのポイント単位）。変化なし、または画面の大きさが変わったときは `null` |
| `error` | タッチのあとに画像がとれなかったときだけ入る理由 |

- タッチの場所を決めたあと、直前の画像がとれなければ何も送らずにエラー（本文に `nothing was sent` を含む）を返します。
- `changed: false` も `stable: false` も HTTP 200（`ok: true`、CLI は終了コード 0）です。送ったあとに画像がとれなくても、`ok: true` のまま `settle` に `stable: false` と `error` を入れます（エラーにすると「送っていない」と読まれて二重にタップされるため）。変化を見る前の失敗では `changed: null`・`changedArea: null`、変化を見たあとの失敗では `changed: true` とそれまでの `changedArea` を残します。
- `changedArea` は、時計やカーソルだけの変化を呼ぶ側が見分けるためのもので、ランナーは「届いた」「届かなかった」を判定しません。
- **変化した ≠ 届いた**: 時計・動画・スピナー・カーソルの点滅、前の操作のアニメーションの続きでも `changed: true` になります。出た直後のダイアログのボタンが無視される場面（「[別のアプリに覆われているとき](elements.md#別のアプリに覆われているとき)」）でも、出てくる動きの途中なら `true` になりうるので、前の操作にも `settle` を付けて落ち着いてから押します。
- **変化なし ≠ 届かなかった**: 通信のあとの表示、負荷で遅れた描画、長辺 256 px に縮めると消える小さな変化、タッチの完了を待つあいだに出て消えた強調は見逃します。
- 直前の画像をとるぶん場所を決めてから触れるまでが延びるため、動いている要素では外れやすくなります。
- `settle` を知らない古いランナーは `settle` を無視して応答に入れません。CLI はこれを `runner_bad_response`（終了コード 8）にし、`relay start --rebuild` を案内します（この場合もタッチは送られています）。

### `/health` の応答

tvOS では `orientation` は `landscapeLeft` 固定で、`screen` と `displays` は横向きの幅・高さを返します。`displays` は単一の主画面です。tvOS では `touchSynthesis` を省きます。

`/health` は、SpringBoard の frame から縦向きの画面サイズを、スクリーンショットのピクセル数から scale を求めます。xctrunner には起動画面の設定がなく、実機のランナー内の `UIScreen` が 320×480 の互換モードになるためです。

画面サイズと scale は初回だけ計測してキャッシュします。向きはリクエストのたびに読み直し、幅と高さに反映します（「[座標系と画面の向き](screen.md#座標系と画面の向き)」）。

前面アプリの取得のぶん遅くなります。計測値は「[計測したレイテンシ](design.md#計測したレイテンシ)」を参照してください。

`/health` の例（横向きの Safari が前面のとき）:

```json
{"coordinateSpace":"points","device":{"model":"iPhone","platform":"iOS","simulator":true,"systemVersion":"27.0"},
 "foreground":{"bundleId":"com.apple.mobilesafari","pid":42390,"source":"private"},"ok":true,
 "orientation":"landscapeLeft","runner":{"sourceHash":"<64 桁>","version":"0.12.0"},
 "screen":{"height":402,"scale":3,"width":874},"touchSynthesis":"private"}
```

**プラットフォーム（device.platform）**: `iOS`（iPad も）か `tvOS` です。`relay devices` の `platform` と同じ値です。片方でしか使えないコマンド（「[プラットフォームで使えるコマンド](cli.md#プラットフォームで使えるコマンド)」）を送る前に、この値で確かめられます。これより前のランナーには `platform` がないので、クライアントはないことも扱ってください（`model` が `Apple TV` なら tvOS です）。

**ランナーの版（runner）**: `/ping` と `/health` の成功時の応答には `runner` が入ります。`version` はランナーをビルドした relay のバージョン、`sourceHash` はビルドしたランナーのソースのハッシュ（SHA-256 の 16 進 64 桁）です。どちらもビルドのときに Info.plist に埋め込んだもので（docs/setup.md の「[ランナーの版](setup.md#ランナーの版ソースのハッシュ)」）、起動のしかたでは変わりません。relay を通さずにビルドしたランナーでは両方 `null` です。この版を返す前にビルドしたランナーには `runner` がないので、クライアントはないことも扱ってください。

**表示が複数ある端末**: iPhone Duo（外側と内側）では、`screen`・`/screenshot`・画面の外の判定・タッチ・要素の frame を、前面アプリが載っている表示に合わせます。`/health` には次のフィールドが加わります（既存のフィールドはそのままです）。

| フィールド | 内容 |
| --- | --- |
| `displays` | 表示の一覧。`id`（`xcrun devicectl device info displays` の `displayId`）、`width` / `height`（縦向きのポイント）、`scale`、`main`（`XCUIScreen.main` か）。表示が 1 つの端末では 1 件です。ワイヤレス（AirPlay）の表示は含めません。一覧を読めない場合はフィールドごと省きます |
| `display` | 前面アプリが載っている表示の `id`。表示が 1 つなら常にその ID、表示が複数あって判定できない場合は `null`（`screen` は main の表示の大きさで、タッチとスクリーンショットは `422`） |

内側を開いて設定アプリが前面のときの例:

```json
{"coordinateSpace":"points","device":{"model":"iPhone","platform":"iOS","simulator":true,"systemVersion":"27.2"},"display":3,
 "displays":[{"height":678,"id":1,"main":true,"scale":3,"width":466},{"height":951,"id":3,"main":false,"scale":3,"width":669}],
 "foreground":{"bundleId":"com.apple.Preferences","pid":69025,"source":"private"},"ok":true,
 "orientation":"landscapeRight","screen":{"height":669,"scale":3,"width":951},"touchSynthesis":"private"}
```

判定の方法、`xcui` 経路の制約、要件は「[表示が複数ある端末（iPhone Duo）](screen.md#表示が複数ある端末iphone-duo)」を参照してください。

### ステータスコードと curl の例

| コード | 意味 |
| --- | --- |
| `200` | 成功 |
| `400` | リクエスト不正（JSON、必須フィールド、値の範囲、画面の外の座標、数値フィールドへの数値以外（真偽値を含む）、負の値・数値以外・矛盾する `Content-Length`） |
| `401` | `Authorization: Bearer <token>` がない、または一致しない（`{"ok":false,"code":"unauthorized","error":"unauthorized"}`）。リクエストヘッダーの形式の判定（`400`・`413`・`431`・`501`）の次、ほかのどの判定よりも先に行います |
| `404` / `405` | 未知のパス / メソッド違い |
| `409` | 別のコマンドを実行中（`{"ok":false,"code":"busy","error":"busy"}`）。待たずにすぐ返ります。`/ping` と `/shutdown` 以外のすべてのエンドポイント（`/health` を含む）で起こります。詳しくは「同時リクエスト」 |
| `422` | XCUI 側で操作に失敗（エラーメッセージを JSON で返し、ランナーは動き続けます。どの失敗かは `code` でわかります）。`/type`・`/key` でキーボードのフォーカスがない場合は `no element has keyboard focus in <bundleId>`。表示が複数ある端末で前面アプリの表示を判定できない場合は `cannot tell which display <bundleId> is on …`、`xcui` の座標タッチが届かない表示やアプリでは `xcui touches can't reach … use mode private`（どちらも何も送りません）。`/tap`・`/press` の `element` で触れる要素が 1 つに決まらない場合は `reason`・`count`・`candidates` 付き（「[要素セレクタ](elements.md#要素セレクタ)」） |
| `413` / `431` | ボディが 16 MB を超える / リクエストヘッダーが 64 KB を超える |
| `500` | 内部エラー（JPEG エンコード失敗など） |
| `501` | `Transfer-Encoding` ヘッダーがある（値に関わらず。ボディは `Content-Length` でのみ受け付けます） |

エラーの本文は「[エラーの形式と code](#エラーの形式と-code)」の形です。`400`・`401`・`413`・`431`・`501` は、応答した後に接続を閉じます。リクエストは、接続を開いてから（keep-alive の場合は前の応答を返してから）30 秒以内に全体が届かないと、接続を閉じます。実行中のコマンドの時間はこの 30 秒に含めません。

```sh
R=http://127.0.0.1:8100
AUTH="Authorization: Bearer $(jq -r .token ~/.relay/runner.json)"
curl -s -H "$AUTH" $R/ping
curl -s -H "$AUTH" $R/health
curl -s -H "$AUTH" -o shot.png $R/screenshot
curl -s -H "$AUTH" -o shot.jpg "$R/screenshot?format=jpeg&quality=0.5"
curl -s -H "$AUTH" -D - -o small.png "$R/screenshot?scale=1"   # 402x874 px（1 px = 1 pt）。ヘッダーに X-Relay-*
curl -s -H "$AUTH" $R/foreground
curl -s -H "$AUTH" "$R/source?maxDepth=3" | jq .tree
curl -s -H "$AUTH" "$R/source?format=text&bundleId=com.apple.Preferences" | head
curl -s -H "$AUTH" "$R/source?format=compact&filter=interactive"
curl -s -H "$AUTH" -X POST $R/launch      -H 'Content-Type: application/json' -d '{"bundleId":"com.apple.Preferences"}'
curl -s -H "$AUTH" -X POST $R/tap         -H 'Content-Type: application/json' -d '{"x":200,"y":120}'
curl -s -H "$AUTH" -X POST $R/press       -H 'Content-Type: application/json' -d '{"x":200,"y":400,"duration":1.0}'
curl -s -H "$AUTH" -X POST $R/tap         -H 'Content-Type: application/json' -d '{"element":{"label":"General","type":"button"}}'
curl -s -H "$AUTH" -X POST $R/find        -H 'Content-Type: application/json' -d '{"element":{"type":"cell"},"limit":5}'
curl -s -H "$AUTH" -X POST $R/find        -H 'Content-Type: application/json' -d '{"element":{"type":"alert"},"gone":true,"timeout":5}'
curl -s -H "$AUTH" -X POST $R/swipe       -H 'Content-Type: application/json' -d '{"from":{"x":200,"y":700},"to":{"x":200,"y":200}}'
curl -s -H "$AUTH" -X POST $R/type        -H 'Content-Type: application/json' -d '{"text":"hello"}'
curl -s -H "$AUTH" -X POST $R/type        -H 'Content-Type: application/json' -d '{"text":"example.com","keys":["return"]}'
curl -s -H "$AUTH" -X POST $R/type        -H 'Content-Type: application/json' -d '{"clear":true,"text":"new"}'
curl -s -H "$AUTH" -X POST $R/key         -H 'Content-Type: application/json' -d '{"key":"delete"}'
curl -s -H "$AUTH" -X POST $R/button      -H 'Content-Type: application/json' -d '{"name":"home"}'
curl -s -H "$AUTH" -X POST $R/orientation -H 'Content-Type: application/json' -d '{"orientation":"landscapeLeft"}'
curl -s -H "$AUTH" -X POST $R/open        -H 'Content-Type: application/json' -d '{"url":"myapp://title/42"}'
curl -s -H "$AUTH" -X POST $R/terminate   -H 'Content-Type: application/json' -d '{"bundleId":"com.apple.Preferences"}'
curl -s -H "$AUTH" -X POST $R/shutdown
```

## エラーの形式と code

成功以外の応答は、どのステータスでも次の形の JSON です。

```json
{"ok":false,"code":"no_keyboard_focus","error":"no element has keyboard focus in com.apple.Preferences"}
```

- `code` は機械向けの安定した文字列（snake_case）で、名前を変えることはありません。クライアントは英文の `error` ではなく `code` で分岐します。`error` は人向けの文で、文言は変わることがあります。
- `code` は「次に何をするか」が変わる単位です。1 つの code に複数の文言（ときには複数のステータス）が対応します。ステータスと code の対応は下の表のとおりで、ステータスは code を足す前から変えていません。
- 要素の解決の失敗には、ほかに `reason`・`count`・`candidates` が付きます（「[要素セレクタ](elements.md#要素セレクタ)」）。`reason` は code より細かい区別です。
- `code` がない応答は、code を返す前の古いランナーのものです。そのときはステータスで判断します。知らない `code` も同じく、ステータスで判断します。
- `app_not_installed`・`runner_unavailable`・`runner_timeout`・`runner_info_invalid`・`runner_bad_response`・`screenshot_save_failed`・`element_still_present`・`screen_not_stable` は `relay` が出す code で、ランナーは返しません（「[CLI](cli.md)」）。CLI は失敗のとき、ランナーの本文もこれらも、同じ形で stdout に出します。

| `code` | ステータス | 意味 | 推奨する対処 |
| --- | --- | --- | --- |
| `invalid_request` | 400 | ボディが JSON オブジェクトでない、必須フィールドがない、値の型・範囲が違う、対応外の値（キー名、ボタン名、`format` など） | `error` を読んでリクエストを直す。送り直しても同じ |
| `point_offscreen` | 400 | 座標が画面の外（「画面の外の座標」）。何も送っていない | `/health` の `screen` を読み直す（向きで縦横が入れ替わる） |
| `touch_mode_unavailable` | 400 / 422 | 指定した `mode` が使えない（400）、または選んだタッチの経路が対象の表示・アプリに届かない（422）。何も送っていない | `mode` を外す（auto）か、`error` が示す経路で送り直す |
| `http_malformed` | 400 / 501 | HTTP のリクエストそのものの不正（リクエスト行、文字コード、`Content-Length`、`Transfer-Encoding`） | クライアントを直す |
| `request_too_large` | 413 / 431 | ボディが 16 MB、リクエストヘッダーが 64 KB を超える | 小さくする |
| `unauthorized` | 401 | トークンがない・一致しない | runner.json を読み直す。古いファイルや別のランナーのものでないか確かめる |
| `busy` | 409 | 別のコマンドを実行中 | 待って再試行する（`/ping` の `busy` が `false` になってから） |
| `not_found` | 404 | 未知のパス | パスを直す。ドキュメントにあるパスなら、ランナーが古い（`relay start --rebuild`） |
| `method_not_allowed` | 405 | メソッド違い | メソッドを直す |
| `unsupported_on_platform` | 422 | プラットフォームで使えないコマンド、オプション、またはボタン | [tvOS の対応範囲](#tvos-シミュレータ)とボタン名を確認する |
| `element_not_found` | 422 | セレクタに一致する要素がない、または `index` が範囲外（`reason` は `notFound` / `indexOutOfRange`） | 待つ（`timeout`）、前面アプリを確かめる、`/find`・`/source` で実際の値を確かめる |
| `element_ambiguous` | 422 | 2 つ以上一致して `index` がない（`reason` は `ambiguous`）。待たずに返る | `candidates` を見て条件か `index` を足す。待っても直らない |
| `element_point_covered` | 422 | 押す点が別のコントロールに当たると確認できたため、何も送っていない（「[要素セレクタ](elements.md#要素セレクタ)」） | 画面で対象を確かめ、覆いを閉じるか、確認した座標を指定する |
| `hit_test_unavailable` | 422 | セレクタの `hittable` で、hit test が使えない（iPad のウィンドウ表示、表示が複数ある端末、hit test を無効にしたランナー）。要素を探さず、何も送っていない（「[画面の中・押せる要素だけに絞る](elements.md#画面の中押せる要素だけに絞るonscreen--hittable)」） | `hittable` の代わりに `onscreen` を使い、スクリーンショットで確かめる |
| `element_not_hittable` | 422 | 要素はあるが触れない: frame が空、画面の外、`enabled: false`（`reason` は `emptyFrame` / `offscreen` / `disabled`） | スクロールする、前提の操作をする、画面を観察し直す |
| `no_keyboard_focus` | 422 | `/type`・`/key` でキーボードのフォーカスがある要素がない | iOS では入力欄をタップし、tvOS では入力欄にフォーカスを移して `button select` でキーボードを開く |
| `display_unknown` | 422 | 表示が複数ある端末で、前面アプリの表示を判定できない（どの表示も暗いなど）。何も送っていない | 画面の状態を利用者に確かめる |
| `window_position_unknown` | 422 | iPad で、アプリのウィンドウが画面のどこにあるかわからない（同じアプリのウィンドウが複数あるなど）。何も送っていない。`onscreen`・`hittable` を付けた `/find` も同じ | ウィンドウを 1 つにするか、スクリーンショットから座標で指定する |
| `remote_view_position_unknown` | 422 | 要素を指定した `/tap`・`/press` で、選んだ要素が共有シート（別のプロセスが描くビュー）の中にあり、画面上の位置が決まらない（`reason: positionUnknown`）。何も送っていない（「[共有シートの中の要素](elements.md#共有シートの中の要素)」） | スクリーンショットで位置を確かめ、座標で指定する |
| `covered_by_other_app` | 422 | 要素を指定した `/tap`・`/press` と `/adjust` で、対象アプリが前面のアプリの一覧になく、先頭が SpringBoard（システムの許可ダイアログ、コントロールセンターなどに覆われている）。何も送っていない。`bundleId`・`foreground`・`alert`（SpringBoard の alert の label か `null`）が付く（「[別のアプリに覆われているとき](elements.md#別のアプリに覆われているとき)」） | スクリーンショットか `/find`（`bundleId: com.apple.springboard`、`type: alert`）で確かめ、ダイアログなどを閉じてから送り直す |
| `touch_failed` | 422 / 500 | 合成したタッチが失敗した、時間内に終わらなかった、合成を始められなかった（500） | 1 回だけ再試行する。続くならランナーのログを見る |
| `typing_failed` | 422 / 500 | `/type`・`/key` で合成した入力が失敗した、時間内に終わらなかった（422）、合成を始められなかった（500） | `/find` の `value` で入った文字を確かめ、必要なら消してから送り直す |
| `element_not_adjustable` | 422 | `/adjust` で選んだ要素が、`position` ならスライダー、`pickerValue` ならピッカーのホイール（`pickerWheel`）でない。何も変えていない。`element` が付く | `/find` で型を確かめる。ピッカーは `type: pickerWheel` で列を選ぶ |
| `adjust_failed` | 422 | `/adjust` の後、スライダーやホイールが狙いの値にない（ホイールにない値、段階のあるスライダー、6 月 31 日など）。`value`（スライダーは `position` も）に今の値が入る。要素は動いていることがある | `value` を読み、ホイールなら `error` の候補から選び直す。スライダーなら段階に合う値を送る |
| `clear_failed` | 422 | `/type` の `clear` で、入力欄が空にならなかった。何も入力していない。残りの文字数が `remaining` に入る（文字そのものは入れない） | `/find` の `value` で確かめる。短くなっていれば `clear` を送り直す。変わらなければ、アプリが文字を戻している |
| `open_failed` | 422 | `/open` で URL を開けなかった: スキームを扱うアプリが入っていない、`bundleId` のアプリで開けない、システムが時間内に答えない | URL のスキームと、扱うアプリが入っているかを確かめる。`bundleId` を指定すると、スキームにかかわらずそのアプリに渡せる |
| `app_exited` | 422 | `/launch` の後、アプリが動いていない（起動中や起動の直後に落ちた、自分で終了した）（「[アプリの起動](#アプリの起動launch)」） | クラッシュレポート（`relay crashes`）とログ（`relay logs`）で理由を確かめ、アプリを直してから起動し直す |
| `focus_unreachable` | 422 | `/focus` でフォーカスが要素に届かなかった。`reason` は `noFocus`（フォーカスのある要素がない）、`blocked`（要素に近づく方向ボタンでフォーカスが動かない、または同じ所を回る）、`maxPresses`（押す回数の上限）。`presses`・`focused`（今フォーカスがある要素か `null`）・`element`（目的の要素。`direction` で探す間に上限に達したときは `null`）が付く | `focused` と `/source` の `hasFocus` で位置を確かめる。`button` で近くまで動かすか、要素を含むボタンやセルを指定する |
| `xcui_failed` | 422 | XCUI が失敗を報告した（XCTest の issue、要素ツリーの取得の失敗など）。`error` に XCUI の文 | `error` を読み、前面アプリと画面を観察し直す |
| `internal_error` | 500 | ランナーの内部エラー（JPEG エンコードの失敗、終了処理中など） | 1 回だけ再試行する。続くならランナーのログを見る |

## フォーカスの移動（/focus）

tvOS で、セレクタが選ぶ要素までリモコンの方向ボタンでフォーカスを動かします。押すたびに要素ツリーを読み直し、今フォーカスがある要素（`hasFocus` が付いた一番深い要素）の frame から目的の要素の frame へ向かう方向を押します。iOS の `/tap` に当たる操作は、`select: true` を付けた `/focus` です。

```json
{"element":{"identifier":"relay.delta"}}
{"element":{"label":"Bravo"},"select":true}
{"element":{"identifier":"relay.item.20"},"direction":"right","select":true,"maxPresses":40}
```

| キー | 内容 |
| --- | --- |
| `element` | 要素セレクタ（「[要素セレクタ](elements.md#要素セレクタ)」）。`onscreen` と `index` は使えます。`hittable` は `400` です。1 つに決まらなければ `element_ambiguous`、見つからなければ `element_not_found`、`enabled: false` や frame が空の要素は `element_not_hittable` です |
| `select` | `true` で、フォーカスが届いた後に `select` を 1 回押します（既定 `false`） |
| `direction` | 要素がツリーにないとき（長い一覧はセルを順に読み込むため）に押す方向（`up` / `down` / `left` / `right`）。要素が現れるまでその方向を押し、フォーカスが動かなくなったら（一覧の終わり）`element_not_found`、現れる前に `maxPresses` に達したら `focus_unreachable`（`reason` は `maxPresses`、`element` は `null`）です。近づく途中で一覧が要素を手放したときも、その方向に探し直します。省くと、要素がなければすぐに（`timeout` の後に）失敗します |
| `maxPresses` | 方向ボタンを押す回数の上限（1–100、既定 30）。`direction` で探す分も数えます。`select` は数えません |
| `timeout` | 最初に要素が現れるまで待つ秒数（0–10、既定 0）。`/tap` の `timeout` と同じです。その前に、フォーカスのある要素が現れるまで `timeout` か 2 秒の長いほうを待ちます（起動直後のアプリは少し遅れてフォーカスを置くため） |
| `bundleId` | 対象アプリ。省略時は前面アプリ |

- **届いたとみなす位置**: フォーカスがある要素が、目的の要素そのもの、その子孫、またはその祖先（目的の文字を含むボタンやセル）のとき。セレクタに一致した要素どうしが親子のときは外側だけを数えるので、`{"label":"Bravo"}` はボタン「Bravo」とその中の文字の両方に一致しても、ボタンを選びます。
- **押す方向**: frame が重ならない軸を先に、両方なら縦を先に押します（tvOS の画面は棚が縦に並ぶため）。押してから最大 1 秒、フォーカスが動くのを待ちます。動かなければ別の軸を試し、どれも動かなければ `blocked` です。同じ位置に 3 回戻ったときも `blocked` です。
- **画面の外の要素**: ツリーにある要素なら、画面の外でも frame に向かって押します。フォーカスエンジンがスクロールします。
- **時間**: シミュレータでは 1 回の押下と読み直しで 0.3–0.4 秒です（tvOS 27.2 で、17 回押して 6.3 秒）。動かない方向を押すと、その 1 回で約 1 秒待ちます。

成功の応答:

```json
{"ok":true,"bundleId":"dev.devicerelay.local.RelayRunnerHost","presses":2,"select":true,
 "element":{"index":0,"type":"button","identifier":"relay.delta","label":"Delta",…},
 "focused":{"index":0,"type":"button","identifier":"relay.delta","label":"Delta",…}}
```

`presses` は押した方向ボタンの回数、`element` は目的の要素、`focused` は最後にフォーカスがあった要素です（目的の要素の子孫や祖先のこともあります）。フォーカスが届かなかったときは `422 focus_unreachable` で、`reason`・`presses`・`focused`・`element` が付きます（「[エラーの形式と code](#エラーの形式と-code)」）。

- フォーカスを受けない要素（ボタンの外の文字、無効なコントロール）は `blocked` になります。その要素を含むボタンやセルを指定してください。
- 遠回りが必要な配置（間にフォーカスを受けない領域があり、近づく方向が塞がっている）では `blocked` になることがあります。`relay button` で近くまで動かしてから送り直してください。
- フォーカスのあるセルが同じ位置・同じ identifier と label のまま中身だけが入れ替わるカルーセル（文字のない画像だけのセルなど）では、動いていても同じ位置に戻ったとみなして `blocked` になることがあります。`relay button --count` で送ってください。
- `direction` は「フォーカスがある場所からその方向を押す」だけです。別の行にある一覧の要素を探すときは、先にその一覧の要素にフォーカスを移してください。

## ドラッグ（/drag）

```json
{"from":{"element":{"identifier":"card"}},"to":{"element":{"identifier":"bin"}},"hold":1.1,"duration":1.2,"endHold":0.5,"mode":"auto","bundleId":"com.example.Board","timeout":3}
```

`POST /drag` の `from` と `to` はそれぞれ `{"x":100,"y":200}`（表示方向の画面上の pt）または `{"element":{…}}`（`/tap` と同じセレクタ）です。片方だけを要素にもできます。両方が座標なら `timeout` と `bundleId` は省きます。要素があるときは同じアプリ（既定は前面）を調べ、両端が同じスナップショットで決まるまで最長 `timeout` 秒待ちます（0〜10、既定 0）。要素の画面内部分の中心を使い、`/tap` と同様に覆いを調べます。子要素が中心に来る入れ物を指定できます。

| フィールド | 秒 | 意味 |
| --- | --- | --- |
| `hold` | 0 以上、既定 1.1 | 始点で長押しする |
| `duration` | 0 より大、既定 1.2 | 直線上を移動する |
| `endHold` | 0 以上、既定 0.5 | 終点付近で静止に近い動きに使う時間。0 で到着時に離す |

`mode` は `auto`（既定）・`private`・`xcui`。private は一つのイベント記録で送ります。距離が 1 pt を超え、`endHold` が正なら、最後の 4 pt（8 pt 未満の移動では距離の半分）に `endHold` 全体を使い、終点で離します。既定では 4 pt を 0.5 秒で進みます。xcui は距離と `duration` から速度を求め、XCUI の長押し・移動・静止を使います。実際の移動時間は XCUI が決めます。

成功例は `{"ok":true,"mode":"private","from":{"x":125,"y":345},"to":{"x":210,"y":200}}` です。アプリが受け取ったかは操作後の画面で確かめます。両端の確認に失敗したらタッチを送りません。どちらかの座標や要素の指定・解決に失敗した場合、`error` と `endpoint` に `from` か `to` を示します。画面やウィンドウを特定できない場合、別のアプリによる覆い、ヒットテストが使えない場合は、操作全体のエラーとして `endpoint` を省きます。例は画面外の座標（400 `point_offscreen`）、該当なし（422 `element_not_found`）、複数一致（422 `element_ambiguous`）、別のコントロールによる覆い（422 `element_point_covered`）です。

## ピンチ（/pinch）

`POST /pinch` は、中心の左右に2本の指を置いて拡大・縮小のジェスチャーを送ります。座標は表示の向きでのpt、要素指定の中心はframeの画面内部分の中心です。要素の `bundleId`・`timeout`・セレクタ・覆いとウィンドウ位置の確認は `/tap` と同じです。`scroll` は受け付けません。

| フィールド | 値 |
| --- | --- |
| `scale` | 必須。有限の0.1〜10、1以外。終点半径÷始点半径 |
| `radius` | privateのみ。中心から各指までの始めの距離。有限の正数、pt。省略時は下記の自動計算 |
| `duration` | privateの移動時間。0.05〜5秒、既定0.6秒。押した後と離す前に各0.05秒の静止を追加 |
| `mode` | `private` / `xcui` / `auto`。省略はauto。使えればprivate、なければ要素だけxcui |
| `x`・`y` / `element` | どちらか一方。座標はprivateのみ。`bundleId`・`timeout`は要素のみ |

数値以外、真偽値、範囲外、1のscale、radius/durationとxcuiの組み合わせは400です。autoがxcuiへ切り替わった場合も、明示したradius/durationを無視せず400にします。座標でprivateが使えなければ何も送らず400 `touch_mode_unavailable` です。

半径の省略時は画面の短辺÷4から始め、広い方の両端が画面の端から16pt内側に収まるよう縮めます。要素指定では、その可視frameの中にも収めます。上下方向も含めた保守的な余地で計算します。余地がない中心は400 `invalid_request`、画面サイズを確認できないときも400です。計算がoverflowする半径や、座標の精度で2点を区別できない半径も400にします。

**明示半径は縮めません。** 要素の外へ出ることもあります。送信前に4端点を画面内か確認し、1点でも外なら既存と同じ400 `point_offscreen` です。画面の幅・高さちょうどは外です。16ptは端のジェスチャーを避ける目安で、切り欠きや端付近の認識を保証しません。

privateの応答例:

```json
{"ok":true,"gesture":"pinch","mode":"private","scale":2,"radius":50,"center":{"x":201,"y":500},"start":[{"x":151,"y":500},{"x":251,"y":500}],"end":[{"x":101,"y":500},{"x":301,"y":500}],"duration":0.6}
```

radiusと端点は実際に送った幾何です。radius省略時も実際の半径を返します。要素指定では `bundleId` と解決時の `element` が付きます。表示IDと向きの変換は通常の合成タッチと同じです（[座標と表示](screen.md#座標系と画面の向き)）。

xcuiは `XCUIElement.pinch(withScale:velocity:)` を使い、拡大はvelocity=1、縮小は−1 scale/秒です。接触点と時間はXCUIが決めるため、`center`・`radius`・`start`・`end`・`duration` はnull、`velocity` を返します。アプリやwindow全体への自動置き換えはしません。

**成功は送信の完了で、アプリが拡大したことではありません。** 認識器のしきい値やアプリの制限でscaleはずれ、小さな移動や端付近では認識しないこともあります。`source` / `find` などで結果を別に確認してください。合成のcallback失敗・時間切れは既存の `touch_failed` で、xcuiへ再送しません。

privateは離す時刻の10秒後までcallbackを待ちます。xcuiは前後にアイドル待ちが入り、操作部分の待機予算は130秒です。CLIは要素のtimeoutと、この予算またはprivateの移動＋静止時間に通常の30秒を足し、privateのcallback期限からも20秒の余裕を取ります。

古いランナーの404や `gesture:pinch`・mode・幾何が確認できない応答は、CLIで `runner_bad_response`、終了コード8です。`relay start --rebuild` で作り直してください。

## スライダーとピッカー（/adjust）

`/adjust` は、スライダーを `position`（0 が左端、1 が右端）に、ピッカーのホイールを `pickerValue`（ホイールが表示する文字列）に合わせます。CLI では `relay adjust <セレクタ> --position <0-1>`、`relay adjust <セレクタ> --picker-value <値>` です。

```sh
relay adjust --id volume --position 0.5
relay adjust --type pickerWheel --value June --picker-value March   # 今 June を表示している列
relay adjust --type pickerWheel --index 2 --picker-value 2030       # 3 つ目のホイール
```

- **要素**: `element` は `/tap` と同じセレクタで、`timeout`・`bundleId`、覆われているときの `covered_by_other_app` も同じです。タッチの点は使わないので、`element_point_covered` の確認はしません。
- **ホイールの選び方**: ピッカー（`picker`・`datePicker`）には identifier がありますが、値を持つのは中のホイール（`pickerWheel`）です。日付のピッカーのホイールは identifier を持たないので、`type: pickerWheel` と今の `value`、または `index` で選びます。`index` は画面のすべてのホイールの通し番号です。
- **型の確認**: `position` はスライダー（`slider`）だけ、`pickerValue` はホイールだけが受け付けます。ほかの型なら、XCUI に送らずに `422`、`element_not_adjustable` です。
- **操作**: XCUI の `adjust(toNormalizedSliderPosition:)` と `adjust(toPickerWheelValue:)` で設定し、要素を読み直します。XCUI の要素は、同じ型の要素から、スナップショットと同じ frame のものを選びます。XCUI のクエリの順序はスナップショットの順序と違うことがあるためです（ピッカーのホイールが、上にある日付のピッカーのホイールより先に並びました）。
- **iPad のウィンドウ表示**: スナップショットの frame はウィンドウの中の座標ですが、XCUI の要素の `frame` は画面の座標です。ウィンドウが画面の一部にあるとき（`window` が付くとき）は、画面の座標に直した frame と比べます。XCUI の倍率は relay の変換とわずかに違う（0.64 倍のウィンドウで x と幅が最大約 0.7 pt）ので、2 pt までの差を同じとみなします。2 つ以上が当てはまる・1 つも当てはまらないときは、何も変えずに `422`、`xcui_failed` です。全画面と iPhone では、これまでどおりスナップショットの frame と比べます。以前はウィンドウ表示で必ず `the element moved or changed before it could be adjusted` になり、何も変わりませんでした。
  - ウィンドウの左右の縁から約 30 pt 以内にあるスライダーのつまみ（位置 0 や 1 のとき）は、システムのウィンドウの操作にタッチを取られて掴めません。XCUI の adjust も補正のドラッグも効かず、`adjust_failed`（今の `position` 付き）になります。ウィンドウを動かすか広げて、つまみを縁から離してください。
- **スライダーの補正**: XCUI の adjust だけでは、スライダーは最大 0.09 ずれました。同じ adjust を繰り返しても近づきません。そこでランナーは、ずれが 0.02 を超えていれば、つまみをずれの分だけドラッグして直します（最大 4 回）。
  - ドラッグは、タップと同じ経路（使えれば非公開 API の合成、なければ XCUI のドラッグ）で送ります。
  - UISlider は、指が動き始めてからの約 10 pt ではつまみが動きません。1 回目の補正で動かなかった分を測り、次の補正に足します。
  - 補正は adjust を始めてから 10 秒を過ぎると始めません。縦向きのスライダー（高さが幅より大きい）は補正しません。
- **応答**: `{"ok":true,"bundleId":…,"element":{…},"value":"50%","position":0.503}`。`element` は設定する前の要素、`value` と `position`（スライダーだけ）は設定した後に読み直した値です。読めなければ `null` です。
- **狙いと違うとき**: `422`、`adjust_failed`（CLI では終了コード 6）で、`value`（スライダーは `position` も）に今の値が入ります。
  - スライダーは、狙いから 0.02 より離れていれば失敗です。値を段階に丸めるスライダーで、段階にない値を指定したときなどです。
  - ホイールは、`value` が `pickerValue` と一致しなければ失敗です。
  - ホイールにない値は、XCUI がすぐに失敗し、候補の一覧を `error` に入れます（`Requested adjust to value 'Mango' which is not one of the possible values Apple, Banana, …`）。待ち続けることはありませんでした（約 140 ms）。
  - 6 月の日に `31` を指定すると、ホイールは `30` で止まり、`adjust_failed` です。日付はその日に変わっています。
- **待ち時間**: スライダーは 1.8〜3.8 秒（そのうち XCUI の adjust がアプリのアイドルを待つ約 2 秒）、ホイールは 0.1〜1.1 秒でした。その間ランナーは busy です（ほかのコマンドは `409`）。
  - XCUI の adjust は、前後でアプリのアイドルを待ちます。この待ちは中断できません。アニメーションを繰り返す画面（`relay.animate`）では、XCUI は前後の待ちをそれぞれ約 60 秒で諦めて続けました。ランナーが答えるまで、ホイールは 120.2 秒（設定はできた）、スライダーは 121.0 秒（補正を始めない 10 秒を過ぎていたので補正せず、`adjust_failed`）かかりました。同じ画面で `relay tap --mode xcui` は 60.5 秒かかりました。
  - ランナーは、要素を見つけてから最長 140.25 秒で答えます。XCUI のアイドル待ちの 120 秒（`/launch` と同じ考え方）、補正を始めない 10 秒、最後の補正 1 回にかかりうる 10.25 秒（ドラッグ 0.25 秒と、合成の完了を待つ 10 秒）です。
  - `relay adjust` は 30 秒に `--timeout` と 140.25 秒を足して待つので、ランナーが答えるより 20 秒以上長く待ちます。アイドルにならない画面でも、`runner_timeout` にならずに結果を受け取ります。
  - 非公開 API が使えず補正が XCUI のドラッグになる端末で、アイドルにならないアプリでは、補正のドラッグもアイドルを待つので、これより長くなることがあります。
- **使えないとき**: `/adjust` を知らない古いランナーは `404`、`not_found` です（`relay start --rebuild`）。XCUI の adjust は公開 API で、実機でも同じものを使います。補正のドラッグは、非公開 API が使えなければ XCUI のドラッグになります（`RELAY_DISABLE_PRIVATE_TOUCH=1` で 2.4〜5.1 秒、0.02 以内）。

RelayRunnerHost の `relay.gestures` の画面で確かめた結果（時間は `relay adjust` の呼び出しから戻るまで）:

| 操作 | 結果 | 時間 |
| --- | --- | --- |
| `relay.slider` を 0、0.01、0.05、0.1 … 0.95、0.99、1 の 20 回 | すべて成功。狙いとの差は最大 0.015 | 1.8–3.8 秒 |
| `relay.slider` を 0.02 / 0.98 | `position` 0.0197 / 0.979 | 2.4 秒 |
| `relay.steppedSlider`（0.25 刻み）を 0.75 | 成功、`position` 0.75 | 2.8 秒 |
| `relay.steppedSlider` を 0.6 | `adjust_failed`、`position` 0.5 | 4.0 秒 |
| 日付のピッカー: 月 `June` → `March`、日 → `28`、年 → `2031`、`1901`、`2100` | 成功（ラベル `relay.dateValue` も同じ日付） | 0.13–1.0 秒 |
| 日付のピッカー: 2 月に日 `30` | `adjust_failed`、`value` は `28` | 0.13 秒 |
| ふつうのピッカー: `Banana` → `Fig`、`3` → `17` | 成功 | 0.13–0.18 秒 |
| ふつうのピッカー: 列にない値 `Mango`、`99` | `adjust_failed`、XCUI の候補の一覧 | 0.14 秒 |
| ピッカー（`relay.picker`）そのもの、ボタン、スライダーに `pickerValue` | `element_not_adjustable` | 0.05 秒 |
| ない要素（`--timeout 1`） | `element_not_found` | 1.1 秒 |
| コントロールセンターを開いた状態で `--bundle-id host` | `covered_by_other_app`。何も変わらない | 0.1 秒 |
| `relay run` の手順（`adjust` 3 つと `tap --count 2`） | すべて成功 | 4.6 秒 |
| `TEST_RUNNER_RELAY_DISABLE_PRIVATE_TOUCH=1` で 0.2、0.5、0.9、0.4 | すべて 0.02 以内 | 2.4–5.1 秒 |
| アニメーションを繰り返す画面で、ホイール（`June` → `April`） | 成功（`runner_timeout` にならない） | 120.4 秒 |
| アニメーションを繰り返す画面で、スライダーを 0.7 | `adjust_failed`、`position` 0.755（補正の前に 10 秒を過ぎた） | 121.1 秒 |

実機（iPhone 14 Pro、iOS 26.7.1）でも同じ画面で確かめました。

| 操作 | 結果 | 時間 |
| --- | --- | --- |
| `relay.slider` を 0、0.3、0.5、0.8、1 | すべて成功。狙いとの差は最大 0.019 | 2.2–2.5 秒 |
| `relay.steppedSlider` を 0.6 | `adjust_failed`、`position` 0.5 | 4.3 秒 |
| 日付のピッカー: 月 `June` → `March`、日 → `28`、`31`、年 → `2030` | 成功（ラベルは 2030-03-31） | 0.45–1.0 秒 |
| ふつうのピッカー: `Banana` → `Fig`、`3` → `17` | 成功 | 0.45 秒 |
| ふつうのピッカー: 列にない値 `Mango` | `adjust_failed`、`value` は `Fig` | 0.44 秒 |
| ピッカー（`relay.picker`）そのもの | `element_not_adjustable` | 0.14 秒 |

iPad Pro 11-inch (M5) シミュレータ（iPadOS 26.2、「Windowed Apps」のモード）でも確かめました。ホストアプリは `UIRequiresFullScreen` なので、ウィンドウは縮小表示です。

| 状況 | 修正前 | 修正後 |
| --- | --- | --- |
| ウィンドウ (30, 281, 774×533)、0.64 倍 | スライダー・日付のピッカー・ふつうのピッカーとも `xcui_failed`（the element moved or changed）。何も変わらない | スライダー 0.05〜1 の 7 回は 0.02 以内（1.8–3.2 秒）、ホイールは成功（0.17–1.2 秒）、列にない値は `adjust_failed` |
| 同じウィンドウで、つまみが左の縁から約 22 pt（位置 0） | – | `adjust_failed`、`position` 0 のまま（縁の操作に取られる） |
| ウィンドウ (40, 0, 754×1095)、0.904 倍 | – | スライダー 0、0.2、0.5、0.8、1 とホイールが成功 |
| 全画面（縦） | スライダー 0.5、ホイール 2 つが成功 | – |
| 全画面（横、1210×834） | – | スライダー 0、0.3、0.5、1 とホイール 2 つが成功、列にない値は `adjust_failed` |

確かめた環境: iPhone 18 Pro シミュレータ（iOS 27.2、Xcode 27.2）、iPad Pro 11-inch (M5) シミュレータ（iPadOS 26.2、Xcode 27.2）、iPhone 14 Pro（iOS 26.7.1、Xcode 27.2）。アイドルにならない画面と、合成タッチを無効にした場合は、iPhone のシミュレータだけで確かめました。Stage Manager と Slide Over は確かめていません。

## 認証

- `relay start` は起動ごとに 32 バイトのランダムなトークン（`SecRandomCopyBytes`、hex 64 文字）を生成します。ランナーにはトークンそのものではなく、その SHA-256 だけを xcodebuild の環境変数 `TEST_RUNNER_RELAY_RUNNER_TOKEN_SHA256` で渡します（コマンドライン引数には載せません）。ランナーは提示されたトークンの SHA-256 を、保持しているハッシュと定数時間で比較します。
- ランナーは全エンドポイント（`/ping`、`/health`、`/shutdown` を含む）で `Authorization: Bearer <token>` を要求し、ない場合や一致しない場合は `401` を返します。比較は定数時間で行います。判定は HTTP キュー上で、リクエストヘッダーを読み終えた時点（ボディを読む前）に行い、`409` の busy 判定や `/ping` の応答よりも先です。未認証のリクエストからは busy 状態も処理時間もわからず、ボディを溜め込ませることもできません。
- 認証の前に処理するのはリクエストヘッダーの解析だけで、ヘッダーは 64 KB まで、リクエスト全体が届くまでは 30 秒までに制限しています。
- ready になると `relay start` は `{"url","token","udid"}` を `~/.relay/runner.json` にパーミッション 0600 で書き出し、stdout には `ready: <url>` とファイルの場所（`token: <path>`）だけを出します。トークンそのものは stdout に出しません（CI のログやターミナルの履歴に残りやすいため）。停止時にファイルを削除します。
- `relay bench` は `--url` と `--token` を受け付け、省略した分はランナー操作のコマンドと同じ探し方（`--runner`・`--session`・環境変数・`~/.relay/runner.json`）で見つけた `runner.json` から読みます。`relay start` 内部の `/health` 探索、`/ping` の生存確認、`/shutdown` もトークンを付けます。
- ランナーのログ（`relay-runner GET /health -> 200 1ms`、busy で弾いた `relay-runner GET /screenshot -> 409` など）には、メソッドとパスしか出しません。`/ping` は数秒おきに届くのでログに出しません。
- 脅威モデル: 同じネットワーク（Wi-Fi など）にいる第三者が、タップ、アプリの起動、スクリーンショットの取得をできないようにするためのものです。シミュレータのランナーは `127.0.0.1` だけで待ち受けるので、Mac の LAN 側のアドレスからは接続もできません（シミュレータは Mac とネットワークを共有するため、すべてのインターフェースで待ち受けると Mac の LAN に開いてしまいます）。実機のランナーはすべてのインターフェースで待ち受けますが、トークンがなければ何もできません。通信は平文の HTTP です。既定では、`relay` は CoreDevice トンネル（USB などの Mac と端末の間の経路）にしかトークンを送りません。`--allow-wifi` を付けると、Wi-Fi 上にもトークンと画面が平文で流れ、同じネットワークで盗聴できる相手には守れません。
- xcodebuild は `TEST_RUNNER_` 環境変数を xcresult（`relay start` では `~/.relay/build/…/TestData/port-<port>/Logs/Test/*.xcresult` で、ポートごとに新しい 3 個を残します。以前の relay は `~/Library/Developer/Xcode/DerivedData/RelayRunner-*/Logs/Test/` に作っていました）に記録します。ここに残るのはトークンの SHA-256 だけで、トークンは 256 ビットのランダム値なので、ハッシュから求めることはできず、ハッシュ自体をトークンとして送っても `401` になります。

## 同時リクエスト

コマンドは 1 つずつ実行します。実行中（タッチの完了待ちなどを含む）に別のリクエストが来ると、ランナーは HTTP キュー上で即座に `409 {"ok":false,"code":"busy","error":"busy"}` を返し、メインスレッドには入れません（実行中のコマンドの後ろに並ばせることはしません）。`/shutdown` だけは実行中でも受け付けてすぐ `200` を返し、実行中のコマンドが終わった時点でランナーが止まります。シミュレータで 3 秒の `/swipe` 中に `/health`・`/screenshot`・`/tap` を送ると、それぞれ 1–5 ms で 409 が返り、swipe 自体は 200 で完了しました。

409 が起きるのは、ゲートを通るリクエスト（`/ping` と `/shutdown` 以外のすべて。`/health` も含みます）が、別のゲートを通るリクエストの実行中に届いたときだけです。1 本のクライアントが応答を待ってから次を送る使い方では、自分のリクエスト同士は重なりません。ランナーは 409 を返すたびに `relay-runner GET /screenshot -> 409` の形でログに出します（`~/.relay/logs/runner-*.log`）。

### 生存確認（/ping）

以前は `relay start` が ready の後も 3 秒ごとに `/health` を送っていました。`/health` は他のコマンドと同じくゲートを通ってメインスレッドで実行される（前面アプリの取得を含み、実機で p50 約 16 ms）ため、利用者のリクエストとたまたま重なると、利用者側に 409 が返っていました。いまは生存確認に `GET /ping` を使います。

- `/ping` は HTTP キュー上で即答し、ゲートを取らず、メインスレッドにも入りません。コマンドの実行中でも `200` です。
- 応答は `{"ok":true,"busy":<bool>,"busyForMs":<ms or null>,"runner":{"version":…,"sourceHash":…}}` です（`runner` は「ランナーの版（runner）」）。`busy` はゲートを通ったコマンドが実行中かどうか、`busyForMs` はそのコマンドが受け付けられてからの経過ミリ秒（実行中でなければ `null`）です。
- 認証は他のエンドポイントと同じく必須で、`401` の判定が先なので、トークンなしでは busy 状態はわかりません。
- `/ping` はメインスレッドが止まっていても応答するので、「XCUI が動くこと」の確認にはなりません。そのため ready の判定（起動直後のアドレス探索）は、これまでどおり `/health` の `200` で行います。
- 生存確認では `200` だけを生存扱いにします（`/ping` は 409 を返さないので、409 は失敗として数えます）。`/ping` のない古いソースから作ったランナー（`/ping` より前に `relay install`（今の `relay runner install`）したコピーなど。ソースが変われば relay は作り直すので、ほかの場合は起こりません）では `404` が返るので、`relay start` は警告を出して `/health` に切り替えます（この場合だけ 409 も生存扱いで、利用者側の 409 も起こりえます）。
- 利用者のクライアントも、`/ping` の `busy` が `false` になるのを見てから送れば、実行中のコマンドとの重なりによる 409 を避けられます（ただし、ほかのクライアントが先に入ることはあります）。

## 前面アプリ

`/type`・`/key`・`/source`・`/find`・`/adjust` と、要素を指定した `/tap`・`/press` は、`bundleId` を省略すると前面アプリを対象にします。`/launch` を経由せずに手で切り替えたアプリ（ホーム画面のアイコン、ステータスバーの「◀ 戻る」、他アプリからの起動など）にも追従します。`GET /foreground` と `/health` の `foreground` で確認できます。

```json
{"bundleId":"com.apple.springboard","ok":true,"pid":35,"source":"private"}
```

| `source` | 仕組み |
| --- | --- |
| `private` | XCTest の非公開 API で、アクセシビリティ上アクティブなアプリを取得します（WebDriverAgent の `fb_activeApplication` と同じ方式）。ホーム画面では iOS の SpringBoard（`com.apple.springboard`）、tvOS の HeadBoard（`com.apple.HeadBoard`）など、XCTest が報告した ID を返します。iPad のウィンドウ表示では、画面にあるアプリと SpringBoard が並ぶので先頭を使います。Dock のフォルダのサービス（`com.apple.DocumentManager.DockFolderViewService`）は除きます |
| `fallback` | 非公開 API が使えない場合のほか、API があってもアプリを 1 つも取得できない場合や、取得で XCUI の失敗が記録された場合。最後に `/launch` したアプリが公開 API の `XCUIApplication.state` でまだ `runningForeground` ならそのアプリ、そうでなければ iOS の SpringBoard または tvOS の PineBoard（`com.apple.PineBoard`）です。`pid` は `null` です。手で切り替えたアプリは判別できません |

`private` で使う非公開 API は「[非公開 API の一覧](private-api.md#前面アプリ)」にまとめています。クラスとセレクタは実行時に確認し、欠けていれば `fallback` になります。

`activeApplications` が返すのは通常 1 つです。アプリの切り替えの途中だけ 2 つ返ることがあり（実機で計算機 → RelayRunnerHost の切り替え直後に、切り替え先が先頭でした）、先頭のアプリを前面とみなします。ホーム画面に戻るジェスチャーの直後など、切り替えのアニメーション中は直前のアプリが返ることがあります。

確認した結果（シミュレータ iOS 27.0 と実機 iPhone 14 Pro iOS 26.7.1。いずれも `private`）:

| 状態 | シミュレータ | 実機 |
| --- | --- | --- |
| ホーム画面 | `com.apple.springboard` | `com.apple.springboard` |
| `/launch` したアプリ | RelayRunnerHost、設定（シミュレータには計算機がありません） | `com.apple.calculator`、RelayRunnerHost |
| relay を通さずに起動（`simctl launch` / `devicectl device process launch`） | `com.apple.mobilesafari`、`com.apple.Preferences`、RelayRunnerHost | `com.apple.calculator`、RelayRunnerHost |
| タッチで切り替え（ステータスバーの「◀ Calculator」をタップ） | – | `com.apple.calculator` |

`/health` は前面アプリの取得のぶん遅くなります（「[`/health` の応答](#health-の応答)」）。

要素を指定した `/tap`・`/press` と `/adjust` は、タッチを送る（値を設定する）直前にも一覧を読み直し、対象アプリが一覧になく先頭が SpringBoard なら何も送らずに `422`（`covered_by_other_app`）を返します（「[別のアプリに覆われているとき](elements.md#別のアプリに覆われているとき)」）。システムの許可ダイアログ・コントロールセンター・通知センターの表示中は、一覧が SpringBoard だけになります（シミュレータ iOS 27、実機 iOS 26.7.1）。

## 要素をスクロールして探す

`POST /find`・`/tap`・`/press`・`/adjust` のボディに `scroll` を付けられます。探索と操作は同じ要求の中で行います。

```json
{"element":{"identifier":"relay.scroll.row42"},"scroll":{"direction":"down","maxSwipes":10,"in":{"identifier":"relay.scroll.vertical"}},"timeout":20}
```

`direction` は `up` / `down` / `left` / `right`（省略時 `down`）、`maxSwipes` は 1–30（既定 10）。`scroll.in` は任意の入れ物の属性セレクタで、省略時は最大面積の入れ物を選びます。`timeout` は探索全体の秒数で、0–60（省略時 20、0 は初回だけ）。`scroll` と `element.index`・`gone: true`・座標・`mode: xcui` は併用できません。`/tap`・`/press`・`/adjust` では `element.onscreen` も併用できません（常に `hittable` の判定を使います）。
成功と操作失敗の JSON には `swipes` と `scrollStop` が付きます。見つからない場合は `422`、`element_not_found` と停止理由（`edge` / `maxSwipes` / `timeout`）です。hit test などの前提条件の失敗は既存のエラー code を返します。詳細は「[見えるまでスクロール](elements.md#見えるまでスクロールscroll)」を参照してください。

## 文字入力と特殊キー

- `/type {"text":"..."}` は前面アプリ（または `bundleId`）で、キーボードのフォーカスがある要素に入力します。入力欄をタップしてフォーカスを当ててから送ってください。
- 入力は XCTest の非公開 API で直接合成し、アプリがアイドルになるのを待ちません（「[文字入力の合成](private-api.md#文字入力の合成)」）。`/health` の `typeSynthesis` が `private` です。
- 非公開 API が使えないときと、表示が複数ある端末では、以前と同じ `XCUIElement.typeText` で入力し、`typeSynthesis` は `xcui` です。この経路は前後でアプリのアイドルを待つので、アイドルにならないアプリでは 3 分ほど busy になることがあります。
- `fallback`（非公開 API が使えない場合）では手で切り替えたアプリを判別できないので、`/type`・`/key` の `bundleId` を明示してください（「[前面アプリ](#前面アプリ)」）。
- 特殊キーは `POST /key {"key":"return"}`、または `/type` の `keys` 配列（`{"text":"abc","keys":["delete","return"]}`。`text` の後に順に送ります）で送ります。キー名は大文字小文字を区別せず、別名 `enter`（= return）、`backspace`（= delete）も使えます。
- 対応するキーは `return`・`delete`・`space` だけです。`tab` と `escape` は iPhone のソフトウェアキーボードにキーがなく、tab は `\t` の文字として入力され、escape は何も起きなかったため、外しました。対応していないキー名は、`/key` でも `keys` でも `400 {"ok":false,"code":"invalid_request","error":"invalid field: key: unsupported key 'tab' (expected return, delete, space)"}` を返し、何も入力しません。
- キーは `XCUIKeyboardKey` の文字（return は `\r`、delete は U+007F、space は ` `）として、`text` に続けて同じ経路で送ります。`typeKey(_:modifierFlags:)`（ハードウェアキーのイベント）も以前試しましたが、そのとき確認した return・delete・space・tab・escape のうち、シミュレータ・実機とも space と tab しか届かず、return・delete・escape は何も起きませんでした。`clear` が送る Cmd-A と Cmd-↓ は別に実機で確認しています（下の「[入力欄を空にする](#入力欄を空にするclear)」）。
- フォーカスがない場合は、XCUI の長いエラー文の代わりに `422 {"ok":false,"code":"no_keyboard_focus","error":"no element has keyboard focus in <bundleId>"}` を返します。何も入力しません。
- `private` では、タップした直後の入力欄がフォーカスを持つまで、最大 1 秒探してから `no_keyboard_focus` を返します（シミュレータで約 1.1–1.2 秒）。`xcui` では XCUI が待つため約 2–3 秒かかります。
- `private` の入力が時間内に終わらなければ、`422 {"ok":false,"code":"typing_failed",…}` を返して busy を解きます。時間は、10 秒に 1 文字（Unicode スカラー）0.1 秒とキー 1 つ 1 秒を足した長さです。
- `typing_failed` のときは入力の一部が入っていて、応答の後も残りが入り続けることがあります。`/find` の `value` で確かめてから送り直してください。

RelayRunnerHost の入力欄（`relay.input`）で確認した結果（シミュレータ・実機とも同じ。`tab`・`escape` は外す前の結果）:

| キー | 結果 |
| --- | --- |
| `text` | 入力されます（`hello world`） |
| `return` | `textFieldShouldReturn` が呼ばれ、入力が確定します。シミュレータの Safari のアドレスバーでもページが開きます |
| `delete` | 1 文字削除されます |
| `space` | 空白が入力されます |
| `tab`（対応外、400） | 1 行の入力欄に `\t` の文字として入力されました（次の入力欄にフォーカスは移らない。ソフトウェアキーボードに Tab キーがないため） |
| `escape`（対応外、400） | 何も起きませんでした（ソフトウェアキーボードに Esc キーがなく、キーイベントとしても届かない） |

1 回の `/key` は、シミュレータで約 0.26 秒、実機で約 0.66 秒でした。`/type` の `text` は、シミュレータで約 15 ms/文字（ASCII 1,000 文字で約 17 秒、日本語も同じくらい）かかり、応答は入力し終わってから返ります。長い文字列を送るクライアントは、その分 HTTP のタイムアウトを長くしてください（`relay type` は 1 文字 0.1 秒とキー 1 つ 1 秒を足します）。

`private` の `/type`（10 文字）は、ネイティブの入力欄で約 0.39–0.42 秒でした。`xcui`（`typeText`）では約 0.42–0.62 秒でした。
メインのランループが眠らない画面では、`private` は同じく約 0.40 秒で、`xcui` は約 141–181 秒 busy になりました（「[文字入力の経路](design.md#文字入力の経路)」）。

実機の `private` では、10 文字の `/type` が約 0.51 秒、300 文字が約 5.34 秒、`/key return` が約 0.36 秒でした。同じ実機の `xcui` では、10 文字が約 0.79–0.94 秒でした。

確かめた環境（`private`）: iPhone 17 シミュレータ（iOS 27.2、Xcode 27.2）と iPhone 14 Pro（iOS 26.7.1）。
シミュレータでは、ネイティブの入力欄、WKWebView と Safari のページの入力欄で、文字・`--stdin`・`return`・`delete`・`space` を確かめました。
実機では、設定アプリの検索欄と Safari のページの入力欄で、同じものと日本語を確かめました。

### 入力欄を空にする（clear）

`/type` に `"clear": true` を付けると、キーボードのフォーカスがある入力欄を空にしてから `text` と `keys` を送ります。`text` も `keys` もなければ、空にするだけです。CLI では `relay type --clear [<text>]` です。

```sh
relay tap --id relay.input
relay type --clear "new text"
```

- **消し方**: まず全選択（ハードウェアキーの Cmd-A）と delete を送ります。カーソルの位置や文字の種類によらず、1 回で消えます。
- 全選択が効かない入力欄では、Cmd-↓ で末尾に移り、残りの文字数だけ delete を送ります。1 回の delete で消えるのは、絵文字や結合文字を含めて見た目の 1 文字です。
- **確かめ方**: 送る前と、各段の後に、フォーカスがある要素の `value` を読みます。キーを送った直後は、空になるまで最大 0.5 秒読み直します。
- 空と判定するのは、`value` が `null`・空文字、または `placeholder` と同じときです。`placeholder` と同じ文字が入っているときも、先に全選択と delete を送ってから判定します。
- 最初から空なら、何も送りません。
- **空にならないとき**: 何も入力せずに `422`、`clear_failed` を返します。`remaining` に残りの文字数が入ります。パスワード欄のこともあるので、文字そのものは返しません。
- 2 段目の delete は 1 回 200 文字までです。全選択が効かず 200 文字より長い欄は、`clear_failed` になります。もう一度送ると続きを消します。
- **フォーカス**: `/type` と同じく、フォーカスがなければ `no_keyboard_focus` で何も送りません。
- **応答**: 成功すると `{"ok":true,"bundleId":"…","cleared":true}` です。`clear` を知らない古いランナーは `clear` を無視して、元の文字の後に入力します。`cleared` がない応答に、`relay type --clear` は `runner_bad_response`（終了コード 8）で失敗します。
- **経路**: キーは `/type` と同じく XCTest の非公開 API で合成し、アイドルを待ちません（「[文字入力の合成](private-api.md#文字入力の合成)」）。`typeSynthesis` が `xcui` の端末では、`typeKey` と `typeText` で送り、前後でアイドルを待ちます。
- **実機**: iPhone 14 Pro（iOS 26.7.3、Xcode 27.2）で、ソフトウェアキーボードを出して確認しました。`typeSynthesis: private` の `clear` では Cmd-A と Cmd-↓ が届き、途中にカーソルがある欄も空になりました（下の実機の表）。以前確認した、修飾キーのない return・delete・space・tab・escape の結果とは分けて扱います（上の「文字入力と特殊キー」）。
- **待ち時間**: 空にする分として最大 23 秒かかることがあります（キー 3 つに 1 秒ずつと、delete 200 回に 0.1 秒ずつ）。
- ランナーは、空にするのを 23 秒に 10 秒の猶予を足した 33 秒で諦めます。読み直しの時間もここに含み、期限を過ぎたら次の読み直しもキーも送らずに `typing_failed` を返します（1 回の読み直しそのものは中断できません）。`relay type --clear` は 33 秒長く応答を待つので、ランナーが先に答えます。

RelayRunnerHost で確かめた結果（時間は `relay type --clear` の呼び出しから戻るまで。範囲のある行は 3 回、「約」の行は 1 回）:

| 入力欄と状態 | 結果 | 時間 |
| --- | --- | --- |
| `relay.input`、ASCII 11 文字、カーソルは末尾 | 空 | 983–1144 ms |
| `relay.input`、ASCII 10 文字、カーソルは途中（長押しで移動） | 空 | 707–776 ms |
| `relay.input`、ZWJ の絵文字・国旗・結合文字・日本語、カーソルは途中 | 空 | 660–700 ms |
| `relay.input`、ASCII 300 文字 | 空 | 664–703 ms |
| `relay.password`（`value` は `••••••••`） | 空（`relay.passwordLength` も 0） | 647–706 ms |
| `relay.notes`（`UITextView`、3 行）、カーソルは 1 行目の途中 | 空 | 682–732 ms |
| `relay.input2`（全選択なし）、カーソルは途中 | 空（2 段目で消えた） | 1995–2122 ms |
| `relay.input2`（全選択なし）、250 文字 | `clear_failed`、`remaining: 49`。続けてもう一度送ると空 | 約 6.0 秒 |
| `relay.input`、`placeholder` と同じ `Type here` | 空 | 約 0.7 秒 |
| 空の `relay.input` | 何も送らない | 52–83 ms |
| フォーカスがない | `no_keyboard_focus` | 約 1.1 秒 |

`relay.input` の `relay.events` には、全選択の Cmd-A のキーと、選んだ全体の delete（`delete 3` など）が記録されました。`relay.input2` では 1 文字ずつの delete でした。`TEST_RUNNER_RELAY_DISABLE_PRIVATE_TYPING=1`（`typeSynthesis: xcui`）でも、カーソルが途中の欄と全選択のない欄が空になりました（約 2.2–2.8 秒）。

上の表の環境: iPhone 18 Pro シミュレータ（iOS 27.2、Xcode 27.2）。ハードウェアキーボードをつないだ状態（ソフトウェアキーボードを出さない状態）です。

実機の結果（iPhone 14 Pro、iOS 26.7.3、Xcode 27.2、RelayRunnerHost、`typeSynthesis: private`、2026-11-16）:
各場面を 1 回ずつ確認しました。時間は CLI の呼び出しから戻るまでで、ms に丸めています。フォーカスなしの場面を除き、`clear` の直前と直後にソフトウェアキーボードが画面内にあることを要素ツリーで確認しました。

| 入力欄と状態 | 結果 | 時間 |
| --- | --- | --- |
| `relay.input`、ASCII 11 文字、カーソルは末尾 | 空 | 702 ms |
| `relay.input`、ASCII 11 文字、カーソルは途中 | 空 | 776 ms |
| `relay.input`、ZWJ の絵文字・国旗・結合文字・日本語、カーソルは途中 | 空 | 783 ms |
| `relay.input`、ASCII 300 文字 | 空 | 766 ms |
| `relay.password`、8 文字（`value` は `••••••••`） | 空（`relay.passwordLength` も 0） | 759 ms |
| `relay.notes`、3 行、カーソルは 1 行目の途中 | 空 | 824 ms |
| `relay.input2`（全選択なし）、ASCII 4 文字 `ab\|c`、カーソルは途中 | 空（2 段目で消えた） | 2307 ms |
| `relay.input2`（全選択なし）、ASCII 250 文字、カーソルは途中 | 終了コード 6、`clear_failed`、`remaining: 49`（実際の値も 49 文字） | 6538 ms |
| 上の 49 文字をもう一度 `clear` | 空 | 3086 ms |
| `relay.input`、`placeholder` と同じ `Type here` | 空（`relay.text` でも空を確認） | 744 ms |
| 空の `relay.input` | 空のまま、キーイベントなし | 104 ms |
| フォーカスがない | 終了コード 6、`no_keyboard_focus`、キーイベントなし | 1056 ms |

途中のカーソルは、文字列の途中にテスト用の `|` を挿入して確認しました。`relay.input2` ではソフトウェアキーボードのスペースキーを長押ししてドラッグしました。
`relay.input` の `relay.events` には `press keyCode 227`（Command）・`press "a"` と、選択した文字列全体の 1 回の delete（ASCII 300 文字なら `delete 300`）が残りました。
全選択のない `relay.input2` の短い場面では、最初の `delete 1` の後に `press keyCode 227` と `press "\u{1F}"`（下矢印）、さらに `delete 1` が 3 回残り、Cmd-↓ の到達と末尾からの削除を確認できました。250 文字の場面では、ログが最新 6 件なので最後の `delete 1` だけが残ります。
パスワード欄ではキー名を伏せた `press` と `delete 8` が残りました。`relay.notes` の編集はホストアプリのイベント記録の対象外なので、`relay.events` は変わらず、入力欄の `value` で空になったことを確認しました。

## ヒンジ（/hinge）

Duo シミュレータのヒンジ角度を読み、設定できます。`GET /hinge` は読み取りだけ、`POST /hinge` は `{"angle":90}` で設定します。数値は有限の 0〜180° で、小数も使えます。

成功は `{"ok":true,"angle":94.6,"mechanicalAngle":90,"display":3}` の形です。`angle` はセンサーの角度、`mechanicalAngle` は機械角度です。設定時は機械角度が指定値の ±0.5° 以内かを確かめます。

| 待機 | 上限 |
| --- | --- |
| 送信前の機械角度の読み取り | 2 秒。読めなければ何も送りません |
| 送信後の角度確認 | 3 秒 |
| 表示の安定確認 | 5 秒。少なくとも 2 秒待ち、表示 ID が 1 秒変わらないことを確かめます |
| CLI の HTTP 待機 | 40 秒。ランナーの待機上限より 30 秒長く待ちます |

実機、ヒンジのない端末、必要な関数やクラスが使えない場合は、送信前に `422`、`hinge_unavailable` で断ります。角度や表示の確認が時間切れなら `422`、`hinge_failed` です。CLI はどちらも終了コード 6 です。
`/hinge` のない古いランナーは CLI で `runner_bad_response`、終了コード 8 になります。`relay start --rebuild` で更新してください。

**向き（/orientation）**: Duo シミュレータには姿勢イベントを送り、ほかの端末には `XCUIDevice.orientation` を設定します。成功時は全端末で同じ形です。

```json
{"ok":true,"requested":"landscapeLeft","orientation":"landscapeLeft","screenChanged":true}
```

`requested` は指定した端末姿勢、`orientation` は応答時の画面方向（`/health` と同じ名前）、`screenChanged` は送信前と比べて画面方向が変わったかです。端末姿勢と画面方向が異なっていても失敗ではありません。Duo 内側の対応は「[Duo](screen.md#表示が複数ある端末iphone-duo)」にあります。

送信後に画面方向と表示サイズを 0.1 秒間隔で読み直し、方向の変化を最大 3 秒待ち、変わった方向とサイズが 1 秒変わらないことも確かめます（待機は合計最大 4 秒）。同じ向きやアプリが対応していない向きでは 3 秒待ち、`screenChanged:false`、HTTP 200（CLI は終了コード 0）です。サイズは `/health` と同じ読み取りで、方向から縦横を決めるため、それだけでアニメーションの終了を判断せず、短い安定待ちも行います。CLI は最大 40 秒待ちます。座標を作るときは応答後の `/health` の `screen` を使ってください。
