/// Every icon the board draws, named by meaning.
///
/// Each member is named exactly as the shell's `ShellGlyph` member it is drawn
/// as, so the shell's host resolves one by name through the active icon pack
/// (and its test pins that every member has a match); the standalone app draws
/// them from Font Awesome, the shell's default pack.
enum KanbanGlyph {
  add,
  alignLeft,
  bullhorn,
  calendar,
  calendarDay,
  chevronDown,
  chevronLeft,
  chevronRight,
  clock,
  close,
  copy,
  listCheck,
  remove,
  repeat,
  save,
  search,
  square,
  squareCheck,
  upload,
  video,
  warning,
}
