# Daymark Study v1

拡張子は `.daymark-study.json`、文字コードは UTF-8 です。[JSON Schema](study-import.schema.json) と [サンプル](examples/organic-chemistry.daymark-study.json) を利用できます。入力は 1.5 MiB、1 回 1,500 枚までです。

| 項目 | 内容 |
| --- | --- |
| `format` | `daymark.study` |
| `version` | `1` |
| `deck.title` | 単語帳名。`subject`、`folder`、`unit`、`description`、`tags` は任意 |
| `cards[].type` | `basic`、`choice`、`cloze` |
| `cards[].front` と `back` | 問題と解答。`needsReview: true` の場合だけ解答に `null` を指定できる |
| `choices` | 4択用の異なる4つの選択肢。正解を1つだけ含める |
| `acceptedAnswers` | 任意の許容解答 |
| `explanation` と `hint` | 任意の解説とヒント |
| `source.page` と `source.number` | 任意のページ番号と出題番号 |
| `tags`、`favorite`、`needsReview` | 任意の分類、スター、保留フラグ |

穴埋めでは `front` に `____` を1つ置きます。数式は `\\(E=mc^2\\)`、`\\[E=mc^2\\]`、または `$$ E=mc^2 $$` を使用できます。JSON 中ではバックスラッシュを2つにしてください。カードの表示はローカルで行い、HTML やコードを実行しません。

JSON Schema に加え、取り込み時に選択肢と正解の一致、重複、空欄の個数を確認します。破損したカードはカード番号付きで表示します。確認を終えたカードを登録する前に、重複候補を含めるか選べます。

一般的な JSON では配列か `{"cards":[…]}` を利用できます。`question` / `answer` または `term` / `definition` を問題と解答に割り当てます。JSON を Markdown のコードブロックに囲んだ回答も貼り付けられます。CSV・TSV では先頭行を「問題」「解答」「解説」などにすると列を自動で割り当てます。

プロンプトには、アプリに同梱した同じ JSON Schema と各カード形式の例を含めます。外部ツールは認証情報、アカウントID、内部レコードIDを生成する必要がありません。
# Modular Workspace のインポート

Daymark Study v1 のJSON、CSV、TSV、Markdownのコードブロック、クリップボード、ファイル選択、ドラッグ＆ドロップを扱えます。ファイルは最大12件、合計1.5 MiB、最大1,500カードまでです。複数ファイルは同じ単語帳にまとめます。Androidの共有メニューからは、JSON・CSV・TSVを1ファイルずつプレビューに送れます。

既存の単語帳への更新は明示的に選択します。元資料のページと問題番号、または完全一致する問題文で1枚に特定できたカードだけを差分の更新対象にします。問題や解答が変わるカードは、履歴を保持して進捗を維持するか、履歴を残したまま進捗をリセットするかをプレビューで選択できます。インポート完了画面で取り消しができます。保存後に変更・復習があったカードは保護します。

予定と暗記を一括で登録する場合は、別形式の `daymark.plan` v1 を使います。 `records` には `task`、`submission`、`deadline`、`event`、`exam`、`lesson` を最大200件指定できます。時刻にはタイムゾーン付きISO 8601を使い、終日の予定は `allDay: true` と日付を指定します。省略可能な `study` は既存のDaymark Study v1、 `examDate` はその単語帳に対する試験計画の日付です。登録前に全件をプレビューし、すでに取り込んだ同じ内容は重複登録しません。 [サンプル](examples/modular-workspace-plan.json)

有料AIサービスの設定や自動送信はありません。対応するAIが生成したJSONや表を取り込みます。OpenAI、Gemini、Claude、OpenAI互換API、Ollamaを将来つなぐ場合は、生成元と認可をインポート処理から分離し、現在と同じ検証とプレビューを通す設計です。
