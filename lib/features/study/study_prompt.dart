import 'dart:convert';

const studyPresets = [
  ('英単語帳をそのままカード化', 'Extract vocabulary from a word list', false, 'basic'),
  ('英熟語をカード化', 'Extract English phrases and idioms', false, 'basic'),
  (
    '英文と日本語訳をカード化',
    'Extract English and Japanese sentence pairs',
    false,
    'basic',
  ),
  ('問題集を一問一答に変換', 'Extract workbook questions and answers', false, 'basic'),
  ('教科書から重要事項を抽出', 'Extract key facts from a textbook', false, 'basic'),
  ('テスト範囲から確認問題を作成', 'Generate questions for a test', true, 'choice'),
  ('英文の穴埋め問題を作成', 'Generate English cloze exercises', true, 'cloze'),
  ('化学式・反応式をカード化', 'Extract chemical formulas and reactions', false, 'basic'),
  ('化学の暗記事項を抽出', 'Extract chemistry facts', false, 'basic'),
  ('数学の公式・解法を整理', 'Extract formulas and worked methods', false, 'basic'),
  ('数学の演習問題を作成', 'Generate math practice exercises', true, 'basic'),
  ('地理・歴史の暗記事項を整理', 'Extract geography and history facts', false, 'basic'),
  ('苦手分野の類題を作成', 'Generate exercises for weak topics', true, 'basic'),
  (
    '問題と解答をそのまま取り込む',
    'Transcribe existing questions and answers',
    false,
    'basic',
  ),
];

const _example = {
  'format': 'daymark.study',
  'version': 1,
  'deck': {'title': 'Sample', 'subject': 'Chemistry'},
  'cards': [
    {
      'type': 'basic',
      'front': 'Which gas has the formula O₂?',
      'back': 'Oxygen',
      'source': {'page': 12, 'number': '1'},
      'needsReview': false,
    },
    {
      'type': 'choice',
      'front': 'Which symbol denotes sodium?',
      'back': 'Na',
      'choices': ['Mg', 'Na', 'K', 'Ca'],
      'needsReview': false,
    },
    {
      'type': 'cloze',
      'front': 'The sun rises in the ____.',
      'back': 'east',
      'acceptedAnswers': ['east'],
      'needsReview': false,
    },
  ],
};

String studyPrompt({
  required String schema,
  required bool japanese,
  required bool generate,
  required Map<String, Object> preferences,
}) {
  final instruction = japanese
      ? '''
添付の画像、PDF、テキストを読み、Daymark Study v1 の JSON を作成してください。
${generate ? '新規問題作成モード。指定された資料と範囲から、解答を確認できる問題を作成してください。' : '忠実な抽出モード。指定範囲の問題と解答を元資料に従って保持し、追加、改変、省略を避けてください。'}
問題と解答を分け、可能なら元資料のページと問題番号を記録してください。数式、化学式、Unicode、記号を正確に残してください。
読めない内容を推測しないでください。不確かなカードは needsReview を true にし、解答が不明なら back は null にしてください。
4択の選択肢には異なる4つの項目を入れ、正解を1つにしてください。穴埋めの空欄は ____ を1箇所だけ使ってください。
重複や欠落とJSONの構文を確認し、認証情報と内部IDを含めないでください。
ファイル名の末尾は .daymark-study.json とし、ファイルを作れない場合は完全なJSONを出力してください。'''
      : '''
Read the attached images, PDF or text and produce Daymark Study v1 JSON.
${generate ? 'Generate verifiable questions within the requested material and scope.' : 'Extract the original questions and answers faithfully. Preserve their scope, wording and order, without adding or omitting material.'}
Separate problems from answers. Keep source page and question numbers when known. Preserve notation, formulas, symbols and Unicode accurately.
Mark uncertain cards with needsReview=true and set back=null when the answer is unknown. Do not invent unreadable material.
Each choice card contains four different options with exactly one correct answer. Use one ____ marker for each cloze card.
Check for missing or duplicate questions and validate the JSON. Omit credentials and internal IDs.
Return a .daymark-study.json file, or the complete JSON if file output is unavailable.''';
  const pretty = JsonEncoder.withIndent('  ');
  return '$instruction\n\n${pretty.convert(preferences)}\n\nJSON Schema\n$schema\n\nExample\n${pretty.convert(_example)}';
}
