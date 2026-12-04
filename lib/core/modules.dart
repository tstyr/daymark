import 'record.dart';

enum ModuleId {
  core,
  planning,
  habits,
  focus,
  notes,
  study,
  statistics,
  integrations,
  extensions;

  bool get required => this == core;
}

ModuleId moduleForKind(Kind kind) => switch (kind) {
  Kind.task || Kind.project || Kind.event || Kind.deadline => ModuleId.planning,
  Kind.habit || Kind.habitLog => ModuleId.habits,
  Kind.timerPreset || Kind.ambientPreset => ModuleId.focus,
  Kind.note => ModuleId.notes,
  Kind.studyDeck ||
  Kind.studyCard ||
  Kind.studyCardState ||
  Kind.studyReview ||
  Kind.studySession ||
  Kind.studyPlan => ModuleId.study,
  _ => ModuleId.core,
};

class ModulePreferences {
  const ModulePreferences(this.record);

  final Record record;

  bool enabled(ModuleId module) =>
      module.required ||
      !record.strings('disabledModules').contains(module.name);

  Record setEnabled(ModuleId module, bool enabled) {
    if (module.required) return record;
    final all = record.strings('disabledModules').toSet();
    enabled ? all.remove(module.name) : all.add(module.name);
    return record.change({'disabledModules': all.toList()});
  }
}
