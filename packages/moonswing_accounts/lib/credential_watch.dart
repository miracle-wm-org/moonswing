/// Following a credential file every Moonswing app shares, for a store that is
/// not one of this package's own — the shell's Google and CalDAV accounts,
/// which Moonsettings signs in and out of as well.
library;

export 'src/credential_file.dart' show CredentialWatch, moonswingStateDirectory;
