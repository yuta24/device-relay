# 開発者向けの情報

device-relay 自体を開発・検証するときの情報です（リポジトリ内での実行、ランナーの手動起動、検証用のホストアプリ、文書の書き方、リリースの手順）。全体の入口は [README](../README.ja.md) です。

## リポジトリ内での開発

- 開発中はリポジトリ内で `xcrun swift run relay …` でも動きます。リポジトリ内ではカレントディレクトリのチェックアウトの Runner を使うので、`relay runner install` 済みでもインストールしたコピーではなく手元の変更がビルドされます。

```sh
xcrun swift build
xcrun swift test
xcrun swift run relay doctor
```

変更後の CLI の一括検証は、リポジトリ内で `mise run check`（mise を使わない場合は `bash scripts/check.sh`）を実行します。
mise を使う場合の初回は `mise trust` と `mise install --locked` を実行してください。
Swift・Python の整形検査、Python・Workflow・Shell の静的検査、カバレッジ付き Swift テストと Python テストを
この順に実行し、Swift テスト成功後にカバレッジ下限を検証します。
いずれかの手順が失敗するとそこで止まり、`check` 全体も失敗します。CI の CLI ジョブも同じスクリプトを使います。
結果は `coverage/` に出力します。端末側 Runner のビルドとシミュレータ動作は CI の別ジョブで検証します。

必要な検証だけを個別に実行することもできます。

| コマンド | 内容 |
| --- | --- |
| `mise run build` | CLI のビルド |
| `mise run test:swift` | Swift テストとカバレッジ計測（ビルドも含む） |
| `mise run test:python` | CI差分分類・カバレッジ集計・ツール更新確認・Runnerスモークの Python テスト |
| `mise run coverage` | Swift テストを実行してからカバレッジ下限を検証 |
| `mise run lint:workflow` | 全 Workflow を actionlint で検査（埋め込み Shell の ShellCheck も含む） |
| `mise run lint:shell` | `scripts/*.sh` を ShellCheck で検査 |
| `mise run format` | Swift ソースと Package.swift を自動整形 |
| `mise run lint:swift` | 同じ設定で整形漏れを検査（ファイルは変更しない） |
| `mise run format:python` | Python スクリプトのimport順序と書式を Ruff で自動整形 |
| `mise run lint:python` | Python の静的検査と整形チェック（ファイルは変更しない） |
| `mise run check` | 静的検査、Python テスト、Swift テストとカバレッジ検証を一括実行 |
| `mise run dist` | `RelayVersion.current` の arm64・Intel 配布パッケージを `dist/` に生成 |
| `mise run test:package` | 署名なしの arm64・Intel 配布パッケージを生成・検証 |
| `mise run test:runner` | 専用シミュレータでRunnerの起動・認証・ping・停止を検証 |
| `mise run tools:outdated` | プロジェクトのツール更新候補を確認（候補があれば終了コード1） |

### スクリプトと mise のタスク

処理と組み立ての本体は `scripts/` にあります。mise はツールの版の固定（`[tools]`・`mise.lock`）と、
そのスクリプトを呼ぶ 1 行のタスクだけを持ちます。`build`・`format`・`format:python` などのタスクは
これまでどおり mise がコマンドを直接実行します。

- `scripts/check.sh`: `check`・`lint:swift`・`lint:python`・`lint:workflow`・`lint:shell`・`test:swift`・`test:python`・`coverage` の実体。
  引数なしで一括実行、`bash scripts/check.sh lint:shell test:python` のようにタスク名を並べるとその手順だけを順に実行します。
  知らない名前は何も実行せず終了コード2で止まります。
- `scripts/dist.sh`: `dist` の実体。`RelayVersion.current` を読み、`scripts/package.sh` を arm64、x86_64 の順に呼びます。

どちらもどのディレクトリからでも動き、mise を呼びません。ツールは PATH から使い、足りないときはその名前を出して失敗します。
`scripts/check.sh` は引数なしのとき `lint:swift`・`lint:python`・`lint:workflow`・`lint:shell`・`coverage`・`test:python` を
この順に実行し、`coverage` が先に `test:swift` を実行します。途中で失敗した手順があると、残りは実行しません。
`swift test` がビルドも行うため、`check` から `build` を別途呼び出すことはありません。
`test:package` は Release ビルドを行うため `check` には含めず、CI の専用ジョブで実行します。
PR では README・CHANGELOG・`docs/` だけの変更のときに省略し、それ以外（`skills/` の Markdown や、
分類できないファイルを含む）の変更では実行します。`main` への push では毎回実行します。
同じビルドディレクトリを使うため、ローカルで `check` と `test:package` を同時実行しないでください。

### 文書だけを変更するPRのCI

PRの差分が `README.md`・`README.ja.md`・`CHANGELOG.md`・`docs/` だけの場合は、CLI・Runnerのビルドとテスト、
配布パッケージのスモークテストを省略します。必須チェック名を維持するため、CLI・Runnerの各matrixジョブは
Linux上で省略理由を表示して成功し、macOSランナーやmiseのセットアップは使用しません。
パッケージジョブは条件によりスキップします。`main` へのpushでは従来どおりすべて実行します。

判定には `scripts/ci-changes.sh` を使い、merge baseからheadまでのPR全体の変更を確認します。
コード変更を含むPRへ文書だけのコミットを追加しても、コードの検査は省略しません。
`skills/` 配下の `.md` だけのPR（上記の文書との混在も含む）は、CLI・Runnerを同じLinux代替チェックにします。
skillsは配布物なのでパッケージ検査は実行します。`skills/` 内の `.md` 以外や、コード・未知のパスを含むPRは
CLI・Runner・パッケージをすべて検査します。拡張子は小文字の `.md` のみを対象とします。
改名は移動前・移動後の両方を調べ、ファイル名の区切りにはNULを使います。
差分が空の場合や判定が失敗した場合は、ビルド・テストを省略しません。

### Swift の整形

SwiftFormat（nicklockwood版）0.64.7 を mise と `mise.lock` で固定しています。
`mise run format` で整形し、`mise run lint:swift` で同じルールによる検査を行います。
CI の `mise run check` も整形漏れがあると失敗します。
対象は `Package.swift`・`Sources/`・`Tests/`・`Runner/` の Swift ファイルで、
生成物のある `.build/`・`.relay/` は対象に含めません。グローバルの整形キャッシュは使用しません。

ルールは `.swiftformat` に明示し、2スペース・LF、空白・インデント・改行の整形に限定しています。
`.editorconfig` にも Swift ファイルの2スペース・LF・末尾改行を定義しています。
構文や宣言を書き換えるルールは導入していません。
最低コンパイラ版は Swift 6.2、言語モードはCLI・Tests・Package.swiftで6です。
Runner と両ターゲットでコンパイルする `Sources/Relay/Shared/` は、各ディレクトリの
`.swiftformat` で言語モード5を指定しています。

初回の一括整形コミットは `.git-blame-ignore-revs` に記録しています。
ローカルでも履歴調査から除外する場合は `git config blame.ignoreRevsFile .git-blame-ignore-revs` を実行してください。

### Python の静的検査・整形

