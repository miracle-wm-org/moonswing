// What a calculator holds: the tape — every query answered with Enter, newest
// last — the answer `ans` stands for, and what is typed but not yet answered.
//
// All of it here and none in the page, because the shell's popup makes a new
// page each time it opens and must find the last one's work as it was left.
// For the window's life only — the shell's, in the popup. A calculator's tape is scratch paper; what is
// worth keeping is copied out of it.

import 'package:flutter/widgets.dart';

import 'package:mooncalc/calc/answer.dart';
import 'package:mooncalc/calc/expression.dart';

/// The most entries the tape keeps; the oldest go first.
const int kCalculatorTapeLimit = 200;

/// One line of the tape: what was typed, and what it came to.
@immutable
class TapeEntry {
  const TapeEntry(this.query, this.answer);

  final String query;
  final CalcAnswer answer;
}

class CalculatorSession extends ChangeNotifier {
  /// What is typed in the field, and where the caret is in it.
  final TextEditingController field = TextEditingController();

  final List<TapeEntry> _tape = [];

  /// Oldest first.
  List<TapeEntry> get tape => List.unmodifiable(_tape);

  /// The last answer that was one number, bound to `ans`; null before there
  /// has been one.
  double? get ans => _ans;
  double? _ans;

  /// What angles are in. Radians to begin with, as the launcher answers.
  AngleUnit get angles => _angles;
  AngleUnit _angles = AngleUnit.radians;

  void toggleAngles() {
    _angles = _angles == AngleUnit.radians
        ? AngleUnit.degrees
        : AngleUnit.radians;
    notifyListeners();
  }

  /// What [query] would come to, without putting it on the tape.
  CalcAnswer? preview(String query) =>
      answerQuery(query, ans: _ans, angles: _angles);

  /// Answers [query] and puts it on the tape. Null, and nothing changed, when
  /// it has no answer.
  CalcAnswer? commit(String query) {
    final answer = preview(query);
    if (answer == null) return null;
    _tape.add(TapeEntry(query.trim(), answer));
    if (_tape.length > kCalculatorTapeLimit) _tape.removeAt(0);
    if (answer.number case final number?) _ans = number;
    notifyListeners();
    return answer;
  }

  /// Empties the tape and forgets `ans`. What is typed stays.
  void clear() {
    if (_tape.isEmpty && _ans == null) return;
    _tape.clear();
    _ans = null;
    notifyListeners();
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }
}
