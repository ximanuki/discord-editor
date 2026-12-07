# Android 正規表現の監査と再発防止

Android 版（`android/core` と `android/app`）で使っているすべての正規表現を洗い出し、Android 実機（ART）で拒否されるフラグや、デスクトップ JVM と実機で結果が変わる書き方がないかを確かめた記録です。あわせて、過去の起動時クラッシュを再び起こさないためのテストの仕組みをまとめます。

## 1. 過去のクラッシュ

| 項目 | 内容 |
| --- | --- |
| 症状 | Android 実機でアプリを起動した直後にクラッシュする。 |
| 原因 | `LinkFormatter` の初期化時に、マスクドリンクの正規表現を `Pattern.UNICODE_CHARACTER_CLASS` フラグ付きでコンパイルしていた。 |
| 仕組み | Android の ART は `java.util.regex.Pattern` を ICU4C の正規表現エンジンで実装している。ICU は `UNICODE_CHARACTER_CLASS`、`CANON_EQ`、埋め込みフラグ `(?U)` を受け付けず、`Pattern.compile` が `IllegalArgumentException` を投げる。`LinkFormatter` は `object` なので、例外はクラスの静的初期化で起き、最初にリンクを判定した時点（起動直後の画面描画）でアプリが落ちた。 |
| 修正 | フラグを外し、URL を Unicode の空白で止める目的は `[^\s\p{Z})]` のように `\p{Z}` を明示して実現した（`LineFormatter.kt` の `maskedLinkPattern`）。 |

### テストで見つからなかった理由

| テスト | 正規表現エンジン | 結果 |
| --- | --- | --- |
| macOS（Swift Testing） | `NSRegularExpression`（ICU だが Swift 側のコードは別物） | Android のコードを実行しない |
| `:core` の JUnit | デスクトップ JVM（OpenJDK の `java.util.regex`） | `UNICODE_CHARACTER_CLASS` を受け付けるので成功 |
| `:app` の Robolectric | デスクトップ JVM（Robolectric は Android の API を JVM 上で再現するが、`java.util.regex` は OpenJDK のものをそのまま使う） | 同じく成功 |
| Android 実機 | ART + ICU4C | 起動時にクラッシュ |

つまり、JVM 上のテストはどれだけ増やしても「ICU が拒否するフラグ」を例外として再現できません。そこで、エンジンの挙動に頼らず、**フラグそのものが存在しないこと**を 3 つの層で確かめます（第 4 節）。

## 2. 全件の洗い出し（2026-12-08 時点）

対象: `android/core/src/main` と `android/app/src/main` のすべての `.kt` / `.java`。`Pattern.compile`、`Regex(`、`RegexOption`、`toRegex`、`toPattern` を検索し、`:core` 7 箇所・`:app` 6 箇所の計 13 箇所を確認しました。今回の監査で新しく正規表現を追加したコードはありません（`compactOffset` は関数内にあった既存の正規表現をフィールドへ移したものです）。

### `:core`（7 箇所）

| # | ファイル:行 | 保持クラス.フィールド | パターン | フラグ | 安全な理由 |
| --- | --- | --- | --- | --- | --- |
| 1 | `core/.../LineFormatter.kt:215` | `LinkFormatter.webUrl` | `^([hH][tT][tT][pP][sS]?)://([^/?#\s\p{Z}]+)(.*)$` | なし | 監査で `(?i)` を大文字小文字の明示に置き換え、`\s` の隣に `\p{Z}` を足した（第 3 節）。 |
| 2 | `core/.../LineFormatter.kt:218` | `LinkFormatter.maskedLinkPattern` | `\[([^\[\]\n]*)\]\((<?https?://[^\s\p{Z})]+>?)\)` | なし | 過去にクラッシュした箇所。フラグを外し、`\p{Z}` を明示済み。 |
| 3 | `core/.../Ansi.kt:91` | `AnsiParser.sgrPattern` | `\u001B\[[0-9;]*m` | なし | ASCII の文字クラスのみ。 |
| 4 | `core/.../Ansi.kt:92` | `AnsiParser.sgrParamsPattern` | `\u001B\[([0-9;]*)m` | なし | 同上。 |
| 5 | `core/.../MarkdownParser.kt:520` | `TimestampTag.tagPattern` | `<t:-?[0-9]+(?::[tTdDfFR])?>` | なし | 数字は `[0-9]` で ASCII に限定。 |
| 6 | `core/.../Library.kt:235` | `LibraryCodec.isoDate` | `^[0-9]{4}-[0-9]{2}-…(Z\|[+-][0-9]{2}:?[0-9]{2})$` | なし | 監査で `\d` を `[0-9]` に置き換えた（第 3 節）。 |
| 7 | `core/.../Library.kt:237` | `LibraryCodec.compactOffset` | `([+-][0-9]{2})([0-9]{2})$` | なし | 監査で関数内の一時的な `Regex(...)` をフィールドへ移し（反射テストの対象にするため）、`\d` を `[0-9]` に置き換えた。 |

