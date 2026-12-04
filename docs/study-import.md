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