Ruff 0.17.6 を mise と `mise.lock` で固定しています。
`mise run format:python` でimport順序を整えてから整形し、`mise run lint:python` で
静的検査と整形チェックを行います。CI も `check` 経由で同じ検査を実行します。
対象はテストを含む `scripts/` の Python ファイルです。

設定は `ruff.toml` に置き、Python 3.14を対象に基本的な構文・名前の検査
（`E4`・`E7`・`E9`・`F`）とimport順序（`I`）を有効にしています。
書式は4スペース・行長88・LFを使用し、`.editorconfig` にも4スペース・LF・末尾改行を定義しています。
`format:python` の自動修正はimport順序と整形のみです。
未使用importなどの指摘は `lint:python` で確認して修正してください。
Ruff のキャッシュ `.ruff_cache/` は Git の管理対象外です。

### 配布パッケージのスモークテスト

```sh
mise run test:package
```

リリースと同じ `scripts/package.sh` で両アーキテクチャの tarball と `.sha256` を生成し、
リポジトリ外の空白を含む一時パスへコピー・展開して検証します。署名用の環境変数は除去します。
チェックサム、アーカイブのトップディレクトリ、実行権限、バイナリのアーキテクチャ、
Runner・スキル・文書の全追跡ファイルと Xcode プロジェクトが参照する共有ソースの内容を確認します。
ホストと同じアーキテクチャでは、展開した CLI の `--version` と `--help` も実行します。
別アーキテクチャの実行確認、署名・公証、実機操作は対象外です。

CI のパッケージ専用ジョブでは `.build` を `actions/cache` で保存します。
OS・ホストアーキテクチャ・Xcode のパスとビルド番号・Swift・macOS SDK・macOS バージョン・
Release 構成と対象アーキテクチャの組・Package 定義でキャッシュを分離します。
同じ条件なら直近のソース版のキャッシュも復元し、Swift が必要な再ビルドを行います。
キャッシュ命中時も、パッケージ生成とスモークテストは毎回実行します。
CLI のテスト用 `.build` や Runner の DerivedData とは共有しません。
初回やツールチェーン更新時はキャッシュミスになります。実際の短縮効果は CI で確認します。
正式な Release Workflow はこのキャッシュを復元・保存せず、毎回ビルドして署名・公証します。

生成物は `dist/` に残し、一時展開先は終了時に削除します。
`package.sh` は配布ファイルを `HEAD` から取得するため、同梱ファイルの変更を検証するときは
先にコミットしてください。ネイティブ向けだけ試す場合は `bash scripts/package-smoke.sh` で実行できます。

actionlint 1.7.12 と ShellCheck 0.11.0 は `mise.toml` で固定しています。
既存チェックアウトでは `mise install --locked` で追加ツールをインストールしてください。
actionlint は全 `.github/workflows/` を検査し、PATH 上の固定版 ShellCheck と連携します。
未導入ツールの有無で結果が変わらないよう、任意の Python 検査連携（Pyflakes）は無効です。
既知ラベル一覧にない既存の `xcode-27` のみ `.github/actionlint.yaml` に明示しています。

## CI のカバレッジ計測

