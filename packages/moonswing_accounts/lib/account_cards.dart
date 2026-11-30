// The GitHub and GitLab sign-ins as cards any Moonswing app can show — Moonlab's
// accounts page is the first — built only from `package:moonswing_host`'s
// controls, so they are drawn in the shell's theme wherever they run.
//
// The shell's own Settings › Accounts has richer cards of its own; these drive
// the same stores over the same files, so a sign-in here is the shell's too,
// and the shell's is here (see `src/credential_file.dart`). All the state —
// the device flow's code and poll, the connect in flight, the failure — is the
// store's; a card only draws it.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonswing_accounts/brand_marks.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_accounts/gitlab_api.dart';

/// The frame both cards share: the brand's tile, a title and a line under it,
/// then whatever the account's state needs.
class _AccountFrame extends StatelessWidget {
  const _AccountFrame({
    required this.brand,
    required this.title,
    required this.subtitle,
    required this.children,
    this.error = '',
    this.onDismissError,
  });

  final AccountBrand brand;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final String error;
  final VoidCallback? onDismissError;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    final dismiss = onDismissError;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: style.controlSurface,
        borderRadius: BorderRadius.circular(MoonswingRadii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              BrandMark(brand, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: MoonswingFontSizes.label,
                        fontWeight: FontWeight.w600,
                        color: style.popupForeground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: MoonswingFontSizes.secondary,
                        color: style.popupForeground.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 12),
            MoonswingBanner(
              title: brand.label,
              message: error,
              action: dismiss == null
                  ? null
                  : MoonswingActionButton(
                      label: 'Dismiss',
                      compact: true,
                      onTap: dismiss,
                    ),
            ),
          ],
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

/// A row of buttons, each sized to its label, wrapping on a narrow card. (A
/// host's button may fill the width it is offered, which a `Wrap` offers all
/// of.)
class _Actions extends StatelessWidget {
  const _Actions(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [for (final child in children) IntrinsicWidth(child: child)],
  );
}

/// The GitHub account: sign in through the browser (GitHub's device flow),
/// see whose account it is, sign out.
class GithubAccountCard extends StatelessWidget {
  const GithubAccountCard({super.key, required this.store});

  final GithubAccountStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return switch (store.stage) {
      GithubAuthStage.signedOut ||
      GithubAuthStage.requestingCode => _AccountFrame(
        brand: AccountBrand.github,
        title: 'GitHub',
        subtitle:
            'Sign in through your browser. Every Moonswing app shares the '
            'account.',
        error: store.error,
        onDismissError: store.clearError,
        children: [
          _Actions([
            MoonswingActionButton(
              label: 'Sign in with GitHub',
              icon: MoonswingGlyph.link,
              primary: true,
              loading: store.busy,
              onTap: () => store.signIn(),
            ),
          ]),
        ],
      ),
      GithubAuthStage.awaitingAuthorization => _AccountFrame(
        brand: AccountBrand.github,
        title: 'GitHub',
        subtitle: 'Type this code into the page that opened in your browser.',
        error: store.error,
        onDismissError: store.clearError,
        children: [
          Text(
            store.deviceCode?.userCode ?? '',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w600,
              letterSpacing: 3,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: style.popupForeground,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            store.deviceCode?.verificationUri ?? '',
            style: TextStyle(
              fontSize: MoonswingFontSizes.caption,
              color: style.popupForeground.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 12),
          _Actions([
            MoonswingActionButton(
              label: 'Open the page again',
              icon: MoonswingGlyph.externalLink,
              compact: true,
              onTap: store.openVerificationPage,
            ),
            MoonswingActionButton(
              label: 'Copy the code',
              icon: MoonswingGlyph.copy,
              compact: true,
              onTap: () {
                final code = store.deviceCode?.userCode;
                if (code != null) MoonswingHost.of(context).copyText(code);
              },
            ),
            MoonswingActionButton(
              label: 'Cancel',
              compact: true,
              onTap: store.cancelSignIn,
            ),
          ]),
        ],
      ),
      GithubAuthStage.signedIn => _AccountFrame(
        brand: AccountBrand.github,
        title: store.label,
        subtitle: 'Signed in — for every Moonswing app',
        error: store.error,
        onDismissError: store.clearError,
        children: [
          _Actions([
            MoonswingActionButton(
              label: 'Profile',
              icon: MoonswingGlyph.user,
              compact: true,
              enabled: store.login.isNotEmpty,
              onTap: store.openProfile,
            ),
            MoonswingActionButton(
              label: 'Sign out',
              icon: MoonswingGlyph.logOut,
              compact: true,
              onTap: () => store.signOut(),
            ),
          ]),
        ],
      ),
    };
  }
}

/// The GitLab account — gitlab.com or a self-managed instance — connected with
/// a personal access token.
class GitlabAccountCard extends StatefulWidget {
  const GitlabAccountCard({super.key, required this.store});

  final GitlabAccountStore store;

  @override
  State<GitlabAccountCard> createState() => _GitlabAccountCardState();
}

class _GitlabAccountCardState extends State<GitlabAccountCard> {
  final TextEditingController _host = TextEditingController();
  final TextEditingController _token = TextEditingController();

  @override
  void dispose() {
    _host.dispose();
    _token.dispose();
    super.dispose();
  }

  String get _hostText =>
      _host.text.trim().isEmpty ? kGitlabDefaultHost : _host.text.trim();

  Future<void> _connect() async {
    final kept = await widget.store.connect(
      host: _hostText,
      token: _token.text,
    );
    if (kept && mounted) _token.clear();
  }

  Widget _label(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: MoonswingFontSizes.secondary,
        color: MoonswingStyle.of(
          context,
        ).popupForeground.withValues(alpha: 0.7),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final store = widget.store;
    if (store.signedIn) {
      return _AccountFrame(
        brand: AccountBrand.gitlab,
        title: store.label,
        subtitle: 'Connected — for every Moonswing app',
        error: store.error,
        onDismissError: store.clearError,
        children: [
          _Actions([
            MoonswingActionButton(
              label: 'Profile',
              icon: MoonswingGlyph.user,
              compact: true,
              onTap: store.openProfile,
            ),
            MoonswingActionButton(
              label: 'Sign out',
              icon: MoonswingGlyph.logOut,
              compact: true,
              onTap: () => store.signOut(),
            ),
          ]),
        ],
      );
    }
    final connecting = store.connecting;
    return _AccountFrame(
      brand: AccountBrand.gitlab,
      title: 'GitLab',
      subtitle:
          'Make a read-only personal access token on your instance and '
          'paste it here.',
      error: store.error,
      onDismissError: store.clearError,
      children: [
        _label(context, 'Instance'),
        MoonswingTextField(
          controller: _host,
          hint: kGitlabDefaultHost,
          onChanged: (_) {},
        ),
        const SizedBox(height: 10),
        _label(context, 'Token'),
        MoonswingTextField(
          controller: _token,
          hint: 'glpat-…',
          obscureText: true,
          onChanged: (_) {},
          onSubmitted: (_) => _connect(),
        ),
        const SizedBox(height: 12),
        _Actions([
          MoonswingActionButton(
            label: 'Make a token',
            icon: MoonswingGlyph.externalLink,
            compact: true,
            onTap: () => store.openTokenPage(_hostText),
          ),
          if (connecting)
            MoonswingActionButton(
              label: 'Cancel',
              compact: true,
              onTap: store.cancelConnect,
            ),
          MoonswingActionButton(
            label: 'Connect',
            primary: true,
            compact: true,
            loading: connecting,
            onTap: _connect,
          ),
        ]),
      ],
    );
  }
}
