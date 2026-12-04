import 'dart:convert';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import 'study_data.dart';
import 'study_import.dart';
import 'study_prompt.dart';

class StudyImportView extends StatefulWidget {
  const StudyImportView(
    this.workspace, {
    super.key,
    this.initialDeck,
    this.material = '',
  });
  final Workspace workspace;
  final Record? initialDeck;
  final String material;

  @override
  State<StudyImportView> createState() => _StudyImportViewState();
}

class _StudyImportViewState extends State<StudyImportView> {
  final source = TextEditingController();
  final title = TextEditingController();
  final fields = <String, TextEditingController>{
    for (final key in [
      'subject',
      'material',
      'difficulty',
      'pages',
      'questions',
      'count',
      'extra',
    ])
      key: TextEditingController(),
  };
  final edited = <int, StudyImportRow>{};
  final columns = <String, int>{};
  StudyImport? parsed;
  Record? result;
  int preset = 0, imported = 0;
  bool busy = false,
      keepDuplicates = false,
      includeReview = true,
      dragging = false;
  bool explanations = true, hints = true, alternatives = true, order = true;
  bool? generation;
  String? target, problem, language, format, schema;
  List<String> header = [];

  @override
  void initState() {
    super.initState();
    target = widget.initialDeck?.id;
    fields['extra']!.text = widget.material;
    rootBundle.loadString('docs/study-import.schema.json').then((value) {
      if (mounted) setState(() => schema = value);
    });
  }

