// The pages the board's sidebar switches between. The sidebar itself, the
// window's header and each page's header are the layout every Moonswing app
// shares (`package:moonswing_host`'s `MoonswingAppScaffold`, `MoonswingSidebar`
// and `MoonswingPageHeader`), so the board looks as Settings does.

import 'package:moonswing_host/moonswing_host.dart';

/// What the area beside the sidebar shows.
enum TodoView {
  board('Kanban', MoonswingGlyph.listCheck),
  announcements('Announcements', MoonswingGlyph.bullhorn),
  backups('Backups', MoonswingGlyph.upload);

  const TodoView(this.label, this.glyph);

  final String label;
  final MoonswingGlyph glyph;
}
