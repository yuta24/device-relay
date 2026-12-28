# 変更履歴

以前の版から更新するときに、スクリプトや設定を直す必要がある変更を書きます。すべての変更の一覧は GitHub の [Releases](https://github.com/yuta24/device-relay/releases) にあります。全体の入口は [README](README.ja.md) です。

## 0.13.0

### ドラッグ

`relay drag --from-id card --to-id bin`（`POST /drag`）で、長押ししてから移動し、終点で静止して離せます。古いランナーでは `runner_bad_response`（終了コード 8。HTTP では 404）になるので、`relay stop` してから `relay start --rebuild` で起動し直してください。

### タップ・長押しの後の変化と静止の確認（--settle）

`relay tap --settle` と `relay press --settle`（HTTP `/tap`・`/press` の `settle`、`relay run` の手順でも使用可）を追加しました。タッチの直前に画像を 1 枚撮り、送ったあとに描画が落ち着くまで待って（静止区間は `--settle-for` で 0.1–5 秒・既定 0.5 秒、打ち切りは 3 秒）、応答に `settle`（`changed`・`stable`・`waitedMs`・`changedArea`）を返します。`--settle` を付けないときの本文・応答・待ち時間は変わりません。

ランナーの作り直しが必要です。動作中なら `relay stop` して `relay start --rebuild` で起動し直してください。古いランナーは `settle` を無視して応答に入れず、CLI は `runner_bad_response`（終了コード 8）になります（この場合もタッチは送られています）。エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。[画面の変化と静止を待つ（settle）](docs/http-api.md#画面の変化と静止を待つsettle)

### runner.json を消すのは自分のものだけ

`relay start` は、終わるときに自分のトークンが書かれた runner.json だけを消すようになりました。これまでは、セッションなしでポートを変えて 2 つ起動すると、先に起動したものが終わるとき（ready の前に失敗したときも）、後から起動したものが書いた `~/.relay/runner.json` を消していました。そのあとは `relay ping` などが後のランナーに届かず、終了コード `3` になっていました。

### 残ったランナーの確認をフォアグラウンドでも

セッションなしのフォアグラウンドの `relay start` も、`--background` と同じく、ポートのロックを取ったあとで `~/.relay/runner.json` を確かめます。`relay start` を強制終了して残ったランナーが同じポートで応答していれば、boot もビルドもせずに終了コード `1` で終わります。これまでは気づかずに進み、そのポートで待ち受けられないランナーを起動していました。`relay stop` で止めてから起動し直してください。[ポートの予約と起動前の確認](docs/sessions.md#ポートの予約と起動前の確認)

### フォアグラウンドの時間切れ

フォアグラウンドの `relay start` は、ランナーの起動から `--ready-timeout` の秒数のうちに `/health` が応答しなければ、xcodebuild を止めて終了コード `3`（ランナーに届かない）で終わります。これまではメッセージを出したあと、xcodebuild が自分で終わるまで待ち続けていました。この時点では runner.json を書いていないので、待ってもランナーは使えません。終わるのを待って時間切れを判断していたスクリプトは、終了コード `3` を見るようにしてください。`--background` の終了コードと案内は変わりません。

### 更新の後にすること

- `relay` の実行ファイルだけをコピーし、`~/.relay/runner` のランナーを使っている場合は、先に `relay runner install` をやり直してください。やり直さないと、古いランナーとスキルのままになります。
- ランナーは、次の `relay start` で自動でビルドし直します。すでに動いているランナーは `relay stop` してから起動し直してください。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。`relay drag` と、`tap`・`press` の `--settle` の説明が加わります。

## 0.12.0

### Apple TV シミュレータ

`relay devices` に tvOS シミュレータが加わりました。`--udid` または `--device` を指定して使います。一覧にプラットフォームを表示します。Apple TV の実機も、同じネットワークでペアリングして `--udid` か `--device` で指定すると使えます（録画と `launch --console` を除く。[Apple TV の実機](docs/device.md#apple-tv-の実機)）。`relay devices` の表には `KIND` と `OS` の間に `PLATFORM` 列が加わり、JSON の各端末には `platform`（`iOS` または `tvOS`）が加わります。表の列を位置で読むスクリプトは、列の追加に合わせて直してください。tvOS ではランナーの起動、画面と要素の読み取り、アプリの起動と終了、リモコン 8 ボタン、キーボードを開いた後の文字入力を使えます。Mac 側で動く `install`・`uninstall`、`launch --console`、`record`、`logs`、`crashes` もシミュレータで使えます。タッチ、スクロール探索、スライダーとピッカー、特殊キー、向き変更、ヒンジは iOS 用です。[対応エンドポイント](docs/http-api.md#tvos-シミュレータ)

### tvOS のフォーカスの移動とリモコンの連続押し・長押し

`relay focus <セレクタ>`（HTTP `POST /focus`）を追加しました。方向ボタンを押しては要素ツリーを読み直し、要素までフォーカスを動かします。`--select` で届いた後に `select` を押し、`--direction` でまだ読み込まれていない一覧の先を探します。届かなければ新しい code `focus_unreachable`（終了コード 6）です。[フォーカスの移動](docs/http-api.md#フォーカスの移動focus)

`relay button` に `--count`（続けて押す回数）と `--duration`（押し続ける秒数）、`relay find` に `--has-focus`（セレクタの `hasFocus`）を追加しました。`relay source --format compact` は、フォーカスのある要素の行に `hasFocus` を付けます。1 行の語を位置で読むスクリプトは、この語に合わせてください。`focus` と `button --count`・`--duration` は tvOS 用で、iOS では `unsupported_on_platform`（終了コード 6）です。

ランナーの作り直しが必要です。動作中なら `relay stop` して `relay start --rebuild` で起動し直してください。古いランナーでは、`relay focus`、`--has-focus`、`button --count`・`--duration` が `runner_bad_response`（終了コード 8）になります。エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。

### 起動してすぐ落ちるアプリ

`relay launch`（HTTP `POST /launch`）は、起動したアプリが起動中や起動の直後に落ちると、`{"ok":true}` ではなく新しい code `app_exited`（終了コード 6）を返します。止まっていたアプリを起動したときは、落ちていないかを 1 秒見るので、応答がその分遅くなります（iOS シミュレータで 1.75 秒から 2.73 秒）。もともと動いていたアプリを前面に出すときは遅くなりません。[アプリの起動](docs/http-api.md#アプリの起動launch)

`relay open`（HTTP `POST /open`）も、URL を開いたアプリが起動中や URL の処理中に落ちると `app_exited` を返します。開いたアプリを 1 秒見るので、成功した `relay open` はその分遅くなります（iOS シミュレータの Safari で約 0.1 秒から約 1.2 秒）。`--bundle-id` がなく、アプリが前面に来る前に落ちたときは捉えられません。[URL を開く](docs/cli.md#url-を開くrelay-open)

ランナーの作り直しが必要です。古いランナーは、落ちたアプリにもこれまでどおり `{"ok":true}` を返します。

### プラットフォームの確かめ方

`relay health`（HTTP `GET /health`）の `device` に `platform`（`iOS` か `tvOS`）が加わりました。片方でしか使えないコマンドを送る前に確かめられます。古いランナーにはないので、ないときは `model`（`Apple TV` なら tvOS）で判断してください。どのコマンドがどちらで使えるかは「[プラットフォームで使えるコマンド](docs/cli.md#プラットフォームで使えるコマンド)」にまとめました。

### 更新の後にすること

- ランナーは、次の `relay start` で自動でビルドし直します。すでに動いているランナーは `relay stop` してから起動し直してください。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。tvOS（フォーカスの移動、リモコン、Apple TV の実機）、`app_exited`、プラットフォームで使えるコマンドの説明が加わります。

## 0.11.0

### relay logs の絞り込みと件数制限

`--level` は指定した重大度以上、`--subsystem` と `--category` は完全一致、`--grep` は大文字小文字を区別するリテラル部分一致で絞ります。通常の読み出し・`--follow`・`--archive` で使えます。
通常の読み出しと `--archive` で `--limit <N>` を指定すると、最新の一致 N 件を返し、JSON に `matchedCount` と `truncated` が加わります。

### 2本指のピンチ

`relay pinch <x> <y> --scale <比>` と要素指定、HTTP `POST /pinch`、`relay run` のpinch手順を追加しました。privateは座標と要素、xcuiは要素だけです。指の間隔の比を指定するもので、アプリの最終倍率は保証しません。

ランナーの作り直しが必要です。動作中なら `relay stop` して `relay start --rebuild` で起動し直してください。古いランナーの404や不完全な応答は終了コード8（`runner_bad_response`）になります。詳しい値と制約は[ピンチ](docs/http-api.md#ピンチpinch)を参照してください。

### シミュレータのコンソール出力

`relay launch <bundle-id> --console <新規ファイル>` で、起動時から stdout と stderr を合わせて最大 16 MiB まで保存できます。起動済みのアプリを採取するときは `--restart` が必要です。`relay console status` で採取を一覧でき、`relay console stop <captureID>` で停止できます。停止するとアプリも終了する場合があります。
前面化の前後に採取かアプリが終わっていれば、起動は `console_unavailable`（終了コード 1）で失敗します。採取やアプリの状態を確認できないときは、`console_ownership_unverified` などの確認の失敗のコードで失敗します。

### 更新の後にすること

- ランナーは、次の `relay start` で自動でビルドし直します。すでに動いているランナーは `relay stop` してから起動し直してください。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。ピンチ、ログの絞り込み、コンソール出力の説明が加わります。

## 0.10.1

### orientation の応答と待機を全端末でそろえる

`relay orientation`（`POST /orientation`）は、全端末で `{"ok":true,"requested":"landscapeLeft","orientation":"landscapeLeft","screenChanged":true}` の形を返します。`requested` は頼んだ姿勢、`orientation` は実際の画面方向です。Duo 内側ではこの 2 つが異なることがあります。
ヒンジのない端末でも回転後の方向を読み直し、方向と表示サイズが短い間変わらなくなるまで待ちます。同じ向き・非対応の向きは `screenChanged:false`、終了コード 0 です。

### 更新の後にすること

- ランナーは、次の `relay start` で自動でビルドし直します。すでに動いているランナーは `relay stop` してから起動し直してください。作り直す前のランナーは、ヒンジのない端末で `{"ok":true}` だけを返します。
- orientation の応答のキーを決め打ちしているスクリプトは、全端末で `requested`・`orientation`・`screenChanged` が付く形に合わせてください。画面方向の確認には `requested` ではなく `orientation` を使います。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。`references/coordinates.md` の向きの説明が更新されます。

## 0.10.0

### Duo シミュレータのヒンジと向き

`relay hinge [0...180|open|close|half]` と、`relay run` の `hinge` 手順を追加しました。引数なしで今の角度を読みます。実機・ヒンジのない端末は何も送らず終了コード 6 です。
Duo の `relay orientation` が端末の姿勢イベントで動くようになり、変更後の画面方向と `screenChanged` を返します。古いランナーは `relay start --rebuild` で更新してください。
ヒンジのない端末の `relay orientation` は、画面の変化を待たずに `{"ok":true}` を返します。画面方向は `relay health` で確認してください。
表示と画面方向の対応は「[Duo](docs/screen.md#表示が複数ある端末iphone-duo)」にあります。

### 更新の後にすること

- ランナーは、次の `relay start` で自動でビルドし直します。
- ランナーが古いまま `relay hinge` を使うと、終了コード 8（`runner_bad_response`）になります。古いランナーでは、Duo の `relay orientation` も画面を回しません。そのときは `relay start --rebuild` で作り直してください。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。次の references が更新されます。
  - `references/coordinates.md`：iPhone Duo の節（`relay hinge`、Duo の `relay orientation`）
  - コマンドの一覧と `relay run` の references、`SKILL.md` の片付け

## 0.9.0

### アプリを渡さない relay install / uninstall を外した（0.8.0 から）

0.8.0 で予告したとおり、Runner をコピーする・消す古い書き方を外しました。

| 外した書き方 | 今の書き方 |
| --- | --- |
| `relay install`、`relay install [--project <path>] [--build [--verbose]]` | `relay runner install` に同じオプション |
| `relay install --remove`、アプリを渡さない `relay uninstall` | `relay runner uninstall` |

これらは書き方の誤り（終了コード 2）になり、何もせずに `relay runner …` を案内します。0.8.0 までは同じように動き、stderr に注意を出していました。
スクリプトに古い書き方が残っていたら、`relay runner install` / `relay runner uninstall` に書き換えてください。アプリを渡す `relay install <path>` と `relay uninstall <bundle-id>` は変わりません。

### 画面が落ち着くまで待つ wait --stable（0.8.0 から）

`relay wait --stable`（HTTP `POST /wait`）と `relay run` の待機手順を追加しました。縮小画像で描画の静止を確かめ、`stable` と `waitedMs` を返します。
時間切れは通常成功し、`--require` では `screen_not_stable`、終了コード 6 です。
古いランナーの拒否・応答不足は `runner_bad_response`、終了コード 8 になります。`relay start --rebuild` で更新してください。
値と制約は「[画面が落ち着くまで待つ](docs/screen.md#画面が落ち着くまで待つ)」にあります。

### 要素を見つけるまでスクロールする --scroll（0.8.0 から）

`find`・`tap`・`press`・`adjust` と `relay run` のセレクタに `--scroll <方向>` を付けられます。ランナー内で探索とスワイプを繰り返し、`swipes` と `scrollStop` を返します。`--in` で入れ物、`--max-swipes` で回数を指定できます。
`--scroll` 付きの `--timeout` は探索全体の時間（既定 20 秒、0–60 秒）です。`--index`・`--gone`・座標・`--mode xcui` は併用できません。古いランナーは終了コード 8 で拒否するので `relay start --rebuild` で作り直してください（「[見えるまでスクロール](docs/elements.md#見えるまでスクロールscroll)」）。

### label と value を正規表現で探す --label-match / --value-match（0.8.0 から）

`relay find`・`tap`・`press`・`adjust` のセレクタと `relay run` の手順に、`--label-match <regex>` と `--value-match <regex>` を付けられるようになりました（HTTP API では `element` の `"labelMatch"` / `"valueMatch"`）。
数字や時刻が入って変わるラベル、一部だけわかるラベル、大文字と小文字だけが違うラベルを選べます。式は ICU（`NSRegularExpression`）で、文字列のどこかに一致すれば一致です。全体と一致させるには `^` と `$`、大文字と小文字を区別しないには `(?i)` を書きます。
`--label` と `--label-match`（`--value` と `--value-match`）を両方付けたときと、正しくない式は、ランナーに送る前に終了コード 2 です。値のない要素は空の値として扱います（`--value-match '^$'`）。
式は 1000 文字までで、画面の要素にかけて 1 秒を超えると `invalid_request`（終了コード 7）です。`--id`・`--label`・`--value` は今までどおり完全一致です。
以前のランナーは `labelMatch`・`valueMatch` を知らないキーとして拒否するので、relay は `runner_bad_response`（終了コード 8）で失敗します。`relay start --rebuild` でランナーを作り直してください。
扱いは「[正規表現で探す](docs/elements.md#正規表現で探すlabelmatch--valuematch)」にあります。

### 横向きでも、覆われた要素へのタッチを止める（0.8.0 から）

要素指定の `relay tap`・`press` の前の確認（`element_point_covered`）と `relay source --filter interactive` は、横向き（`landscapeLeft`・`landscapeRight`）と `portraitUpsideDown` で、hit test に表示の向きの点をそのまま渡していました。hit test は縦向きの座標で点を受け取るので、別の場所を調べていました。
そのため横向きでは、ほかのコントロールに覆われた要素へのタップを止められず、覆っているほうに届いていました。今は `--hittable` と同じく縦向きに直して渡すので、縦向きと同じように `element_point_covered`（終了コード 6）で止まります。
覆われていない要素へのタップと、縦向きの結果は変わりません。横向きでこれまで送れていたタップが止まるようになったら、本当に覆われていないか `relay screenshot` で確かめてください。

### 画面の中・押せる要素だけを選ぶ --onscreen / --hittable（0.8.0 から）

`relay find`・`tap`・`press`・`adjust` のセレクタに `--onscreen` と `--hittable` を付けられるようになりました（HTTP API では `element` の `"onscreen": true` / `"hittable": true`）。
`--onscreen` は画面の中にある要素だけを、`--hittable` は中心を押したときにその要素に当たる要素だけを残します。
ページ式の画面の外のページや、重ねて表示したプレイヤーの下に残った画面の要素を外せます。
並び順は変わらず、`count`・`--index`・`--limit` は残った要素で数えます。`--gone` と組み合わせると、画面から外れる（`--hittable` では覆われる）まで待ちます。
`--hittable` は hit test が使えない端末（iPad のウィンドウ表示、表示が複数ある端末）では、新しい `code` の `hit_test_unavailable`（終了コード 6）で失敗します。
扱いは「[画面の中・押せる要素だけに絞る](docs/elements.md#画面の中押せる要素だけに絞るonscreen--hittable)」にあります。

`find` の要素（`/tap`・`/press` の `element` と、失敗の `candidates` も）には、絞り込まなくても `onscreen`（`true` / `false`）が付きます。キーが増えただけです。
キーの一覧を決め打ちで比べているスクリプトは、`onscreen` を足してください。
以前のランナーは `onscreen`・`hittable` を知らないキーとして拒否するので、relay は `runner_bad_response`（終了コード 8）で失敗します。`relay start --rebuild` でランナーを作り直してください。

### 実機一覧の取得失敗を案内する（0.8.0 から）

`relay devices` で devicectl が失敗したとき、実機の一覧を取得できずシミュレータだけを表示していることを、エラー詳細の前に知らせるようになりました。
権限拒否や書き込み拒否が含まれる場合は、サンドボックスの中にいる可能性と対処も案内します。タイムアウトだけでは、この案内は出しません。
`--json` の配列と終了コードは変わりません。警告は stderr に出ます（「[端末の選択](docs/setup.md#端末の選択relay-devices)」）。

### JSON の `/` をエスケープしない（0.8.0 から）

ランナーの JSON 応答で、`/` を `\/` にエスケープしなくなりました。`relay source` や `relay find` の出力で、`00:31 / 34:18` や `1/6` をそのまま検索できます。
JSON として読み取った値は変わりません。生の出力で `\/` を探していたスクリプトは `/` を探すように変更してください。

### ダブルタップ tap --count 2（0.8.0 から）

`relay tap <x> <y> --count 2`、`relay tap <セレクタ> --count 2` で、同じ点をダブルタップできるようになりました（HTTP API では `/tap` の `"taps": 2`）。
これまでは `relay tap` を 2 回送るしかなく、2 回の間隔が往復の時間で決まるので、ダブルタップと認識されないことがありました。
応答には `"taps": 2` が付きます。
`taps` を知らない以前のランナーは 1 回だけタップするので、`relay tap --count 2` は終了コード 8（`runner_bad_response`）で失敗します。
`relay start --rebuild` でランナーを作り直してください。扱いは「[ダブルタップ（taps）](docs/http-api.md#エンドポイント)」にあります。

### スライダーとピッカーの値を設定する relay adjust（0.8.0 から）

`relay adjust <セレクタ> --position <0-1>` でスライダーを、`relay adjust <セレクタ> --picker-value <値>` でピッカーのホイール（日付のピッカーの列を含む）を設定できるようになりました（HTTP API では `/adjust`）。
これまでは、位置を計算して `relay swipe` するしかありませんでした。設定した後の値を応答の `value`（スライダーは `position` も）で返します。
`code` には新しい `element_not_adjustable`（スライダーでもホイールでもない要素）と `adjust_failed`（狙いの値にならなかった）があり、どちらも終了コード 6 です。
`code` で分岐しているスクリプトは、この値を足してください。扱いは「[スライダーとピッカー（/adjust）](docs/http-api.md#スライダーとピッカーadjust)」にあります。
以前のランナーは `/adjust` を知らないので、`not_found`（終了コード 7）になります。`relay start --rebuild` でランナーを作り直してください。

### 更新の後にすること

- ランナーは、次の `relay start` で自動でビルドし直します。
- ランナーが古いまま `--onscreen`・`--hittable`・`--label-match`・`--value-match`・`--scroll`・`tap --count 2`・`relay wait --stable` を使うと、終了コード 8（`runner_bad_response`）か 7（`relay adjust` の `not_found`）になります。そのときは `relay start --rebuild` で作り直してください。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。次の references が新しく入ります。
  - `references/gestures-and-controls.md`：`tap --count 2` と `relay adjust`
  - `references/waiting-for-the-screen.md`：`relay wait --stable`
- 次の references が更新されます。
  - `references/scrolling.md`：`--scroll` を中心に書き直しました。
  - `references/element-tree.md`：`--onscreen` / `--hittable`、`--label-match` / `--value-match`
  - `references/clear-and-gone.md`：実機での確認
  - コマンド・失敗の扱い・検証用のアプリ・`relay run` の references

## 0.8.0

### 入力欄を空にする type --clear（0.7.0 から）

`relay type --clear [<text>]` で、フォーカスがある入力欄を空にしてから入力できるようになりました（HTTP API では `/type` の `"clear": true`）。
これまでは文字数を数えて `--key delete` を並べるしかなく、カーソルが途中にあると消え残りました。
空にならなければ何も入力せず、終了コード 6 で、`code` は新しい `clear_failed` です。
`code` で分岐しているスクリプトは、この値を足してください。消し方は「[入力欄を空にする（clear）](docs/http-api.md#入力欄を空にするclear)」にあります。

### 要素が消えるのを待つ find --gone（0.7.0 から）

`relay find <セレクタ> --gone --timeout <秒>` で、一致する要素がなくなるまで待てるようになりました（HTTP API では `/find` の `"gone": true`）。
これまでは `find` を繰り返すか `sleep` を挟むしかありませんでした。
`--require` と組み合わせると、時間内に消えなければ終了コード 6 で、`code` は新しい `element_still_present` です。
`code` で分岐しているスクリプトは、この値を足してください。消えたとみなす条件は「[消えるのを待つ（gone）](docs/elements.md#消えるのを待つgone)」にあります。

### ランナーの実行中の画面録画をやめた（0.7.0 から）

`relay start` で動くランナーの間、XCTest が画面を録画しなくなりました。xcresult にも画面の録画とスクリーンショットは入りません。
0.7.0 までは、Xcode の既定のままずっと録画していました。ランナーが失敗扱いで終わると動画が xcresult に残り、シミュレータにも動画が残っていることがあります（1 台で数 GB になることがあります）。
画面を録るときは `relay record start` / `relay record stop` を使ってください。
以前の動画の場所と消し方は「[以前の relay が残した画面録画](docs/sessions.md#以前の-relay-が残した画面録画)」にあります。

### 別のコントロールに当たる要素のタッチ（0.7.0 から）

要素を指定した `tap`・`press` は、押す点が別のコントロールに当たると hit test で確かめられたとき、何も送らずに失敗するようになりました。
応答は `422`（`element_point_covered`）で、CLI の終了コードは 6 です。応答の `hit` には当たる要素が入ります。

0.7.0 までは、同じ操作が `ok: true` で成功していました。実際には別の要素が押されていました。
このため、終了コード 0 を前提にしているスクリプトは、終了コード 6 の扱いを足してください。
扱い方は「[要素セレクタ](docs/elements.md#要素セレクタ)」にあります。

文字や画像に当たる、API がないなど、別のコントロールへの hit を確かめられないときは、これまでどおり送ります。

### Runner のコピーは relay runner install に（0.7.0 から）

`relay install` と `relay uninstall` は、アプリを端末に入れる・消すコマンドになりました。
Runner プロジェクトを `~/.relay/runner` にコピーする・消すコマンドは、`relay runner install` と `relay runner uninstall` に移りました。

| 0.7.0 までの書き方 | 今の書き方 |
| --- | --- |
| `relay install [--project <path>] [--build [--verbose]]` | `relay runner install` に同じオプション |
| `relay install --remove`、`relay uninstall` | `relay runner uninstall` |

古い書き方は、0.8.0 では同じように動きます。そのときは stderr に `relay:` で始まる注意を 1 行出し、終了コードは変わりません。
0.8.0 の次の版で外すので、スクリプトは `relay runner install` に書き換えてください。

アプリを渡した `relay install <path>` と `relay uninstall <bundle-id>` は新しいコマンドです（「[アプリを入れる・消す](docs/cli.md#アプリを入れる消すrelay-install--relay-uninstall)」）。
アプリと、`--project`・`--build`・`--verbose`・`--remove` を一緒に渡すと、書き方の誤りで終了コード 2 です。

`relay doctor` や `relay start` の案内も、`run relay runner install again` などに変わりました。

### 更新の後にすること

- ランナーは、次の `relay start` で自動でビルドし直します。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。要素のタッチ、失敗の扱い、画面の録画を説明する references が更新され、`type --clear` と `find --gone` を説明する新しい `references/clear-and-gone.md` が入ります。

## 0.7.0

### 覆われたアプリへの要素のタッチ（0.6.0 から）

要素を指定した `tap`・`press` は、システムのダイアログやコントロールセンターなどがアプリを覆っているとき、何も送らずに失敗するようになりました。
応答は `422`（`covered_by_other_app`）で、CLI の終了コードは 6 です。応答の `alert` にはダイアログの質問文が入ります。

0.6.0 までは、同じ操作が `ok: true` で成功していました。実際には何も起きないか、同じ位置にあるダイアログのボタンが押されていました。
このため、ダイアログが出る場面で終了コード 0 を前提にしているスクリプトは、終了コード 6 の扱いを足してください。
扱い方は「[別のアプリに覆われているとき](docs/elements.md#別のアプリに覆われているとき)」にあります。

### 共有シートの中の要素（0.6.0 から）

共有シートの中の要素は、frame を画面の座標に直すので、要素を指定して押せるようになりました。
位置が決まらないときは、何も送らずに `422`（`remote_view_position_unknown`、終了コード 6）で失敗します。そのときは座標を指定して押します（「[共有シートの中の要素](docs/elements.md#共有シートの中の要素)」）。

### 更新の後にすること

- ランナーは、次の `relay start` で自動でビルドし直します。
- エージェントのスキルを入れている場合は、`relay skill install`（または `--global`）で入れ直してください。新しい `references/system-alerts.md` が入り、docs の場所の案内も新しい構成に合います。

## 0.3.0

### CLI の破壊的な変更（0.2.0 から）

0.3.0 で CLI の約束事をそろえました。0.2.0 のコマンドラインを使っているスクリプトやエージェントのスキルは、次の点を直してください。

- **終了コード `2` を追加**: 書き方の誤りは `2` になりました。
  - 書き方の誤りは、不明なオプション、値の不足・不正、両立しないオプション、不正なセッション名、`RELAY_RUNNER` と `RELAY_SESSION` の両方の設定、`relay run` の不正な手順です。
  - `1` はローカルの失敗（端末が使用中、ビルドの失敗、ファイルがない、`relay start --background` の「すでに動いている」など）だけです。
- **失敗の JSON は stdout**: ランナー操作のコマンドで、失敗時のランナーの JSON を stderr ではなく stdout に出します。
  - `2>&1` を付けて stderr の JSON を読んでいたなら、stdout を読んでください。
  - runner.json がない・接続できない（`3`）などの relay 側の失敗も `{"ok":false,"code":"runner_unavailable","error":"…"}` で stdout に出ます。
  - `launch` の `app_not_installed` と `find --require` の一致なしも stdout です。
  - 例外は `screenshot -o -` です。stdout が画像なので、失敗の JSON は stderr に出ます。
- **書き方の誤りは 2 行だけ**: 使い方の全文は出さず、`relay: <誤り>` と `relay: see relay <command> --help` の 2 行を stderr に出します。
- **`--json` を受け付ける**: ランナー操作のコマンドが受け付けます。出力は常に JSON なので何も変えません。
  - `status --json`・`record status --json`・`devices --json` は、失敗でも JSON を stdout に出し、stderr に同じ文を重ねません。
- **`--opt=value`** がすべてのサブコマンドで書けます。
- **カレントディレクトリの `.relay/runner.json` を読みません**: 探す順は `--runner` / `--session`、`RELAY_RUNNER` / `RELAY_SESSION`、`~/.relay/runner.json` だけになりました。
  - 今の `relay start` は `~/.relay/` にしか書かないので、そこで見つかるのは古いファイルか手で置いたファイルだけで、401（終了コード 4）の原因になっていました。
  - 手で置いたファイルは `--runner <path>` で使います。
  - `~/.relay/runner.json` がなく、カレントディレクトリか親に `.relay/runner.json` があるときは、探さずに、エラーに `.relay/runner.json in <dir> is no longer read; pass --runner <path> to use it` を足して知らせます（終了コードは `3`）。
- **`relay shutdown` を一覧から外しました**: `relay --help` の一覧と SKILL.md には載りません。
  - コマンドは今までどおり動き、`relay shutdown --help` に「通常は `relay stop`」と違いが書いてあります。`relay shutdown` はランナーだけを止めて即座に戻り、後始末は `relay start` が後から行います。
  - 止めるときは `relay stop` を使ってください。
- **`relay bench` はランナーを他のコマンドと同じ探し方で見つけます**: `--url` も `--session` も要らなくなり（付けなかったときの書き方の誤りがなくなった）、`--runner` も受け付けます。
  - `--url` と `--token` は runner.json の URL とトークンを上書きする任意のオプションで、`--url` だけならトークンは runner.json のものです。
  - ランナーが見つからなければ終了コード `3` です。`--url` だけでトークンを読めないときは、以前は `1` でした。
  - `--runner` と `--session` の併用は書き方の誤り（`2`）です。
- **`relay doctor --json`（追加）**: 人向けの行の代わりに、1 つの JSON オブジェクトを stdout に出します。
  - 終了コードは変わりません（✗ があれば `1`）。形は「[relay doctor --json](docs/setup.md#relay-doctor---json)」。
- **`relay doctor` は、ほかの `relay start` が使用中の端末を考慮します**: 自動選択は使用中の端末を外し（`relay start` と同じ）、Devices に `in use` の行が出ます（`--json` の checks にも入ります）。
  - `--udid` / `--device` で指定した端末が使用中なら target が ✗ で、終了コードは `1` です。
- **`relay devices --json` は 1 行になりました**: 整形（改行・字下げ）していたのを、ほかの `--json` と同じ 1 行・キー順にそろえました。
  - JSON として読むなら変わりません。`jq` や `JSON.parse` なら影響はなく、行単位で読んでいたなら直してください。
- **`--help` の行は 100 文字以内**に折り返しました。内容は、上の変更と `ping`・`health`・`status` の使い分けの追記を除いて同じです。

### Runner のバンドル ID の接頭辞（移行の注意）

0.2.0 以前から更新するときは、実機で最初に `relay start` する前に以下の変更を確認してください。

以前の relay は、バンドル ID を `dev.yuta24.devicerelay.RelayRunnerHost`（と `.UITests`）に固定していました。

この版に上げてそのまま実機で `relay start` すると、接頭辞が既定値の `dev.devicerelay.<Team ID の小文字>` に変わります（「[バンドル ID の接頭辞](docs/device.md#バンドル-id-の接頭辞)」）。

- 自動署名（`-allowProvisioningUpdates`）が新しい App ID をあなたの Apple Developer アカウントに登録します。
- 端末には新しいバンドル ID の RelayRunner が入ります。古い ID のアプリは端末に残ります（不要ならホーム画面から削除します）。
- 古い App ID も Apple Developer の Identifiers に残ります。

今の App ID のまま使い続けたい（`dev.yuta24.devicerelay` を登録したチームで使っている）場合は、**更新後に最初の `relay start` をする前に** 旧接頭辞を設定します:

```sh
relay config set bundleIDPrefix dev.yuta24.devicerelay
relay doctor            # bundle ID の行が prefix dev.yuta24.devicerelay (from bundleIDPrefix in ~/.relay/config.json) になる
```

- ほかのチームでは `dev.yuta24.devicerelay` は登録できないので、この設定は元のチームで使う人だけのものです。
- `relay install` でコピーした Runner（`~/.relay/runner`）を使っている場合は、`relay install` をやり直してから起動します。
  - 古いコピーはバンドル ID が固定のままで、接頭辞を渡しても変わりません。
  - 記録には渡した接頭辞が入るので、作り直しを繰り返すことはありません。
  - runner.json の `hostBundleID` はビルドしたアプリの Info.plist から読むので、`host` は実際の ID を指します。
