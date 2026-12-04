import '../../core/record.dart';

enum StudyRating { again, hard, good, easy }

class StudyProgress {
  const StudyProgress({
    this.due,
    this.interval = 0,
    this.reviews = 0,
    this.correct = 0,
    this.lapses = 0,
  });

  final DateTime? due;
  final int interval, reviews, correct, lapses;
  bool get mastered => interval >= 14;
  bool get difficult =>
      lapses > 0 && (interval < 7 || correct * 4 < reviews * 3);

  StudyProgress rate(StudyRating rating, DateTime at, {bool exam = false}) {
    final days = switch (rating) {
      StudyRating.again => 0,
      StudyRating.hard => (interval * 1.2).round().clamp(1, 365),
      StudyRating.good => (interval * 2).clamp(2, 365),
      StudyRating.easy => (interval * 3).clamp(4, 365),
    };
    final delay = days == 0
        ? const Duration(minutes: 10)
        : Duration(days: exam ? days.clamp(1, 3) : days);
    return StudyProgress(
      due: at.add(delay),
      interval: days,
      reviews: reviews + 1,
      correct: correct + (rating == StudyRating.again ? 0 : 1),
      lapses: lapses + (rating == StudyRating.again ? 1 : 0),
    );
  }

  static StudyProgress replay(Iterable<Record> history, {DateTime? since}) {
    final ordered =
        history
            .where(
              (entry) =>
                  entry.time('at') != null &&
                  (since == null || !entry.time('at')!.isBefore(since)),
            )
            .toList()
          ..sort((a, b) {
            final chronological = a.time('at')!.compareTo(b.time('at')!);
            return chronological == 0 ? a.id.compareTo(b.id) : chronological;
          });
    var progress = const StudyProgress();
    for (final row in ordered) {
      final rating = StudyRating.values
          .where((r) => r.name == row.string('rating'))
          .firstOrNull;
      if (rating != null) {
        progress = progress.rate(
          rating,
          row.time('at')!,
          exam: row.flag('exam'),
        );
      }
    }
    return progress;
  }
}

class ExamDay {
  const ExamDay(this.day, this.newCards, this.reviews, {this.sourceDay});
  final DateTime day;
  final DateTime? sourceDay;
  final int newCards, reviews;
}

class ExamSchedule {
  const ExamSchedule(this.days, this.unallocated, this.requiredMinutes);
  final List<ExamDay> days;
  final int unallocated, requiredMinutes;

  static ExamSchedule build({
    required DateTime now,
    required DateTime exam,
    required int target,
    required int learned,
    required int due,
    required int minutes,
  }) {
    final available = DateTime.utc(exam.year, exam.month, exam.day)
        .difference(DateTime.utc(now.year, now.month, now.day))
        .inDays
        .clamp(0, 366);
    var fresh = (target - learned).clamp(0, target);
    var reviews = due.clamp(0, 1000000);
    final totalSeconds = fresh * 40 + reviews * 20;
    final days = <ExamDay>[];
    for (var index = 0; index < available; index++) {
      final remaining = available - index;
      final budget = minutes * 60;
      final reviewToday = _ceil(reviews, remaining).clamp(0, budget ~/ 20);
      final newToday = _ceil(
        fresh,
        remaining,
      ).clamp(0, (budget - reviewToday * 20) ~/ 40);
      days.add(ExamDay(shiftDay(now, index), newToday, reviewToday));
      fresh -= newToday;
      reviews -= reviewToday;
    }
    return ExamSchedule(days, fresh + reviews, _ceil(totalSeconds, 60));
  }

  static int _ceil(int value, int divisor) => (value + divisor - 1) ~/ divisor;
}