push（main）と pull request の CLI ジョブで、Xcode 26・27 のそれぞれについて
`swift test --enable-code-coverage` を実行します。Actions のジョブサマリーに
全体・領域別・ファイル別の結果を表示し、`coverage-<image>` artifact に生の LLVM JSON、
`summary.json`、`summary.md` を30日間保存します。実行ごとの artifact で推移を比較できます。
artifact の保存方法は [GitHub の公式ドキュメント](https://docs.github.com/en/actions/tutorials/store-and-share-data) を参照してください。

集計対象は `Sources/Relay/**/*.swift`（`main.swift` を含む）のみです。
テスト、生成コード、端末側 Runner は含みません。行・関数・region のカバレッジを計測します。
region は LLVM の実行領域であり、分岐カバレッジとは異なります。

`scripts/coverage-thresholds.json` の全体の行・関数・region 下限と領域別の行下限を
下回ると CI が失敗します。初期下限はコミット `4c60eb3` のローカル計測を基に、
環境差を考慮して少し切り下げています。Xcode ごとの初回 CI 結果は確認してください。
これは固定下限で、直前実行からのすべての低下を検出するものではありません。
テストを追加して安定して改善した際には、同じ PR で下限も引き上げてください。
閾値を下げる場合は、その理由と検証への影響を PR に記載してください。
領域は `Sources/Relay/` 直下のディレクトリ単位です。新しい領域を追加した場合は、
同じ PR で `scripts/coverage-thresholds.json` の `areas` に行カバレッジ下限を追加してください。
下限未設定の領域はエラーになります。領域を削除・改名したときも、残った旧領域の下限を
削除・更新しないとエラーになります。既存領域内のサブディレクトリはその領域の下限を使います。
`main.swift` など直下のファイルは従来どおり全体の下限で検証し、領域別の設定は不要です。
新しい Swift ファイルが計測結果から欠落した場合も失敗します。

ローカルでも CI と同じ `check`（`scripts/check.sh`）を使用します。

カバレッジ集計用の Python は `mise.toml` で 3.14.3 に固定しています。
CI も同じ設定を使用し、mise 本体は 2026.11.4 に固定しています。
初回は `mise trust` と `mise install --locked` を実行してください。
Swift は Xcode 付属のものを `xcrun` で選択し、CI では Xcode 26・27 の互換性を確認します。
CI の27系は CLI・Runner ともに Release と同じ Xcode 27.2 を明示的に選択します。
26系は引き続きランナー既定の安定版を使用します。ランナーイメージのリビジョンは固定していません。
Release は以下のとおり、Xcode のバージョンとビルド番号を明示しています。

```sh
mise run check
```

`mise.lock` はプロジェクトの5ツールについて、`macos-arm64`（Apple Silicon）と
`macos-x64`（Intel）のバージョン・取得先 URL・SHA-256 チェックサムを管理します。
CI の mise セットアップにも `--locked` を指定しています。未記録のプラットフォームや
バージョンでは、取得先を自動解決せずインストールを失敗させます。
`mise.toml` の `[tool_config] locked = true` により、通常の `mise install` や
タスク実行でもプロジェクトのツールにはロックを強制します。
グローバルや親ディレクトリで定義されたツールの方針には影響しません。
Xcode・macOS 自体はこのロックの対象外です。

ツールを更新するときは `mise.toml` のバージョンを変更し、次を実行して
`mise.lock` と一緒にレビュー・コミットしてください。ロックファイルは手編集しません。

```sh
mise lock --platform macos-arm64,macos-x64
mise install --locked
mise run check
```

## mise 管理ツールの更新確認

`mise run tools:outdated` は `mise outdated --bump --no-global --json` を使い、
Python・actionlint・ShellCheck・SwiftFormat・Ruff の更新候補を調べます。グローバルのツールは対象外です。
完全固定バージョンにも更新候補を出すため `--bump` を使用し、メジャー更新も含みます。
通常の `check` には含めず、ネットワークを使う保守タスクとして分けています。

`.github/workflows/tool-updates.yml` が毎週月曜00:23 UTC（日本時間09:23）に実行します。
Actions の `mise tool updates` から手動実行も可能です（定期実行は main へのマージ後に有効）。
候補がある場合はジョブを失敗させ、サマリーに現在版・候補版を表示し、
`tool-updates/` の JSON と Markdown を30日間 artifact として保存します。
候補がなければ成功します。取得エラーも失敗として扱い、更新なしとは判断しません。
mise が終了コード0でも、未確認ツールを示す `Could not check ... for updates` 警告があれば
失敗させ、サマリーに確認未完了と明記します。取得できた更新候補はその場合も保存します。
通知を受け取るかどうかは個人の GitHub Actions 通知設定に従います。

この処理はバージョンやロックファイルの変更、自動PR作成、マージを行いません。
候補が見つかったら、リリースノートと公開脆弱性情報を確認し、`mise.toml` の対象バージョンを変更して
`mise lock --platform macos-arm64,macos-x64`、`mise install --locked`、`mise run check` を実行します。
配布処理への影響がある場合は `mise run test:package` も実行し、設定とロックを同じPRで更新してください。
ツールのバージョンを記載した README・開発ドキュメントも更新します。

## Runner のシミュレータ動作テスト

`mise run test:runner` は CLI をビルドし、インストール済みの iOS ランタイムから
選択した Xcode の Simulator SDK 以下で iPhone 17 Pro に対応する最新バージョンを選び、
テスト専用の iPhone 17 Pro を作成します。同じバージョンではランタイム識別子で順序を固定します。
対応ランタイムがない場合は失敗し、別機種には切り替えません。ランタイムのダウンロードは自動実行しません。

読み取り専用の `xcrun simctl list runtimes --json` が120秒で時間切れになった場合だけ、5秒待って1回再試行します。
再試行と最大追加待ち125秒を警告ログに残し、2回目の失敗はそのままテスト失敗にします。
通常のコマンドエラー・不正なJSONや、simulator作成・boot・ビルド・認証には再試行を適用しません。
`Invalid device state` は状態変更の成否やサービスの状態を確定できないため、再試行しません。

一意のセッションで `relay start` を起動し、待ち受け開始、不正・未指定トークンの401拒否、
正しいトークンのHTTP pingとCLI ping、`relay stop` を検証します。停止後は起動プロセス群、
待ち受けポート、runner.json が残っていないことと、セッションロックが解放されることを確認します。
成功・失敗とも専用シミュレータをshutdown・削除し、専用セッションディレクトリを削除します。
SIGINT・SIGTERMによるキャンセルでも同じ後片付けを行い、終了コードはそれぞれ130・143になります。
リソース作成中は所有情報を記録してからキャンセルを処理し、後片付け中の追加シグナルでは中断しません。
SIGKILLやCIホストの強制停止では後片付けを保証できません。
既存シミュレータの流用や、既存セッションの停止は行いません。

`relay stop` は Runner の停止後に行うシミュレータ停止（最大120秒）も含め、
起動プロセスの終了を最大180秒待ちます。スモークテスト側は通常停止・後片付けともに
その外側の上限を240秒とし、CLIの処理途中で打ち切らないようにしています。
`relay start --background` の起動失敗時も、同じ180秒を待ってから強制終了に進みます。

起動待ちは次の工程ごとに区切り、前工程の時間を次工程から差し引きません。

| 工程 | 上限 | 範囲 |
| --- | --- | --- |
| シミュレータ起動準備 | 960秒 | `simctl boot`（300秒）・`bootstatus`（600秒）と準備の余裕 |
| Runnerビルド | 600秒 | セッション準備完了からRunner起動まで（ビルド再利用時も同じ境界） |
| ready待ち | 330秒 | Runner起動から状態ファイル完成まで。smokeの `--ready-timeout 300` に30秒の余裕を追加 |

工程はCLIのログで判定し、同じメッセージが繰り返されても期限は延長しません。
全工程の合計にも1890秒の上限を設けます。ログが読めない場合は警告を残し、合計上限で監視します。
`environment.json` に各工程の上限を記録し、タイムアウト時はエラーに工程名を含めます。
約256.5秒で起動通知が来た過去の例を考慮し、smoke内側を300秒としています。CLIの既定値180秒は変更しません。
ランタイム問い合わせの再試行はwatchdog開始前なので、その1890秒には含めません。
準備（再試行込み635秒）・起動1890秒・認証等135秒・通常停止等275秒・異常時の後片付け500秒の
予算合計3435秒が収まるよう、CIのステップ上限を58分（3480秒）、ジョブ上限を60分とします。
ステップ外のツール準備・artifact保存にも2分の枠を残します。
各工程が完了すればすぐ次へ進みます。

通常の `check` には含めません。同じビルドディレクトリを使うため、ローカルでは
`check`・`test:package` と同時実行しないでください。CIでは26・27両系のRunnerジョブで実行します。
診断情報は実行ごとに `runner-smoke/<session>/` へ保存し、CIでは成功・失敗とも7日間artifactとして保存します。

- `start.log`・`stop.log`・`cleanup.log`: CLIの起動・停止と、必要になった場合の後片付けログ
- `build-*.log`・`runner-*.log`: このセッションのビルド・XCTest詳細ログ（作成されたものだけ回収）
- `environment.json`: Xcode・SDK、ホスト、機種、ランタイム識別子・バージョン・ビルド番号
- `timeline.jsonl`: 工程イベントのUTC時刻と実行開始からの経過秒数
- `summary.json`: 成否・エラー、boot・build・ready待ち・stop・後片付けの所要時間、収集時の警告

CLIの工程マーカーは250ミリ秒ごとに読み取るため、時刻と所要時間は観測時点の概算です。
途中で失敗した工程は所要時間が `null` となり、ビルド再利用時は `build_reused` が `true`、buildは0秒になります。
成功・失敗・キャンセル時の後片付けを試みてから詳細ログを回収するため、セッションの状態を削除してもログは残ります。
収集エラーは警告として扱い、テストの結果を変更しません。CIで実行自体がキャンセルされた場合はartifactをアップロードしません。
ほかのセッション、シンボリックリンク、認証トークンを含むrunner.jsonは回収しません。
認証トークンとして取得した値や、ログの生成トークン・Authorizationヘッダは保存前に伏せます。
画面操作・実機・署名公証は検証対象外です。

CI は iOS のスモークテストとその診断の保存の後、Xcode 27 で `RelayRunnerTV` スキームの `build-for-testing` を実行します。実行先は `generic/platform=tvOS Simulator` で、端末の作成や起動は行いません。iOS のスモークテストが失敗した場合も、ジョブがキャンセルされていなければ実行します。

## ランナーを手動で起動する

手動で起動する場合（リポジトリのルートで）:

```sh
xcodebuild build-for-testing -project Runner/RelayRunner.xcodeproj -scheme RelayRunner \
  -destination 'id=<SIM_UDID>' -derivedDataPath /tmp/relay-DerivedData-sim
TEST_RUNNER_RELAY_RUNNER_PORT=8100 xcodebuild test-without-building \
  -xctestrun /tmp/relay-DerivedData-sim/Build/Products/*.xctestrun -destination 'id=<SIM_UDID>' \
  -derivedDataPath /tmp/relay-DerivedData-sim
```

Runner のバンドル ID は `$(RELAY_BUNDLE_ID_PREFIX).RelayRunnerHost`（と `.UITests`）です。接頭辞の既定値はプロジェクトに `dev.devicerelay.$(DEVELOPMENT_TEAM:default=local:lower)` として置いてあるので、Team なし（シミュレータ）では `dev.devicerelay.local`、Xcode で Team を選ぶか `RELAY_DEVELOPMENT_TEAM=<TEAM_ID>` を渡せば `dev.devicerelay.<Team ID の小文字>` になります。別の接頭辞にするときは `RELAY_BUNDLE_ID_PREFIX=com.example.devicerelay` を xcodebuild に渡します（`relay start` は「[バンドル ID の接頭辞](device.md#バンドル-id-の接頭辞)」のとおりに決めて、毎回渡します）。実機向けに手動でビルドする例:

```sh
xcodebuild build-for-testing -project Runner/RelayRunner.xcodeproj -scheme RelayRunner \
  -destination 'id=<DEVICE_UDID>' -derivedDataPath /tmp/relay-DerivedData-device \
  -allowProvisioningUpdates RELAY_DEVELOPMENT_TEAM=<TEAM_ID>   # App ID dev.devicerelay.<team id>.RelayRunnerHost を登録します
```

（`test-without-building` にも `-derivedDataPath` を付けると、テストのログと xcresult が `~/Library/Developer/Xcode/DerivedData` ではなくそこに入ります。`relay start` はテスト実行が重ならないよう、ポートごとの `~/.relay/build/…/TestData/port-<port>` を渡します。）

xcodebuild の出力に `RELAY_RUNNER_READY port=8100 addresses=en0=…,utun3=…` が出たら待ち受け開始です。シミュレータでは `127.0.0.1` だけで待ち受けるので `addresses=lo0=127.0.0.1` になり、`http://127.0.0.1:<port>/` で接続します（Mac の LAN 側のアドレスや `[::1]` では届きません。`localhost` は `127.0.0.1` に落ちて届きます）。`TEST_RUNNER_RELAY_RUNNER_TOKEN_SHA256` を渡さずに起動した場合は、ランナーがトークンを生成して `relay-runner: RELAY_RUNNER_TOKEN_SHA256 is not set; generated token: <token>` と 1 回だけ出力します。認証なしでは待ち受けません。自分で決めたトークンを使う場合は、そのトークンの SHA-256（hex 64 文字、例: `printf %s "$TOKEN" | shasum -a 256`）を渡します。64 文字の hex でない値を渡すと、ランナーは待ち受けずに失敗します。

## 検証用のホストアプリ

`RelayRunnerTV` スキームのホストは、リモコンで選べるボタンと検索欄、横に並んだ 30 個のセル（`relay.item.0`〜`relay.item.29`、画面に入った分だけ読み込まれる）を並べた tvOS 用の画面です。`relay launch host` で開き、方向キーのあとで `source` の `hasFocus` を読みます。ボタンやセルを選ぶと `relay.status` に `Selected: <名前>`、ボタンで `select` を長押しすると `Long pressed: <名前>` と出ます。`relay focus --id relay.item.20 --direction right --select` は、セルにフォーカスがあるときに、読み込まれていないセルまで探して選びます。検索欄で `select` を押すと文字入力を試せます。以下は iOS 用のホストです。

実機で他のアプリやデータに触れずに文字入力を試せるよう、RelayRunnerHost（`<接頭辞>.RelayRunnerHost`）に入力欄とラベルを置いています。ランナーの起動時に一緒にインストールされるので、`/launch`（`relay launch host`）で前面に出して使います。`relay start` はそのバンドル ID を runner.json の `hostBundleID` に書きます。

| accessibilityIdentifier | 内容 |
| --- | --- |
| `relay.input` / `relay.input2` | 入力欄。`relay.input2` は全選択（Cmd-A）を受け付けません（`relay type --clear` の 2 段目を試す） |
| `relay.password` | パスワード欄（`isSecureTextEntry`） |
| `relay.notes` | 複数行の入力欄（`UITextView`。Return で改行が入ります） |
| `relay.text` | `relay.input` の現在の文字列（`text: …`） |
| `relay.passwordLength` | `relay.password` の文字数だけ（`password: 5 chars`）。文字列そのものは表示しません |
| `relay.submitted` | Return で確定したときの文字列と回数（`submitted #2: …`） |
| `relay.events` | 直近の編集（insert / delete / return）とハードウェアキーの押下（`press Tab` など）。新しい順。パスワード欄の編集は文字数だけ（`insert 3 chars`） |
| `relay.overlay` | 別プロセスの画面（許可のダイアログ、共有シート、写真の選択、通知のバナー）を試す画面を開く。下の表 |
| `relay.gestures` | 1 回のタップ以外の操作（ダブルタップなど）を試す画面を開く。下の表 |
| `relay.visibility` | 見えている要素・押せる要素（`relay find --onscreen` / `--hittable`）を試す画面を開く。下の表 |
| `relay.scroll` | スクロール探索を試す画面を開く。`relay.scroll.vertical` は100行の UITableView（`relay.scroll.row1` … `row100`）、`relay.scroll.horizontal` は40タイルの横の UICollectionView（`relay.scroll.tile1` … `tile40`）。`relay.scroll.status` で押した行・タイルを確認し、`relay.scroll.close` で戻る |
| `relay.stability` | 描画の静止を試す画面を開きます。下の説明。 |
| `relay.showToast` | 押すと画面の下に `relay.toast` のラベルを出し、1.5 秒後にビューから外す（`relay find --gone` を試す） |

`relay.stability` で開く画面は `relay.stable.animate` で 1.8 秒の描画だけのアニメーション、`relay.stable.load` で 1.5 秒後の表示を試せます。
`relay.stable.spin` / `relay.stable.stop` はスピナーの開始・停止、`relay.stable.push` / `relay.stable.modal` は画面遷移です。
`relay.stable.status` が `Loading` から `Loaded` に変わります。外部通信はしません。

古いホスト画面が残っている場合は、今回の `build-for-testing` で作った `RelayRunnerHost.app` を `relay install <path> --udid <UDID>` で更新してから `relay launch host` してください。

`relay.overlay` で開く画面（`OverlayViewController`）は、アプリの上に別のプロセスが描く画面での relay の振る舞いを確かめるためのものです。

| accessibilityIdentifier | 内容 |
| --- | --- |
| `relay.overlay.close` | 入力欄の画面に戻る |
| `relay.askLocation` / `relay.askNotifications` | 押した 2 秒後に位置情報 / 通知の許可を求める（ダイアログが出る前に relay のコマンドを送れる） |
| `relay.notifyLater` | 3 秒後にローカル通知を出す。アプリが前面でもバナーを出す（通知の許可が必要） |
| `relay.share` / `relay.photos` / `relay.inAppAlert` | 共有シート（`UIActivityViewController`）/ 写真の選択（`PHPickerViewController`）/ アプリ内のアラート（`UIAlertController`、比較用） |
| `relay.shiftRows` | `relay.behind*` の行を半行ぶん下げる（もう一度押すと戻す）。行の中心をダイアログのボタンに合わせるため |
| `relay.overlay.status` | 許可の状態と直近の出来事 |
| `relay.behind1` … `relay.behind8` | ダイアログが出る画面の中ほどから下を埋める横いっぱいのボタン。押された回数を label に出す（`behind3: 2`）。value は空で、`relay.askLocation` / `relay.askNotifications` の 3 秒後（ダイアログの 1 秒後）に `late` になる |

`relay.gestures` で開く画面（`GestureViewController`）は、1 回のタップ以外の操作（ダブルタップ、スライダーとピッカーの値の設定）がアプリにどう届くかを確かめるためのものです。

| accessibilityIdentifier | 内容 |
| --- | --- |
| `relay.gestures.close` | 入力欄の画面に戻る |
| `relay.drag` | 行の並べ替えと別ビューへのドロップを試す画面を開く。`drag.row.0`〜`drag.row.99` は移動しても同じ行を指す。`drag.bin` は表の外のドロップ先、`drag.result` は直近の結果（スクロールでは指を離した時の位置と減速の有無）、`drag.reset` は並びとスクロール位置を戻すボタン |
| `relay.pinch` | 独立したピンチ検証画面を開く。`relay.pinch.canvas` は認識器を付けたビュー、`relay.pinch.status` は回数・state・scale・最大同時touch数・観測した指間隔・view内の中心、`relay.pinch.close` はジェスチャー画面へ戻る |
| `relay.tapTarget` | 1 回のタップと 2 回のタップ（`numberOfTapsRequired` が 1 と 2）の `UITapGestureRecognizer` を付けたビュー。1 回の方は 2 回の方が失敗するのを待つので、ダブルタップと 2 回のタップを見分けられる |
| `relay.tapCounts` | それぞれが発火した回数（`single: 2, double: 1`） |
| `relay.tapReset` | 回数を 0 に戻す |
| `relay.animate` | 押すたびに、このボタンを薄くしたり戻したりし続けるアニメーションを始める・止める（label が `Animate: on` / `Animate: off`）。動いている間、アプリは XCUI にとってアイドルにならない（`--mode xcui` や `relay adjust` のアイドル待ちを試す） |
| `relay.slider` / `relay.steppedSlider` | スライダー。`relay.slider` は連続（0〜1、最初は 0.3）、`relay.steppedSlider` は 0.25 刻みに丸める（最初は 0.5） |
| `relay.sliderValue` | 2 つのスライダーの値（`slider: 0.30, stepped: 0.50`） |
| `relay.datePicker` | 日付のピッカー（ホイールの形。en_US、UTC、最初は 2026-06-15）。月・日・年のホイールに identifier はない |
| `relay.dateValue` | 日付のピッカーの日付（`date: 2026-06-15`） |
| `relay.picker` | 2 列のピッカー（果物 8 つと 1〜20。最初は `Banana`、`3`） |
| `relay.pickerValue` | ピッカーの選択（`picker: Banana, 3`） |

`relay.visibility` で開く画面（`VisibilityViewController`）は、ツリーにあっても見えない・押せない要素での `--onscreen` / `--hittable` の振る舞いを確かめるためのものです。

| accessibilityIdentifier | 内容 |
| --- | --- |
| `relay.visibility.close` | 入力欄の画面に戻る |
| `relay.openPlayer` | 不透明なプレイヤー（`PlayerViewController`）を、子のビューコントローラとして画面の上に重ねる。下の画面はツリーに残る |
| `relay.presentPlayer` | 同じプレイヤーを `.overFullScreen` で表示する。下の画面はツリーから外れる（比較用） |
| `relay.play` / `relay.nowPlaying` | ラベルが `Play` のボタンと `Now playing` の文字。プレイヤーにも同じラベルがある |
| `relay.covered` | ラベルが `Covered` のボタン。2 行目の右端にあり、どの向きでもプレイヤーの `relay.player.cover` のちょうど下にある |
| `relay.playCount` | 2 つの `Play` と `Covered` が押された回数（`play: 1, player: 2, covered: 0`） |
| `relay.countdown` | `Item` の下にある、ラベルが 1 秒ごとに減るボタン（`Remaining 4:59`）。押すと `Remaining 5:00` に戻る。value は押された回数（`taps: 1`）。変わるラベルを `--label-match` で選ぶ |
| `relay.pages` | 横にページを送るスクロールビュー（3 ページ）。各ページに `Page title` の文字（`relay.page1.title` …）と、ラベルが `Select` のボタン（`relay.page1.select` …）。最初は 1 ページ目だけが画面にある |
| `relay.pageStatus` | 最後に押された `Select` のページ（`selected: page 2`） |
| `relay.item1` … `relay.item100` | `Item` の文字を 10×10 に並べたもの。要素の多い画面で時間を測る |
| `relay.player.close` / `relay.player.play` / `relay.player.nowPlaying` / `relay.player.playCount` | プレイヤーの閉じるボタン、`Play`（下の画面の `Now playing` の上に重なる）、`Now playing`、押された回数 |
| `relay.player.cover` | ボタンとして読まれる `Cover` の文字（子の要素を持たないコントロール）。下の画面の `relay.covered` を覆う。タッチ前の確認は、ボタンの中の文字に当たっただけでは止めないので、覆われた点を確かめるときはこちらを使う |

許可を求めた直後に `relay tap --id relay.behind3 --value late --timeout 5` を送ると、ランナーはダイアログが出る前に対象アプリを決め、ダイアログが出た後で要素を見つけてタップします。シミュレータでは `xcrun simctl privacy <UDID> reset location <ホストのバンドル ID>` で位置情報の許可を戻せます。実機では「Allow Once」を選べば、アプリを終了したときに未決定に戻ります。

```sh
HOST=$(jq -r .hostBundleID ~/.relay/runner.json)   # 例: dev.devicerelay.local.RelayRunnerHost
curl -s -H "$AUTH" -X POST $R/launch -H 'Content-Type: application/json' -d "{\"bundleId\":\"$HOST\"}"
curl -s -H "$AUTH" -X POST $R/tap -H 'Content-Type: application/json' -d '{"element":{"identifier":"relay.input"}}'
curl -s -H "$AUTH" -X POST $R/type -H 'Content-Type: application/json' -d '{"text":"hello","keys":["return"]}'
curl -s -H "$AUTH" "$R/source" | jq -r '.tree | .. | objects | select(.identifier? == "relay.submitted") | .label'
```

iOS 27 では UIScene のライフサイクルを採用していないアプリが起動時に落ちるので、ホストアプリは `UIWindowSceneDelegate` を使います。また起動画面の設定（`UILaunchScreen`）がないと実機で 320×480 の互換モードになるので、Info.plist に生成させています。

## 画面の静止の判定方式

`POST /wait` は、アクセシビリティに出ない描画を検出するため、スクリーンショットの縮小画像を比べます。
各取得後に 0.1 秒休み、静止区間の最初の画像とのチャンネル差が 8/255 を超えると区間をやり直します。前の 1 枚との比較だけでは、ゆっくりした変化を見逃すためです。
判定には単調増加する時計を使い、画像取得中に期限を超えた場合も成功にしません。

ホストアプリで 12 回ずつ取得した比較です。時間は HTTP の往復込みで、画像は長辺 256 px の PNG です。本実装は PNG の符号化と転送を省いています。

| 方式 | 1 回の時間 | 検出結果 |
| --- | --- | --- |
| 要素ツリー | 19〜47 ms | 遅延ラベルは変わりましたが、描画だけの移動と連続スピナーは変わりませんでした。 |
| 縮小画像 | 75〜147 ms | 描画だけの移動・遅延表示・連続スピナーを検出しました。静止画面の 12 枚は同一でした。 |
| XCUI のアイドル待ちを含むタップ | 静止時 633 ms、スピナー中 379 ms | スピナー中にも返りました。描画の静止区間としては採用しません。 |

既存の文字入力などでは、アイドルを待てない画面で片側 60 秒の待ちもあります（「[文字入力の経路](design.md#文字入力の経路)」）。
アイドル待ちを再導入せず、静止判定を独立したコマンドにしました。操作に付ける `--settle` は追加していません。

上の方式比較はシミュレータで測りました。採用した方式の実機での確認結果は「[ホストアプリでの確認結果](screen.md#ホストアプリでの確認結果)」にあります。

確かめた環境: Xcode 27.2、iPhone 18 Pro シミュレータ iOS 27.2、iPhone 14 Pro 実機 iOS 26.7.3。

## セッションの実装の背景

起動時のファイルの配置と保存期間を決めた理由、古い形式の生成物を説明します。運用の手順は「[起動とセッション](sessions.md)」にあります。

### テスト実行の出力先

テスト実行の出力先をポートごとに分けると、並列起動時の xcresult の衝突を防げます。同じ `-derivedDataPath` を共有すると、同じ秒に始まるテストの xcresult 名が重なり、`Logs/Test/LogStoreManifest.plist` も同時に書き換えられるためです。

### ビルドの使用記録と保存期間

ビルドの使用記録 `relay-build-dir.json` は `DerivedData-*` の外に置くため、Xcode も Runner のソースのハッシュも読みません。

未使用のビルドを削除するまでの 30 日は、休みや別作業から戻る余裕があり、誤って消しても再ビルドで戻せる長さとして決めています。

### 古い形式の生成物

以前の relay の生成物も、現在の掃除で扱います。テスト結果は `DerivedData-*/Logs/Test` に書かれていました。使用記録のないビルドディレクトリも以前の relay が作ったものです。

以前の relay の `relay start` やその runner.json では、使用中のビルドディレクトリを特定できない場合があります。現在の保護規則と削除の条件は「[ビルドディレクトリ](sessions.md#ビルドディレクトリ)」を参照してください。

## 実機のバンドル ID の判定

`relay start` は、使い回す DerivedData の記録 `relay-runner-build.json` にある前回の接頭辞と比較します。
ソースの変化より先に接頭辞の変化を調べます。ビルドの記録は「[ランナーの版](setup.md#ランナーの版ソースのハッシュ)」を参照してください。
利用者向けの動きは「[接頭辞を変えたとき](device.md#接頭辞を変えたとき)」にあります。

## Runner のビルドの背景

Runner のソースのハッシュと、ランナーが返す版の作り方を説明します。
利用者向けの動きは「[ランナーの版（ソースのハッシュ）](setup.md#ランナーの版ソースのハッシュ)」を参照してください。

### ソースのハッシュの計算

ランナーのソースのハッシュは、対象ファイルのパスと内容をパスの順に SHA-256 にかけて求めます。列挙の順には依りません。

| 対象 | ファイル |
| --- | --- |
| Runner | `Runner/` 以下のすべてのファイルです。プロジェクト、スキーム、ランナーのソース、`Info.plist` などを含みます。 |
| CLI との共有ファイル | プロジェクトが `../Sources/Relay/Shared/*.swift` として参照するファイルです。 |

共有ファイルは、`relay runner install` がコピーするものと同じです。
Xcode の利用者ごとの状態 `xcuserdata` と、`.DS_Store` などの隠しファイルは含めません。
`relay runner install` したコピーは元のチェックアウトと同じファイルなので、同じハッシュになります。

### ランナーの版の埋め込み

ランナーが返す版は、ビルド設定から UI テストバンドルの Info.plist に埋め込みます。

| ビルド設定 | 値 |
| --- | --- |
| `RELAY_RUNNER_VERSION=<relay のバージョン>` | relay のバージョンです。 |
| `RELAY_RUNNER_SOURCE_HASH=<ハッシュ>` | ソースのハッシュです。 |

`Runner/RelayRunnerUITests/Info.plist` の値を、自動生成の Info.plist に足します。
ランナーは自分のバンドルから読みます。起動時の環境変数ではないので、ビルドしたものを表します。

### 古いランナーの生存確認

`/ping` のない古いソースから作ったランナーでは、`relay start` は `/health` で生存を確認します。
`/ping` が `404` になるので警告を出し、それ以後の確認先を切り替えます。

`/ping` より前に `relay install`（今の `relay runner install`）したコピーなどが該当します。
`relay start` は、そのコピーが古いことも知らせます。

このときは `409` も生存扱いにします。そのため、利用者のリクエストが `409` になることがあります。

## 録画の実装の背景

`relay record` は、Mac 側で録画プロセスを動かします。
利用者向けの操作と待ち時間は「[録画（relay record）](cli.md#録画relay-record)」を参照してください。

### 実機のキャプチャデバイスと再試行

実機の録画は、QuickTime Player と同じ仕組みを使います。
CoreMediaIO の `kCMIOHardwarePropertyAllowScreenCaptureDevices` で画面のキャプチャを許可すると、USB 接続の端末の画面が Mac のキャプチャデバイスとして現れます。

その映像を AVFoundation で H.264 に書き出します。`simctl` も `devicectl` も実機の録画を持たないためです。

キャプチャデバイスは `devicectl` と同じ端末の名前を持ちますが、UDID は持たないので、名前で対応付けます。
完全一致を優先し、なければ大文字小文字・アクセント記号・アポストロフィや引用符の種類を無視して比べ直します。`’` と `'` などが該当します。

画面が 1 つも現れなければ、新しいプロセスでもう一度だけ試します。
別の録画（QuickTime Player を含む）がキャプチャを止めてから 2.5 秒ほどの間に探し始めたプロセスは、その後いくら待っても画面が見えず、新しいプロセスなら見えるためです。

### シミュレータと出力先の事前確認

`record start` は、シミュレータが boot していることを先に確かめます。
simctl は shutdown 中のシミュレータでも開始を報告し、空のファイルを作るためです。

出力先のファイルの有無は relay が録画を始める前に判定し、simctl には常に `--force` を渡します。
simctl に任せると、エラーは録画を始めようとした後に simctl のログの中に出るためです。

### 録画プロセスと状態ファイル

シミュレータはホストの `simctl io recordVideo`、実機は `relay record supervise` が録画します。
状態を `~/.relay/recording-<port>.json` に保存します。パーミッションは 0600 で、runner.json と同じ書き方です。

| 記録するもの | 内容 |
| --- | --- |
| プロセス | PID と起動時刻 |
| 録画 | 保存先、UDID、開始時刻、ポート、ログ、シミュレータか実機か |

PID だけでなく、起動時刻と実行ファイル名・引数も一致したときだけ録画中とみなします。
シミュレータは simctl の recordVideo、実機は relay の record supervise です。PID が再利用されても誤りません。

切り離した内部用のプロセス `relay record supervise` が、自動停止までの時間を数えます。
シミュレータなら simctl に SIGINT を送り、実機なら自分で書き出しを終えます。

## ログとクラッシュ記録の実装の背景

`relay logs` と `relay crashes` は、ランナーの HTTP API を使わず、CLI の側で `simctl`・`devicectl`・`log` を呼びます。
ランナーが busy のときや、`relay stop` の後（`--udid`）にも調べられるようにするためです。利用者向けの説明は「[ログとクラッシュ記録（relay logs / relay crashes）](cli.md#ログとクラッシュ記録relay-logs--relay-crashes)」にあります。

### ログの読み方

`log` の出力は、ファイルにもメモリにも溜めず、1 行ずつ読んで正規化します（`LogProcess.stream`、`LogCollector`）。
シミュレータ全体の `log show --style ndjson` は 2 分で約 37 MB（約 2.4 万行）あり、生の出力に上限を掛けると数分しか読めないためです。
上限の 64 MiB は、relay が出す JSON の大きさに掛けます。

`Shell` は stdout と stderr を混ぜ、終わるまで出力を溜めるため使いません。stderr は末尾だけを失敗の理由に使います。
`log` の stderr には、成功しても `getpwuid_r did not find a match for uid …` が出ます。理由からはこの行を除きます。

| `log` の行 | 扱い |
| --- | --- |
| `eventType` が `logEvent` | `entries` の 1 行にします。 |
| ほかの `eventType`（`activityCreateEvent` など） | 数だけを `skippedEvents` に入れます。 |
| `log show` の最後の `{"count":…,"finished":1}` | 読み飛ばします。 |
| `log stream` の最初の `Filtering the log data using …` と空行 | stderr に回します。 |
| それ以外（JSON でない行など） | 飛ばさずに `logs_unavailable` で失敗します。 |

### アプリの絞り込み

`--bundle-id` は、`log` に `process == "<実行ファイル名>"` を渡し、relay が `processImageUUID` を比べて絞ります。
UUID は、`simctl get_app_container` で得た `.app` の実行ファイルの LC_UUID です（`MachO.uuids`）。

`processImagePath` の完全一致で絞らないのは、同じ UUID の実行ファイルを入れ直すと、過去のログが最初のパスを記録し続けたためです。
`log stream` は今のパスを出しましたが、`log show` は前のコンテナのパスを出し、今のパスでは 0 件でした。

`processImageUUID == "<UUID>"` の predicate も試しましたが、一致する行がありませんでした。
`process ==` だけでは、同じ名前の別のアプリと前のビルドの行が混ざるため、UUID も比べます。

### 実機とクラッシュ記録

実機のログは `log collect --device-udid` が要りますが、一般のユーザーでは終了コード 77 で `Must be admin to run 'collect' command` でした。
relay は sudo も認証ダイアログも出さず、`logs_permission_denied` と、自分で実行するコマンドを返します。

実機のクラッシュ記録は、`devicectl` の一覧にプロセス名もバンドル ID も発生時刻もありません。
本文を開くと、ほかのアプリの記録まで端末から取り出すことになるため、一覧はメタデータだけにし、保存は `--name` の 1 件に限ります。

シミュレータの記録は Mac 全体のフォルダーにあるので、`procPath` の `/CoreSimulator/Devices/<UDID>/` で対象を選びます。
`procPath` のホームの部分は `/Users/USER/` のように伏せられていることがあるため、パス全体では比べません。

確かめた環境: iPhone 18 Pro シミュレータ（iOS 27.2）と USB 接続の iPhone 14 Pro（iOS 26.7.1）、macOS 27.2.1、Xcode 27.2。

## 文書の書き方

README と `docs/` を書くときの決まりです。`skills/` は配布物なので、この決まりでは書き直しません（下の「skills との関係」）。

### 文書の分け方

| 読み手 | 文書 |
| --- | --- |
| 初めて使う人 | README、setup.md、device.md |
| 使っている人 | sessions.md、cli.md、http-api.md、elements.md、screen.md |
| 困っている人 | limitations.md |
| 作る人 | development.md、design.md、private-api.md |
| 以前の版から更新する人 | CHANGELOG.md |

- 1 つの事実は 1 か所に書きます。ほかの文書では 1 文の要約と、その節へのリンクにとどめます。
- 制約は、その機能を説明する節に書きます。limitations.md は、症状から各節を引く索引にします。
- 実装の理由と以前の版での動きは、作る人向けの文書に書きます。更新するときに利用者が直す必要がある変更（破壊的な変更、移行の注意）は CHANGELOG.md に書きます。使う人向けの文書には「何ができるか・何が起きるか・どうするか」を書きます。

### 節の書き方

- 各節は、その節だけを読んでもわかるように書きます。ほかの文書のリンクから、節に直接来る人がいるためです。
- 節の最初の 1 文で、何ができるか、または何が起きるかを書きます。続けて、条件と手順・対処を書きます。
- 確かめた環境と計測値は、節の最後に「確かめた環境: …」の 1 行でまとめます。多いときだけ `<details>` に入れます。
- 長い節（目安 3,000 文字以上）は `###` で分けます。

### 文の書き方

- です・ます調で書きます。用語は既存の文書に合わせます（前面アプリ、要素セレクタ、busy など）。
- 1 つの箇条書きには 1 つの話題を書きます。理由と結果、条件と例外は、同じ項目にまとめてかまいません。
- 1 つの箇条書き・段落の目安は 160 文字以内です。200 文字を超えたら分けます。
- 括弧は 1 段までにします。括弧の中の補足が長くなったら、別の文にします。
- 値の並び（待ち時間、終了コードなど）は表にします。表のセルは 1 文にします。
- 書く事実は、確かめたものだけにします。確かめていないことは「確かめていません」と明記します。

### 書き直すとき・節を移すとき

- 大きく書き直す PR や節を移す PR では、元の事実と新しい場所の対応表を作り、落ちた事実や意味の変わった文がないかを確かめます。意図して削った事実は、PR に理由を書きます。
- 見出しを変えたり節を移したりしたら、`#` 付きのリンク元を直します（`grep -rn "<文書名>.md#" README* docs skills`）。
- README.md（英語）と README.ja.md は、同じ PR で中身を揃えます。

### skills との関係

- `skills/device-relay/` は `relay skill` で配布する、エージェント向けの英語の文書です。MarkdownだけのPRではCLI・Runnerを省略し、配布パッケージを検査します（「[文書だけを変更するPRのCI](#文書だけを変更するprのci)」）。
- docs と内容が重なるのは意図したものです。docs を直しても、skills の説明は変えません。
- skills の中には、docs の場所をファイル名と節名で書いた所があります（例: `"バックグラウンドで動かす" in docs/sessions.md`）。docs の節を移したり見出しを変えたりしたら、その書き方だけを直します（`grep -rn "docs/" skills`）。
- skills の説明を変えるときは別の PR にし、`SKILL.md` が 8,192 バイト以下であることを確かめます（「[エージェントスキル](cli.md#エージェントスキル)」）。

## リリースの手順

Release は `xcode-27` ランナー上で Xcode 27.2（27B52、2026-11-08 時点の最新安定版）を
`DEVELOPER_DIR` で明示的に選択します。開始時にバージョンとビルド番号を照合し、
存在しない場合や一致しない場合は失敗します。ランナーの既定 Xcode や beta にフォールバックしません。
テスト・各アーキテクチャのビルド・公証まで同じ設定を継承します。
macOS の最低対応バージョンは引き続き `Package.swift` の macOS 26 です。

Xcode を更新するときは [Apple のリリース情報](https://developer.apple.com/news/releases/) と
[ランナーの搭載ツール](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)を確認し、
`release.yml` の `DEVELOPER_DIR`、バージョン・ビルド番号の照合条件、
`ci.yml` の27系の選択ステップと、この文書を一緒に更新してください。

1. `Sources/Relay/Setup/RunnerInstall.swift` の `RelayVersion.current` を上げて、main にマージします。
2. マージしたコミットにタグ `vX.Y.Z`（`RelayVersion.current` と同じ）を付けて push します。

```sh
git checkout main && git pull
git tag v0.13.0
git push origin v0.13.0
```

3. GitHub の Actions でそのタグの実行を開き、「Review deployments」から `release` environment を承認します。承認するまでジョブは始まりません。

タグの push で `.github/workflows/release.yml` が動きます。タグと `RelayVersion.current` が違えば失敗し、同じなら次の順に進みます。どこかで失敗すると、以降は実行されず Release は作られません。

1. `swift test`
2. 証明書と API キーを一時的な keychain とファイルに取り込む（`$RUNNER_TEMP` の下）
3. arm64 と x86_64 をビルドして署名する（Hardened Runtime、secure timestamp。`scripts/package.sh --build-only`）
4. 両方のバイナリを 1 回の提出で公証する（`scripts/notarize.sh`。Accepted でなければ失敗）
5. keychain と API キーを削除する（`if: always()` なので、失敗したときも実行）
6. tarball に固める（`scripts/package.sh --pack-only`）
7. tarball と `.sha256` を添付した GitHub Release を作る（リリースノートは自動生成）

Hardened Runtime で entitlements は要りません。tarball や単体の Mach-O には公証のチケットを staple できないので、macOS はオンラインで確認します。

手元で同じ tarball を作るには `scripts/dist.sh`（`mise run dist`）、または `scripts/package.sh <version> <arm64|x86_64>` を使います。出力先は `dist/` です。バイナリは作業ツリーから、ほかのファイルは `git archive` で HEAD からとるので、未コミットの変更があると警告します。シークレットは要らず、署名も公証もされません（`RELAY_CODESIGN_IDENTITY` を設定すると署名だけします）。

### Intel Mac（x86_64）

x86_64 のパッケージは、Xcode 26 のサポートをやめるときに外します。macOS 26 が Intel Mac で動く最後の macOS なので、Intel Mac で relay を使えるのは macOS 26 と Xcode 26 の組み合わせが中心になるためです。

- 今は、リリースの arm64 の Mac で x86_64 をクロスビルドして配布しています。CI と Release は x86_64 をビルドするだけで、Intel Mac で起動して確かめてはいません。
- 外すときに直すもの: `.github/workflows/release.yml` と `scripts/package.sh` の x86_64、`mise.lock` の `macos-x64`、README の要件と手動インストールの `ARCH`、この節と「[インストールと更新](setup.md#インストールと更新)」のファイル名、CHANGELOG（mise の github backend や手動で x86_64 を入れている人への案内）。
- Runner は手元の Mac の Xcode でビルドするので、配布物の x86_64 とは別です。Intel のシミュレータ向けにビルドできるかを CI で確かめ続けるかも、そのときに決めます。

### シークレット

`release` environment に置きます。リポジトリのファイルに署名 ID の名前や Team ID を書かないでください。ワークフローは keychain の中の「Developer ID Application」の ID を実行時に探し、SHA-1 ハッシュで指定します。

| シークレット | 内容 |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | Developer ID Application 証明書と秘密鍵の `.p12` を base64 にしたもの |
| `DEVELOPER_ID_P12_PASSWORD` | その `.p12` のパスワード |
| `NOTARY_KEY_P8_BASE64` | App Store Connect API キー（`.p8`）を base64 にしたもの |
| `NOTARY_KEY_ID` | その API キーの Key ID |
| `NOTARY_ISSUER_ID` | App Store Connect の Issuer ID |

### 証明書と API キーの更新

**証明書**（期限切れ、または漏えいしたとき）:

1. Apple Developer の Certificates で Developer ID Application 証明書を作り、キーチェーンアクセスで秘密鍵ごと `.p12` に書き出します。`.p12` には証明書を 1 つだけ入れます（有効な Developer ID Application の ID が 1 つでないとワークフローは失敗します）。
2. シークレットを更新します。`gh` はプロンプトで値を受け取るので、シェルの履歴に残りません。

   ```sh
   base64 -i developer-id.p12 | gh secret set DEVELOPER_ID_P12_BASE64 --env release
   gh secret set DEVELOPER_ID_P12_PASSWORD --env release
   ```

3. 手元の `.p12` を削除します。

secure timestamp 付きで署名したバイナリは、証明書が期限切れになっても動きます。失効（revoke）すると配布済みのバイナリも動かなくなることがあるので、漏えいしたとき以外は失効させないでください。

**API キー**:

1. App Store Connect の「ユーザとアクセス」>「統合」で Team Key を作ります（アクセス権は Developer）。`.p8` をダウンロードできるのは 1 回だけです。
2. シークレットを更新します。

   ```sh
   base64 -i AuthKey_XXXXXXXXXX.p8 | gh secret set NOTARY_KEY_P8_BASE64 --env release
   gh secret set NOTARY_KEY_ID --env release
   gh secret set NOTARY_ISSUER_ID --env release
   ```

3. 次のリリースで動くことを確かめてから、古いキーを失効させ、手元の `.p8` を削除します。

### 署名や公証が失敗したとき

Release は作られていないので、利用者への影響はありません。失敗の内容はジョブのログで確かめます。公証が Accepted でなければ、Apple のログ（`notarytool log`）も出力されます。

- **Apple 側の問題やタイムアウト（`In Progress` のまま 30 分）**: 同じタグのままジョブを「Re-run jobs」します。再実行にも承認が要ります。
- **修正が要るとき**: 修正を main にマージしてから、タグを削除して付け直します。`RelayVersion.current` はそのままです。

  ```sh
  git push origin :refs/tags/v0.13.0
  git tag -d v0.13.0
  git checkout main && git pull
  git tag v0.13.0
  git push origin v0.13.0
  ```

### tarball の名前と配置を変えるとき

`mise use github:yuta24/device-relay` がオプションなしで動くのは、次の形に依存しています。変えるときは mise で確かめ直してください。

- **asset の名前**: mise の github backend は、名前の OS（`macos`）とアーキテクチャ（`arm64`、`x86_64`）で asset を選びます。`.sha256` は選ばれず、mise は同じ名前に `.sha256` を付けたファイルを Release からダウンロードし、その中から asset の名前の行を探して検証します。名前が違うと照合する行が見つからないので、中のファイル名は asset の名前そのままにします（`dist/` などを付けない）。
- **配置**: トップレベルがディレクトリ 1 つだけのアーカイブは mise がその 1 段を取り除くので、`bin/` がインストール先の直下に来て PATH に入ります。
- **`bin/` と `Runner/` の位置関係**: relay は実行ファイルの親をたどって `Runner/` を探します（`RunnerProject.resolve`）。
- **共有ソース**: Runner のプロジェクトは `../Sources/Relay/Shared/*.swift` を参照するので、`scripts/package.sh` は `project.pbxproj` から読んだファイルも同梱します。`Runner/` だけではビルドできません。
