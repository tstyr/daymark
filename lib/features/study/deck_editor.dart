import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import 'study_data.dart';
import 'study_import.dart';
import 'local_media.dart';

Future<Record?> editStudyDeck(
  BuildContext context,
  Workspace workspace, [
  Record? original,
]) async {
  final fields = <String, TextEditingController>{
    for (final entry in {
      'title': '',
      'subject': '',
      'folder': '',
      'unit': '',
      'tags': '',
      'description': '',
      'exam': '',
      'dailyNew': '20',
      'dailyReview': '100',
    }.entries)
      entry.key: TextEditingController(
        text: entry.key == 'tags'
            ? original?.strings('tags').join(', ') ?? ''
            : original?.data[entry.key]?.toString() ?? entry.value,
      ),
  };
  var deadline = original?.string('studyDeadlineId') ?? '';
  var note = original?.string('studyNoteId') ?? '';
  String? problem;
  workspace.load([Kind.note]);
  try {
    final saved = await editor<Record>(
      context,
      StatefulBuilder(
        builder: (context, update) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Text(
                original == null
                    ? context.l('単語帳を作成', 'New deck')
                    : context.l('単語帳を編集', 'Edit deck'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final (i, labels) in const [
                ('名前', 'Title'),
                ('教科', 'Subject'),
                ('フォルダー', 'Folder'),
                ('単元', 'Unit'),
                ('タグ（カンマ区切り）', 'Tags (comma separated)'),
                ('説明', 'Description'),
                ('試験日（YYYY-MM-DD）', 'Exam date (YYYY-MM-DD)'),
                ('1日の新規上限', 'Daily new limit'),
                ('1日の復習上限', 'Daily review limit'),
              ].indexed)
                TextField(
                  controller: fields.values.elementAt(i),
                  autofocus: i == 0,
                  maxLength: i == 0 ? 220 : null,
                  keyboardType: i > 6
                      ? TextInputType.number
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: context.l(labels.$1, labels.$2),
                  ),
                ),
              DropdownButtonFormField<String>(
                initialValue: workspace.get(deadline)?.deleted == false
                    ? deadline
                    : '',
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.l('締切と関連付け', 'Linked deadline'),
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(context.l('なし', 'None')),
                  ),
                  for (final item in workspace.rows(Kind.deadline))
                    DropdownMenuItem(value: item.id, child: Text(item.title)),
                ],
                onChanged: (value) => deadline = value ?? '',
              ),
              DropdownButtonFormField<String>(
                initialValue: workspace.get(note)?.deleted == false ? note : '',
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.l('ノートと関連付け', 'Linked note'),
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(context.l('なし', 'None')),
                  ),
                  for (final item in workspace.rows(Kind.note))
                    DropdownMenuItem(value: item.id, child: Text(item.title)),
                ],
                onChanged: (value) => note = value ?? '',
              ),
              if (problem != null)
                Text(
                  problem!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  final values = {
                    for (final field in fields.entries)
                      field.key: field.value.text.trim(),
                  };
                  final date = DateTime.tryParse(values['exam']!);
                  final newLimit = int.tryParse(values['dailyNew']!);
                  final reviewLimit = int.tryParse(values['dailyReview']!);
                  if (values['title']!.isEmpty ||
                      values['title']!.runes.length > 220 ||
                      (values['exam']!.isNotEmpty &&
                          (date == null || dayKey(date) != values['exam'])) ||
                      newLimit == null ||
                      newLimit < 0 ||
                      newLimit > 1500 ||
                      reviewLimit == null ||
                      reviewLimit < 0 ||
                      reviewLimit > 1500) {
                    update(
                      () => problem = context.l(
                        '名前、日付、1日あたりの上限を確認してください',
                        'Check the title, date and daily limits',
                      ),
                    );
                    return;
                  }
                  Navigator.pop(
                    context,
                    (original ?? Record.create(Kind.studyDeck, {})).change({
                      for (final key in [
                        'title',
                        'subject',
                        'folder',
                        'unit',
                        'description',
                        'exam',
                      ])
                        key: values[key],
                      'tags': values['tags']!
                          .split(RegExp('[,、]'))
                          .map((v) => v.trim())
                          .where((v) => v.isNotEmpty)
                          .take(40)
                          .toList(),
                      'dailyNew': newLimit,
                      'dailyReview': reviewLimit,
                      'studyDeadlineId': deadline,
                      'studyNoteId': note,
                    }),
                  );
                },
                child: Text(context.l('保存', 'Save')),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved != null) await workspace.save(saved, basedOnEditorVersion: true);
    return saved;
  } finally {
    for (final controller in fields.values) {
      controller.dispose();
    }
  }
}

