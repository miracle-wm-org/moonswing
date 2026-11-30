// The sign-in button in a service's own livery, for Settings › Accounts.
//
// The marks it is drawn with — `BrandMark`, `GoogleG`, the brand colours — are
// every Moonswing app's and live in `package:moonswing_accounts`, re-exported
// here. GitLab, like CalDAV, is never a sign-in *button*: its sign-in is a
// token pasted into a form, not a page of GitLab's that a button opens.

import 'package:flutter/widgets.dart';
import 'package:moonswing_accounts/brand_marks.dart';

import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/icon_pack.dart';
import 'package:moonswing_core/theme/tokens.dart';

export 'package:moonswing_accounts/brand_marks.dart';

/// "Sign in with …" in the service's own livery: Google's white button with
/// its four-colour G, GitHub's dark one with the white mark.
///
/// Not a themed [SettingsActionButton]: this is the one button in the shell
/// whose job is to say whose page opens next, and a sign-in button in the
/// theme's accent says only "a button". Sized and padded as a compact settings
/// action, so it sits in a settings row like one.
class BrandSignInButton extends StatelessWidget {
  const BrandSignInButton(
    this.brand, {
    super.key,
    required this.onTap,
    this.loading = false,
  });

  final AccountBrand brand;
  final VoidCallback onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final google = brand == AccountBrand.google;
    final foreground = google ? GoogleColors.buttonText : GithubColors.mark;
    return HoverRegion(
      enabled: !loading,
      onTap: onTap,
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: google
              ? (hovered ? GoogleColors.buttonHover : const Color(0xFFFFFFFF))
              : (hovered ? GithubColors.canvasHover : GithubColors.canvas),
          borderRadius: BorderRadius.circular(ShellRadii.control),
          border: Border.all(
            color: google ? GoogleColors.buttonBorder : GithubColors.outline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              LoadingIndicator(size: 12, color: foreground)
            else if (google)
              const GoogleG(size: 13)
            else
              const ShellIcon(
                ShellGlyph.github,
                size: 14,
                color: GithubColors.mark,
                pack: IconPack.fontAwesome,
              ),
            const SizedBox(width: 8),
            Text(
              'Sign in with ${brand.label}',
              style: TextStyle(
                fontSize: ShellFontSizes.secondary,
                fontFamily: theme.fontFamily,
                fontWeight: FontWeight.w500,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