### `:app`（6 箇所、すべて `ui/EditorSyntax.kt` の `EditorSyntaxTransformation`）

| # | 行 | フィールド | パターン | フラグ | 安全な理由 |
| --- | --- | --- | --- | --- | --- |
| 8 | 27 | `inlineMarkers` | `\*\*\*\|\*\*\|__\|~~\|\|\|\|(?<![\\*\p{L}\p{N}_])\*(?=[^\s\p{Z}])\|(?<=[^\s\p{Z}])\*(?![*\p{L}\p{N}_])\|`+` | なし | 後読みは固定長。監査で `\S` を `[^\s\p{Z}]` に置き換えた（第 3 節）。 |
| 9 | 28 | `linePrefix` | `(?m)^(?:(?:>>> \|> )?(?:#{1,3} \|-# \|- \|\* \|[0-9]{1,9}\. )\|>>> \|> )` | 埋め込み `(?m)` | `MULTILINE` は ICU が対応。監査で `\d` を `[0-9]` に置き換えた。 |
| 10 | 29 | `timestampTag` | `<t:(-?[0-9]+)(?::[tTdDfFR])?>` | なし | ASCII のみ。 |
| 11 | 30 | `linkTail` | `\]\((<?https?://[^\s\p{Z})]+>?)\)` | なし | `maskedLinkPattern` と同じ終端規則。 |
| 12 | 31 | `fence` | `(?m)^```[\p{L}\p{N}_+-]*$` | 埋め込み `(?m)` | `\p{L}` / `\p{N}` は ICU と JVM で同じ意味。 |
| 13 | 32 | `sgrTail` | `\[[0-9;]*m` | なし | ASCII のみ。 |

正規表現ではない文字列処理（`split(";")`、`split("\n")`、`replace("\r\n", "\n")` など）は Kotlin の文字列リテラル版で、正規表現エンジンを通りません。

## 3. フラグ以外の互換性の差と、今回の修正

ICU と OpenJDK は、フラグを付けなくても一部の書き方の意味が違います。クラッシュはしませんが、テスト（JVM）と実機で結果が変わるため、どちらでも同じ意味になる書き方に揃えました。

| 書き方 | OpenJDK（テスト） | ICU（実機） | 対応 |
| --- | --- | --- | --- |
| `\d` | ASCII の `[0-9]` | Unicode の 10 進数字すべて（例: アラビア・インド数字） | `[0-9]` に置き換え（#6, #7, #9）。Swift 版のパーサーと同じ ASCII 数字に揃う。 |
| `\s` / `\S` | `[ \t\n\x0B\f\r]` | `[\t\n\f\r\p{Z}]`（全角空白 `U+3000` などを含む） | 空白の判定に `\p{Z}` を明示（#1, #8）。#2・#11 は既に `[^\s\p{Z})]`。 |
| `(?i)` | ASCII だけを大文字小文字無視 | Unicode の大文字小文字を無視（`ſ` が `s` に一致するなど） | `[hH][tT][tT][pP][sS]?` に置き換え（#1）。 |

意味の差として残るのは、`\s` が垂直タブ（`\x0B`）を含むかどうかだけです（JVM は含み、ICU は含まない）。マスクドリンクの URL 中に垂直タブが入ることは実用上ないため、変更していません。

ICU 上での実行結果は、この監査では実機・エミュレーターで確認していません。上の表は ICU の仕様に基づく整理で、修正後の書き方はどちらの解釈でも同じ文字集合になります。

## 4. 再発防止の 3 層

| 層 | テスト | 確かめること |
| --- | --- | --- |
| 1. 実行経路 | `AndroidRegexCompatibilityTest.mainActivityLaunchExercisesLinkFormatterAndSyntaxWithoutCrash`（`:app`・Robolectric） | `ActivityScenario.launch(MainActivity::class.java)` で実際の起動経路を通し、日本語ラベル・全角空白・`<https://…>` 形式のリンク・ANSI ブロック・日時タグを含む本文を入力して、`EditorController.formattingState` → `FormattingEngine.state` → `LinkFormatter`（`maskedLinkPattern` / `links()` / `isWebUrl()`）→ `EditorSyntaxTransformation.filter` まで例外なく通ること。 |
| 2. 実行時の反射検査 | `AndroidRegexCompatibilityTest.allCompiledCoreAndAppPatternsRejectAndroidArtUnsupportedFlags`（`:app`・Robolectric） | テストのクラスパス上にある `com.ximanuki.discordeditor` の全クラスから、型が `java.util.regex.Pattern` / `kotlin.text.Regex` のフィールドを自動で探し、コンパイル済みの値について `flags() and (UNICODE_CHARACTER_CLASS or CANON_EQ) == 0`、`Regex.options` に `CANON_EQ` がないこと、パターン文字列に `(?U)` や `(?iU)` などの埋め込みフラグがないことを確かめる。`LinkFormatter`・`AnsiParser`・`TimestampTag`・`LibraryCodec`・`EditorSyntaxTransformation` が必ず見つかること、13 個以上見つかることも確かめるので、探索が空振りしても気づける。 |
| 3. 静的スキャン | `AndroidRegexCompatibilityTest.androidMainSourcesContainNoArtIncompatibleRegexFlags`（`:app`）と `LineAndBlockTest` の `no ICU-incompatible regex flags remain in Android main sources`（`:core`） | `core/src/main` と `app/src/main` の全 `.kt` / `.java` の各行に、`UNICODE_CHARACTER_CLASS`、`CANON_EQ`、`RegexOption.CANON_EQ`、および `\(\?[idmsuxa-zA-Z-]*U` に一致する埋め込みフラグ（`(?U)`・`(?iU)`・`(?mU)`・`(?U-i)` など）が 0 件であること。コメントも対象にするため、main ソースのコメントではフラグ名を直接書かない。 |

層 1 は「起動して触ったら落ちないか」、層 2 は「実際にコンパイルされた正規表現にフラグがないか」（文字列連結や定数経由で組み立てたフラグも捕まえる）、層 3 は「ソースにそもそも書かれていないか」（関数内の一時的な正規表現や、まだ実行されていないコードも捕まえる）を受け持ちます。検出用の正規表現そのものが正しく働くことは、`embeddedFlagDetectorFindsCombinedInlineFlags`（`:app`）と `embedded Unicode flag detector catches combined inline flags`（`:core`）で確かめています。

すべて `./gradlew :core:test :app:testDebugUnitTest` に含まれ、`.github/workflows/ci.yml` の Android ジョブで毎回実行されます。

## 5. 新しく正規表現を書くときの決まり

- `Pattern.compile` / `Regex(...)` にフラグを渡さない。どうしても必要なら、ICU が対応する `CASE_INSENSITIVE`・`MULTILINE`・`DOTALL`・`COMMENTS` などに限る。
- 数字は `[0-9]`、空白は `\s` に `\p{Z}` を添える（または明示的な文字クラスにする）。Unicode の文字や数字が必要なら `\p{L}` / `\p{N}` を使う（`[\p{L}\p{N}_]` など）。
- 正規表現は関数内で毎回作らず、`object` か クラスのフィールドに置く（反射テストの対象になり、性能面でも有利）。
- 実機での最終確認が必要な変更では、APK をエミュレーターか実機に入れて起動し、リンクを含む文章を入力して確かめる。