  @override
  void dispose() {
    source.dispose();
    title.dispose();
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _copy() async {
    final definition = schema;
    if (definition == null) return;
    final entry = studyPresets[preset];
    final prompt = studyPrompt(
      schema: definition,
      japanese: context.ja,
      generate: generation ?? entry.$3,
      preferences: {
        'preset': context.ja ? entry.$1 : entry.$2,
        'type': format ?? entry.$4,
        'language': language ?? (context.ja ? 'ja' : 'en'),
        for (final field in fields.entries)
          if (field.value.text.trim().isNotEmpty)
            field.key: field.value.text.trim(),
        'explanations': explanations,
        'hints': hints,
        'acceptedAnswers': alternatives,
        'preserveOrder': order,
      },
    );
    try {
      await Clipboard.setData(ClipboardData(text: prompt));
    } catch (_) {
      if (!mounted) return;
      await editor<void>(
        context,
        SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel(context.l('プロンプト', 'Study prompt')),
              SelectableText(prompt),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.l('閉じる', 'Close')),
              ),
            ],
          ),
        ),
      );
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l('プロンプトをコピーしました', 'Prompt copied'))),
      );
    }
  }

  Future<void> _setFile(
    String name,
    Future<List<int>> Function() read,
    int? length,
  ) async {
    if (length == null ||
        length > studyMaxBytes ||
        !RegExp(
          r'\.(json|csv|tsv|txt|md)$',
          caseSensitive: false,
        ).hasMatch(name)) {
      setState(
        () => problem = context.l(
          'JSON・CSV・TSV・テキストは 1.5 MiB までです',
          'Select JSON, CSV, TSV or text up to 1.5 MiB',
        ),
      );
      return;
    }
    try {
      final text = utf8.decode(await read());
      if (!mounted) return;
      source.text = text;
      columns.clear();
      await _preview();
    } catch (_) {
      if (mounted) {
        setState(
          () => problem = context.l(
            'UTF-8 ファイルを読み込めません',
            'Could not read the UTF-8 file',
          ),
        );
      }
    }
  }

  Future<void> _pick() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json', 'csv', 'tsv', 'txt', 'md'],
      );
      if (!mounted || file == null) return;
      final length = await file.length();
      if (mounted) await _setFile(file.name, file.readAsBytes, length);
    } catch (_) {
      if (mounted) {
        setState(
          () => problem = context.l('ファイルを選択できません', 'Could not select a file'),
        );
      }
    }
  }

  Future<void> _preview() async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
      parsed = null;
      edited.clear();
    });
    try {
      final input = source.text;
      final mapping = Map<String, int>.of(columns);
      final batch = await compute(_parseImport, (input, mapping));
      if (!mounted) return;
      final text = studyPayloadSource(input);
      final isTable = !['{', '[', '\x60\x60\x60'].any(text.startsWith);
      setState(() {
        parsed = batch;
        title.text = batch.deck['title'] as String? ?? '';
        header = isTable ? studyTable(text).firstOrNull ?? [] : [];
        if (columns.isEmpty && header.isNotEmpty) {
          final auto = studyColumns(header);
          columns.addAll(
            auto.isEmpty ? {'front': 0, 'back': 1, 'explanation': 2} : auto,
          );
        }
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => problem = error.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    final data = parsed;
    if (data == null || busy) return;
    final library = StudyLibrary(widget.workspace);
    final existing = target == null ? null : widget.workspace.get(target!);
    final deckTitle = title.text.trim();
    if (existing == null &&
        (deckTitle.isEmpty || deckTitle.runes.length > 220)) {
      setState(
        () => problem = context.l(
          '単語帳名を入力してください（220文字まで）',
          'Enter a deck title up to 220 characters',
        ),
      );
      return;
    }
    final deck =
        existing ??
        Record.create(Kind.studyDeck, {
          ...data.deck,
          'title': deckTitle,
          'dailyNew': 20,
          'dailyReview': 100,
        });
    final preview = _current;
    final rows = preview.where(
      (row) =>
          row.error == null &&
          (includeReview || row.fields['needsReview'] != true),
    );
    if (rows.isEmpty) {
      setState(
        () => problem = context.l(
          '取り込めるカードがありません',
          'No cards are ready to import',
        ),
      );
      return;
    }
    final invalid = preview.where((row) => row.error != null).length;
    if (invalid > 0) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.l('エラーのあるカードを除外', 'Skip invalid cards')),
          content: Text(
            context.l(
              '$invalid 枚にエラーがあります。修正するか、有効なカードだけを取り込めます。',
              '$invalid cards have errors. You can fix them or import only valid cards.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l('修正に戻る', 'Go back to edit')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.l('有効なカードのみ取り込む', 'Import valid cards')),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
    }
    setState(() => busy = true);
    try {
      final count = await library.importRows(
        deck,
        rows.map((row) => row.fields),
        keepDuplicates: keepDuplicates,
      );
      if (!mounted) return;
      setState(() {
        imported = count;
        if (count > 0) {
          result = deck;
        } else {
          problem = context.l(
            '追加できるカードがありません。重複の設定を確認してください。',
            'No cards added. Check the duplicate handling option.',
          );
        }
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<StudyImportRow> get _current => [
    for (final row in parsed?.rows ?? const <StudyImportRow>[])
      edited[row.number] ?? row,
  ];

  Future<void> _edit(StudyImportRow row) async {
    final inputs = [
      for (final key in ['front', 'back', 'explanation'])
        TextEditingController(text: row.fields[key]?.toString() ?? ''),
    ];
    var review = row.fields['needsReview'] == true;
    try {
      final next = await editor<StudyImportRow>(
        context,
        StatefulBuilder(
          builder: (context, update) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, label) in [
                  context.l('問題', 'Question'),
                  context.l('解答', 'Answer'),
                  context.l('解説', 'Explanation'),
                ].indexed)
                  TextField(
                    controller: inputs[i],
                    minLines: 1,
                    maxLines: 4,
                    decoration: InputDecoration(labelText: label),
                  ),
                SwitchListTile(
                  value: review,
                  onChanged: (value) => update(() => review = value),
                  title: Text(context.l('確認が必要', 'Needs review')),
                ),
                FilledButton(
                  onPressed: () {
                    final values = {
                      ...row.fields,
                      'front': inputs[0].text,
                      'back': inputs[1].text,
                      'explanation': inputs[2].text,
                      'needsReview': review,
                    };
                    try {
                      Navigator.pop(
                        context,
                        StudyImportRow(row.number, normalizeStudyCard(values)),
                      );
                    } on FormatException catch (error) {
                      Navigator.pop(
                        context,
                        StudyImportRow(row.number, values, error.message),
                      );
                    }
                  },
                  child: Text(context.l('反映', 'Apply')),
                ),
              ],
            ),
          ),
        ),
      );
      if (mounted && next != null) setState(() => edited[row.number] = next);
    } finally {
      for (final input in inputs) {
        input.dispose();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = StudyLibrary(widget.workspace);
    final rows = _current;
    final issues = rows.where((row) => row.error != null).length;
    final review = rows
        .where((row) => row.fields['needsReview'] == true)
        .length;
    final seen =
        library.cards[target]
            ?.map((row) => studyFingerprint(row.data))
            .toSet() ??
        <String>{};
    final duplicates = rows
        .where(
          (row) => row.error == null && !seen.add(studyFingerprint(row.fields)),
        )
        .length;
    final complete = result;
    return Scaffold(
      appBar: AppBar(title: Text(context.l('AI インポート', 'AI import'))),
      body: complete != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.l(
                      '$imported 枚を取り込みました',
                      'Imported $imported cards',
                    ),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, (complete, true)),
                    child: Text(context.l('学習を始める', 'Start studying')),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, (complete, false)),
                    child: Text(context.l('単語帳を開く', 'Open deck')),
                  ),
                ],
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.all(20),
                      sliver: SliverList.list(
                        children: [
                          if (parsed == null) ...[
                            DropdownButtonFormField<int>(
                              initialValue: preset,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: context.l('教材と問題形式', 'Template'),
                              ),
                              items: [
                                for (final (i, e) in studyPresets.indexed)
                                  DropdownMenuItem(
                                    value: i,
                                    child: Text(context.ja ? e.$1 : e.$2),
                                  ),
                              ],
                              onChanged: (value) => setState(() {
                                preset = value!;
                                format = null;
                                generation = null;
                              }),
                            ),
                            ExpansionTile(
                              title: Text(
                                context.l('プロンプトの詳細', 'Prompt options'),
                              ),
                              children: [
                                DropdownButtonFormField<bool>(
                                  initialValue:
                                      generation ?? studyPresets[preset].$3,
                                  items: [
                                    DropdownMenuItem(
                                      value: false,
                                      child: Text(
                                        context.l(
                                          '忠実な抽出',
                                          'Faithful extraction',
                                        ),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: true,
                                      child: Text(
                                        context.l(
                                          '新規問題の生成',
                                          'Generate new questions',
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => generation = v),
                                ),
                                DropdownButtonFormField<String>(
                                  initialValue:
                                      format ?? studyPresets[preset].$4,
                                  decoration: InputDecoration(
                                    labelText: context.l('出力形式', 'Card type'),
                                  ),
                                  items: [
                                    for (final type in studyTypes)
                                      DropdownMenuItem(
                                        value: type,
                                        child: Text(type),
                                      ),
                                  ],
                                  onChanged: (v) => setState(() => format = v),
                                ),
                                DropdownButtonFormField<String>(
                                  initialValue:
                                      language ?? (context.ja ? 'ja' : 'en'),
                                  decoration: InputDecoration(
                                    labelText: context.l(
                                      '出力言語',
                                      'Output language',
                                    ),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'ja',
                                      child: Text('日本語'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'en',
                                      child: Text('English'),
                                    ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => language = v),
                                ),
                                for (final (i, labels) in const [
                                  ('教科', 'Subject'),
                                  ('教材の種類', 'Material'),
                                  ('難易度', 'Difficulty'),
                                  ('対象ページ', 'Pages'),
                                  ('対象問題番号', 'Question numbers'),
                                  ('問題数', 'Card count'),
                                  ('追加指示', 'Additional instructions'),
                                ].indexed)
                                  TextField(
                                    controller: fields.values.elementAt(i),
                                    keyboardType: i == 5
                                        ? TextInputType.number
                                        : TextInputType.text,
                                    decoration: InputDecoration(
                                      labelText: context.l(
                                        labels.$1,
                                        labels.$2,
                                      ),
                                    ),
                                  ),
                                for (final (i, labels) in const [
                                  ('解説', 'Explanations'),
                                  ('ヒント', 'Hints'),
                                  ('許容解答', 'Accepted answers'),
                                  ('元資料の順序', 'Original order'),
                                ].indexed)
                                  SwitchListTile(
                                    title: Text(
                                      context.l(labels.$1, labels.$2),
                                    ),
                                    value: [
                                      explanations,
                                      hints,
                                      alternatives,
                                      order,
                                    ][i],
                                    onChanged: (value) => setState(() {
                                      switch (i) {
                                        case 0:
                                          explanations = value;
                                        case 1:
                                          hints = value;
                                        case 2:
                                          alternatives = value;
                                        case 3:
                                          order = value;
                                      }
                                    }),
                                  ),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: schema == null ? null : _copy,
                                  icon: const Icon(Icons.copy),
                                  label: Text(
                                    context.l('プロンプトをコピー', 'Copy prompt'),
                                  ),
                                ),
                                for (final (name, url) in const [
                                  ('ChatGPT', 'https://chatgpt.com/'),
                                  ('Gemini', 'https://gemini.google.com/'),
                                  ('Claude', 'https://claude.ai/'),
                                ])
                                  TextButton(
                                    onPressed: () => launchUrl(
                                      Uri.parse(url),
                                      mode: LaunchMode.externalApplication,
                                    ),
                                    child: Text(name),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            DropTarget(
                              onDragEntered: (_) =>
                                  setState(() => dragging = true),
                              onDragExited: (_) =>
                                  setState(() => dragging = false),
                              onDragDone: (details) async {
                                setState(() => dragging = false);
                                final file = details.files.firstOrNull;
                                if (file != null) {
                                  final length = await file.length();
                                  if (mounted) {
                                    await _setFile(
                                      file.name,
                                      file.readAsBytes,
                                      length,
                                    );
                                  }
                                }
                              },
                              child: Group(
                                color: dragging
                                    ? context.colors.selection
                                    : null,
                                padding: const EdgeInsets.all(12),
                                child: TextField(
                                  controller: source,
                                  minLines: 5,
                                  maxLines: 12,
                                  decoration: InputDecoration(
                                    labelText: context.l(
                                      'AI の出力・CSV・TSV を貼り付け',
                                      'Paste AI output, CSV or TSV',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: busy ? null : _pick,
                                  icon: const Icon(Icons.upload_file),
                                  label: Text(
                                    context.l('ファイルを選ぶ', 'Choose file'),
                                  ),
                                ),
                                FilledButton(
                                  onPressed: busy
                                      ? null
                                      : () {
                                          columns.clear();
                                          _preview();
                                        },
                                  child: Text(context.l('内容を確認', 'Preview')),
                                ),
                              ],
                            ),
                          ] else ...[
                            DropdownButtonFormField<String>(
                              initialValue: target ?? '',
                              decoration: InputDecoration(
                                labelText: context.l('取り込み先', 'Destination'),
                              ),
                              items: [
                                DropdownMenuItem(
                                  value: '',
                                  child: Text(context.l('新しい単語帳', 'New deck')),
                                ),
                                for (final deck in library.decks.where(
                                  (deck) =>
                                      !deck.flag('archived') ||
                                      deck.id == target,
                                ))
                                  DropdownMenuItem(
                                    value: deck.id,
                                    child: Text(deck.title),
                                  ),
                              ],
                              onChanged: (value) => setState(
                                () => target = value == '' ? null : value,
                              ),
                            ),
                            if (target == null)
                              TextField(
                                controller: title,
                                maxLength: 220,
                                decoration: InputDecoration(
                                  labelText: context.l('単語帳名', 'Deck title'),
                                ),
                              ),
                            if (header.isNotEmpty)
                              ExpansionTile(
                                title: Text(
                                  context.l('CSV・TSV の列割り当て', 'Column mapping'),
                                ),
                                children: [
                                  for (final (key, ja, en) in const [
                                    ('front', '問題', 'Question'),
                                    ('back', '解答', 'Answer'),
                                    ('explanation', '解説', 'Explanation'),
                                    ('hint', 'ヒント', 'Hint'),
                                  ])
                                    DropdownButtonFormField<int>(
                                      initialValue:
                                          (columns[key] ?? -1) >= header.length
                                          ? -1
                                          : columns[key] ?? -1,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        labelText: context.l(ja, en),
                                      ),
                                      items: [
                                        DropdownMenuItem(
                                          value: -1,
                                          child: Text(
                                            context.l('未選択', 'Unmapped'),
                                          ),
                                        ),
                                        for (final (index, label)
                                            in header.indexed)
                                          DropdownMenuItem(
                                            value: index,
                                            child: Text(
                                              '${index + 1} · $label',
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                      ],
                                      onChanged: (value) => setState(
                                        () => columns[key] = value ?? -1,
                                      ),
                                    ),
                                  TextButton(
                                    onPressed: busy ? null : _preview,
                                    child: Text(
                                      context.l('割り当てを反映', 'Apply mapping'),
                                    ),
                                  ),
                                ],
                              ),
                            Text(
                              context.l(
                                '${rows.length} 枚 · 正常 ${rows.length - issues} · 重複候補 $duplicates · エラー $issues · 要確認 $review',
                                '${rows.length} total · ${rows.length - issues} valid · $duplicates duplicates · $issues errors · $review to review',
                              ),
                            ),
                            SwitchListTile(
                              title: Text(
                                context.l('重複を残す', 'Keep duplicates'),
                              ),
                              value: keepDuplicates,
                              onChanged: (v) =>
                                  setState(() => keepDuplicates = v),
                            ),
                            SwitchListTile(
                              title: Text(
                                context.l(
                                  '要確認のカードを保留して登録',
                                  'Keep cards needing review out of study',
                                ),
                              ),
                              value: includeReview,
                              onChanged: (v) =>
                                  setState(() => includeReview = v),
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton(
                                  onPressed: () => setState(() {
                                    parsed = null;
                                    problem = null;
                                  }),
                                  child: Text(context.l('入力に戻る', 'Edit input')),
                                ),
                                FilledButton(
                                  onPressed: busy ? null : _save,
                                  child: Text(
                                    context.l('取り込む', 'Import cards'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (problem != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                problem!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          if (busy) const LinearProgressIndicator(),
                        ],
                      ),
                    ),
                    if (parsed != null)
                      SliverList.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          return ListTile(
                            leading: Text('#${row.number}'),
                            title: Text(
                              row.fields['front']?.toString() ??
                                  context.l('問題がありません', 'Missing question'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                if (row.error != null) row.error!,
                                row.fields['back']?.toString() ?? '',
                              ].join('\n'),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.edit_outlined),
                            onTap: () => _edit(row),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

StudyImport _parseImport((String, Map<String, int>) data) =>
    parseStudyImport(data.$1, columns: data.$2.isEmpty ? null : data.$2);
