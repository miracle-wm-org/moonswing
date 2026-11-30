/// The interface icons a client can draw, named by meaning.
///
/// Each member is named exactly as the shell's `ShellGlyph` member it is drawn
/// as, so the shell's host resolves one by name through the active icon pack
/// (and its test pins that every member has a match); the standalone host
/// draws them from Font Awesome, the shell's default pack. A glyph a client
/// needs is added here under its `ShellGlyph` name, with its Font Awesome face
/// in `standalone/host.dart` — the set grows with its clients.
enum MoonswingGlyph {
  add,
  alignLeft,
  ban,
  bell,
  bullhorn,
  calendar,
  calendarDay,
  check,
  checkDouble,
  chevronDown,
  chevronLeft,
  chevronRight,
  circleCheck,
  circleDot,
  circlePlay,
  clock,
  close,
  comments,
  commit,
  copy,
  edit,
  externalLink,
  eye,
  hourglass,
  inbox,
  info,
  link,
  listCheck,
  merge,
  pullRequest,
  refresh,
  remove,
  repeat,
  save,
  search,
  logOut,
  sliders,
  square,
  squareCheck,
  tag,
  upload,
  user,
  video,
  warning,
}