Future<void> editStudyCard(
  BuildContext context,
  Workspace workspace,
  Record deck, {
  Record? original,
  String front = '',
  bool continuous = false,
}) async {
  final originalSource = original?.data['source'] as Map? ?? {};
  final controllers = <String, TextEditingController>{
    for (final key in ['front', 'back', 'explanation', 'hint'])
      key: TextEditingController(
        text: original?.string(key) ?? (key == 'front' ? front : ''),
      ),
    for (final key in ['acceptedAnswers', 'choices', 'tags'])
      key: TextEditingController(text: original?.strings(key).join('\n') ?? ''),
    for (final key in ['page', 'number'])
      key: TextEditingController(text: originalSource[key]?.toString() ?? ''),
  };
  String type = original?.string('type', 'basic') ?? 'basic';
  bool review = original?.flag('needsReview') ?? false;
  bool favorite = original?.flag('favorite') ?? false;
  bool more = continuous;
  String? issue;
  try {
    final outcome = await editor<Map<String, dynamic>>(
      context,
      StatefulBuilder(
        builder: (context, update) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Text(
                original == null
                    ? context.l('カードを作成', 'New card')
                    : context.l('カードを編集', 'Edit card'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              DropdownButtonFormField<String>(
                initialValue: type,
                items: [
                  for (final (i, key) in studyTypes.indexed)
                    DropdownMenuItem(
                      value: key,
                      child: Text(
                        [
                          context.l('一問一答', 'Basic'),
                          context.l('4択', 'Choice'),
                          context.l('穴埋め', 'Cloze'),
                        ][i],
                      ),
                    ),
                ],
                onChanged: (value) => update(() => type = value!),
              ),
              for (final (key, ja, en) in const [
                ('front', '問題', 'Question'),
                ('back', '解答', 'Answer'),
                ('explanation', '解説', 'Explanation'),
                ('hint', 'ヒント', 'Hint'),
                (
                  'acceptedAnswers',
                  '別解（改行区切り）',
                  'Accepted answers (one per line)',
                ),
                ('choices', '選択肢（1行ずつ）', 'Choices (one per line)'),
                ('tags', 'タグ（改行区切り）', 'Tags (one per line)'),
                ('page', 'ページ番号', 'Page number'),
                ('number', '出題番号', 'Question number'),
              ])
                if (key != 'choices' || type == 'choice')
                  TextField(
                    controller: controllers[key],
                    autofocus: key == 'front',
                    minLines: 1,
                    maxLines: (key == 'choices' || key == 'explanation')
                        ? 5
                        : 3,
                    decoration: InputDecoration(labelText: context.l(ja, en)),
                  ),
              SwitchListTile(
                title: Text(context.l('確認が必要', 'Needs review')),
                value: review,
                onChanged: (v) => update(() => review = v),
              ),
              SwitchListTile(
                title: Text(context.l('お気に入り', 'Favorite')),
                value: favorite,
                onChanged: (v) => update(() => favorite = v),
              ),
              if (original == null)
                SwitchListTile(
                  title: Text(context.l('続けて入力', 'Add another')),
                  value: more,
                  onChanged: (v) => update(() => more = v),
                ),
              if (original != null && !workspace.demo)
                StudyMedia(workspace, original.id, editable: true),
              if (issue != null)
                Text(
                  issue!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton(
                onPressed: () {
                  List<String> lines(String key) => controllers[key]!.text
                      .split('\n')
                      .map((v) => v.trim())
                      .where((v) => v.isNotEmpty)
                      .toList();
                  final page = controllers['page']!.text.trim();
                  try {
                    final value = normalizeStudyCard({
                      'type': type,
                      'needsReview': review,
                      'favorite': favorite,
                      for (final key in [
                        'front',
                        'back',
                        'explanation',
                        'hint',
                      ])
                        key: controllers[key]!.text,
                      'acceptedAnswers': lines('acceptedAnswers'),
                      if (type == 'choice') 'choices': lines('choices'),
                      'tags': lines('tags'),
                      'source': {
                        'page': page.isEmpty
                            ? null
                            : int.tryParse(page) ?? page,
                        'number': controllers['number']!.text,
                      },
                    });
                    Navigator.pop(context, value);
                  } on FormatException catch (error) {
                    update(() => issue = error.message);
                  }
                },
                child: Text(context.l('保存', 'Save')),
              ),
            ],
          ),
        ),
      ),
    );
    if (outcome == null) return;
    final record =
        original ??
        Record.create(Kind.studyCard, {
          'position': StudyLibrary(workspace).cardsOf(deck).length,
        });
    await workspace.save(
      record.change({
        ...outcome,
        'title': studyTitle(outcome['front'] as String),
        'studyDeckId': deck.id,
        'choices': outcome['choices'],
        'source': outcome['source'],
        'favorite': favorite,
      }),
      basedOnEditorVersion: true,
    );
    if (more && original == null && context.mounted) {
      await editStudyCard(context, workspace, deck, continuous: true);
    }
  } finally {
    for (final controller in controllers.values) {
      controller.dispose();
    }
  }
}

Future<void> exportStudyDeck(Record deck, List<Record> cards) async {
  final exported = {
    'format': studyFormat,
    'version': studyVersion,
    'deck': {
      for (final key in [
        'title',
        'subject',
        'description',
        'folder',
        'unit',
        'tags',
      ])
        if (deck.data[key] != null) key: deck.data[key],
    },
    'cards': [for (final card in cards) normalizeStudyCard(card.data)],
  };
  final safeName = deck.title.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  await FilePicker.saveFile(
    fileName: '$safeName.daymark-study.json',
    mimeType: 'application/json',
    bytes: utf8.encode(const JsonEncoder.withIndent('  ').convert(exported)),
  );
}

class StudyCardTable extends StatefulWidget {
  const StudyCardTable(this.workspace, this.deck, this.cards, {super.key});
  final Workspace workspace;
  final Record deck;
  final List<Record> cards;
  @override
  State<StudyCardTable> createState() => _StudyCardTableState();
}

class _StudyCardTableState extends State<StudyCardTable> {
  final edits = <String, Map<String, dynamic>>{};
  final selected = <String>{};
  final paste = TextEditingController();
  String? issue;
  bool saving = false;

  @override
  void dispose() {
    paste.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (saving) return;
    setState(() {
      issue = null;
      saving = true;
    });
    try {
      final changed = <Record>[];
      for (final (index, card) in widget.cards.indexed) {
        final fields = edits[card.id];
        if (fields == null) continue;
        Map<String, dynamic> value;
        try {
          value = normalizeStudyCard({...card.data, ...fields});
        } on FormatException catch (error) {
          throw FormatException('#${index + 1}: ${error.message}');
        }
        changed.add(
          card.change({
            ...value,
            'title': studyTitle(value['front'] as String),
          }),
        );
      }
      final append = paste.text.trim().isEmpty
          ? null
          : parseStudyImport(paste.text);
      if (append != null && append.rows.any((item) => item.error != null)) {
        final invalid = append.rows.firstWhere((row) => row.error != null);
        throw FormatException('#${invalid.number}: ${invalid.error}');
      }
      final total = widget.cards.length;
      final combined = <Record>[...changed];
      for (final (i, row)
          in (append?.rows ?? const <StudyImportRow>[]).indexed) {
        combined.add(
          Record.create(Kind.studyCard, {
            ...row.fields,
            'title': studyTitle(row.fields['front'] as String),
            'studyDeckId': widget.deck.id,
            'position': total + i,
          }),
        );
      }
      await widget.workspace.saveMany(combined, basedOnEditorVersion: true);
      if (mounted) Navigator.pop(context);
    } on FormatException catch (error) {
      if (mounted) setState(() => issue = error.message);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.l('カードの一括編集', 'Bulk card editor')),
      actions: [
        TextButton(
          onPressed: saving ? null : _save,
          child: Text(context.l('保存', 'Save')),
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: paste,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: context.l(
                '複数行を貼り付け（問題 ⇥ 解答 ⇥ 解説）',
                'Paste rows (question ⇥ answer ⇥ explanation)',
              ),
            ),
          ),
        ),
        if (issue != null)
          Text(
            issue!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: widget.cards.length,
            itemBuilder: (context, index) {
              final card = widget.cards[index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Checkbox(
                      value: selected.contains(card.id),
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          selected.add(card.id);
                        } else {
                          selected.remove(card.id);
                        }
                      }),
                    ),
                    Text('${index + 1}'),
                    for (final (key, ja, en) in const [
                      ('front', '問題', 'Question'),
                      ('back', '解答', 'Answer'),
                      ('explanation', '解説', 'Explanation'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: TextFormField(
                            initialValue:
                                edits[card.id]?[key]?.toString() ??
                                card.string(key),
                            decoration: InputDecoration(
                              labelText: context.l(ja, en),
                            ),
                            onChanged: (value) =>
                                edits.putIfAbsent(card.id, () => {})[key] =
                                    value,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        if (selected.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context, selected.toSet()),
            child: Text(
              context.l(
                '${selected.length} 枚を選択して戻る',
                'Use ${selected.length} selected cards',
              ),
            ),
          ),
      ],
    ),
  );
}
