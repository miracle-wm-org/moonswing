PREFIX  ?= $(HOME)/.local
BINDIR  := $(PREFIX)/bin
APPDIR  := $(PREFIX)/lib/moonswing
DATADIR := $(PREFIX)/share/moonswing

BUNDLE  := build/linux/x64/release/bundle
MCPBUNDLE := build/mcp/bundle

# Moonkan, the todo board as an app of its own (moonkan/), over the same
# database as the shell's Kanban tab.
KANDIR  := $(PREFIX)/lib/moonkan
KANBUNDLE := moonkan/build/linux/x64/release/bundle
APPSDIR := $(PREFIX)/share/applications
ICONDIR := $(PREFIX)/share/icons/hicolor/scalable/apps

# Moonlab, the code dashboard as an app of its own (moonlab/), over the same
# GitHub and GitLab accounts as the shell's Code tab.
LABDIR  := $(PREFIX)/lib/moonlab
LABBUNDLE := moonlab/build/linux/x64/release/bundle
ICONDIR := $(PREFIX)/share/icons/hicolor/scalable/apps

# Moonmonitor, the system monitor as an app of its own (moonmonitor/), over
# the same [modules.system_monitor] as the shell's Monitor tab.
MONDIR  := $(PREFIX)/lib/moonmonitor
MONBUNDLE := moonmonitor/build/linux/x64/release/bundle

# Moonsettings, every setting as an app of its own (moonsettings/), over the
# same files as the shell's Settings tab.
SETDIR  := $(PREFIX)/lib/moonsettings
SETBUNDLE := moonsettings/build/linux/x64/release/bundle

# Mooncal, the calendar as an app of its own (mooncal/), over the same
# [calendar], [google] and [caldav] as the shell's Calendar tab. Beside
# Moonsettings on purpose: that is where its "Calendar settings" button looks
# for it (mooncal/lib/app/moonsettings_launcher.dart) before it tries PATH.
CALDIR  := $(PREFIX)/lib/mooncal
CALBUNDLE := mooncal/build/linux/x64/release/bundle

# Moonfile, the file manager (moonfile/) — and the file chooser the shell, the
# settings and every application asking the desktop for a file are shown.
FILEDIR := $(PREFIX)/lib/moonfile
FILEBUNDLE := moonfile/build/linux/x64/release/bundle

# Mooncalc, the calculator (mooncalc/), over the same arithmetic as the
# shell's launcher.
CALCDIR := $(PREFIX)/lib/mooncalc
CALCBUNDLE := mooncalc/build/linux/x64/release/bundle

PAMDIR  ?= /etc/pam.d

# The portal backend is discovered through XDG_DATA_HOME / XDG_CONFIG_HOME,
# not PREFIX: xdg-desktop-portal only searches those (plus system dirs), so
# a custom PREFIX cannot move them.
XDG_DATA_HOME   ?= $(HOME)/.local/share
XDG_CONFIG_HOME ?= $(HOME)/.config
PORTALDIR    := $(XDG_DATA_HOME)/xdg-desktop-portal/portals
PORTALCONFDIR := $(XDG_CONFIG_HOME)/xdg-desktop-portal

.PHONY: all build build-mcp build-mooncal build-mooncalc build-moonfile \
	build-moonkan build-moonlab build-moonmonitor build-moonsettings install \
	install-mooncal install-mooncalc install-moonfile install-moonkan \
	install-moonlab install-moonmonitor install-moonsettings install-pam \
	install-portal uninstall uninstall-mooncal uninstall-mooncalc \
	uninstall-moonfile uninstall-moonkan uninstall-moonlab \
	uninstall-moonmonitor uninstall-moonsettings uninstall-pam \
	uninstall-portal clean

all: build

build:
	flutter build linux --release

# The MCP server an AI agent drives the desktop through (bin/moonswing_mcp.dart).
# `dart build cli`, not `dart compile exe`: the package has a build hook
# (sqlite3's), which `compile exe` refuses outright.
build-mcp:
	dart build cli -t bin/moonswing_mcp.dart -o build/mcp

build-moonkan:
	cd moonkan && flutter build linux --release

build-moonlab:
	cd moonlab && flutter build linux --release

build-moonmonitor:
	cd moonmonitor && flutter build linux --release

build-moonsettings:
	cd moonsettings && flutter build linux --release

build-mooncal:
	cd mooncal && flutter build linux --release

build-moonfile:
	cd moonfile && flutter build linux --release

build-mooncalc:
	cd mooncalc && flutter build linux --release

install: build build-mcp install-portal install-moonkan install-moonlab \
		install-moonmonitor install-moonsettings install-mooncal \
		install-moonfile install-mooncalc
	install -d $(BINDIR) $(APPDIR) $(DATADIR)
	install -m 755 $(BUNDLE)/moonswing $(APPDIR)/moonswing
	cp -r $(BUNDLE)/lib/. $(APPDIR)/lib/
	cp -r $(BUNDLE)/data/. $(APPDIR)/data/
	install -m 644 assets/wallpaper.jpg $(DATADIR)/wallpaper.jpg
	install -m 644 assets/lock-wallpaper.jpg $(DATADIR)/lock-wallpaper.jpg
	install -m 644 assets/wallpaper-*.jpg $(DATADIR)/
	@printf '#!/bin/sh\nexec "$(APPDIR)/moonswing" "$$@"\n' \
		> $(BINDIR)/moonswing
	chmod 755 $(BINDIR)/moonswing
	install -d $(APPDIR)/mcp
	cp -r $(MCPBUNDLE)/. $(APPDIR)/mcp/
	@printf '#!/bin/sh\nexec "$(APPDIR)/mcp/bin/moonswing_mcp" "$$@"\n' \
		> $(BINDIR)/moonswing-mcp
	chmod 755 $(BINDIR)/moonswing-mcp
	@echo "Installed to $(PREFIX). Make sure $(BINDIR) is in your PATH."
	@echo "For the lock screen, also run: sudo make install-pam"

# The standalone board, its desktop entry, and its icon.
install-moonkan: build-moonkan
	install -d $(BINDIR) $(KANDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(KANBUNDLE)/moonkan $(KANDIR)/moonkan
	cp -r $(KANBUNDLE)/lib/. $(KANDIR)/lib/
	cp -r $(KANBUNDLE)/data/. $(KANDIR)/data/
	@printf '#!/bin/sh\nexec "$(KANDIR)/moonkan" "$$@"\n' > $(BINDIR)/moonkan
	chmod 755 $(BINDIR)/moonkan
	install -m 644 moonkan/linux/icons/org.moonswing.Moonkan.svg \
		$(ICONDIR)/org.moonswing.Moonkan.svg
	sed 's|@BINDIR@|$(BINDIR)|' moonkan/linux/org.moonswing.Moonkan.desktop.in \
		> $(APPSDIR)/org.moonswing.Moonkan.desktop

# The code dashboard, its desktop entry, and its icon.
install-moonlab: build-moonlab
	install -d $(BINDIR) $(LABDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(LABBUNDLE)/moonlab $(LABDIR)/moonlab
	cp -r $(LABBUNDLE)/lib/. $(LABDIR)/lib/
	cp -r $(LABBUNDLE)/data/. $(LABDIR)/data/
	@printf '#!/bin/sh\nexec "$(LABDIR)/moonlab" "$$@"\n' > $(BINDIR)/moonlab
	chmod 755 $(BINDIR)/moonlab
	sed 's|@BINDIR@|$(BINDIR)|' moonlab/linux/org.moonswing.Moonlab.desktop.in \
		> $(APPSDIR)/org.moonswing.Moonlab.desktop
	install -m 644 moonlab/linux/icons/org.moonswing.Moonlab.svg \
		$(ICONDIR)/org.moonswing.Moonlab.svg

# The system monitor, its desktop entry, and its icon.
install-moonmonitor: build-moonmonitor
	install -d $(BINDIR) $(MONDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(MONBUNDLE)/moonmonitor $(MONDIR)/moonmonitor
	cp -r $(MONBUNDLE)/lib/. $(MONDIR)/lib/
	cp -r $(MONBUNDLE)/data/. $(MONDIR)/data/
	@printf '#!/bin/sh\nexec "$(MONDIR)/moonmonitor" "$$@"\n' > $(BINDIR)/moonmonitor
	chmod 755 $(BINDIR)/moonmonitor
	sed 's|@BINDIR@|$(BINDIR)|' moonmonitor/linux/org.moonswing.Moonmonitor.desktop.in \
		> $(APPSDIR)/org.moonswing.Moonmonitor.desktop
	install -m 644 moonmonitor/linux/icons/org.moonswing.Moonmonitor.svg \
		$(ICONDIR)/org.moonswing.Moonmonitor.svg

# The calculator, its desktop entry, and its icon.
install-mooncalc: build-mooncalc
	install -d $(BINDIR) $(CALCDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(CALCBUNDLE)/mooncalc $(CALCDIR)/mooncalc
	cp -r $(CALCBUNDLE)/lib/. $(CALCDIR)/lib/
	cp -r $(CALCBUNDLE)/data/. $(CALCDIR)/data/
	@printf '#!/bin/sh\nexec "$(CALCDIR)/mooncalc" "$$@"\n' > $(BINDIR)/mooncalc
	chmod 755 $(BINDIR)/mooncalc
	sed 's|@BINDIR@|$(BINDIR)|' mooncalc/linux/org.moonswing.Mooncalc.desktop.in \
		> $(APPSDIR)/org.moonswing.Mooncalc.desktop
	install -m 644 mooncalc/linux/icons/org.moonswing.Mooncalc.svg \
		$(ICONDIR)/org.moonswing.Mooncalc.svg

# The settings app, its desktop entry, and its icon.
install-moonsettings: build-moonsettings
	install -d $(BINDIR) $(SETDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(SETBUNDLE)/moonsettings $(SETDIR)/moonsettings
	cp -r $(SETBUNDLE)/lib/. $(SETDIR)/lib/
	cp -r $(SETBUNDLE)/data/. $(SETDIR)/data/
	@printf '#!/bin/sh\nexec "$(SETDIR)/moonsettings" "$$@"\n' > $(BINDIR)/moonsettings
	chmod 755 $(BINDIR)/moonsettings
	sed 's|@BINDIR@|$(BINDIR)|' moonsettings/linux/org.moonswing.Moonsettings.desktop.in \
		> $(APPSDIR)/org.moonswing.Moonsettings.desktop
	install -m 644 moonsettings/linux/icons/org.moonswing.Moonsettings.svg \
		$(ICONDIR)/org.moonswing.Moonsettings.svg

# The calendar app, its desktop entry, and its icon.
install-mooncal: build-mooncal
	install -d $(BINDIR) $(CALDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(CALBUNDLE)/mooncal $(CALDIR)/mooncal
	cp -r $(CALBUNDLE)/lib/. $(CALDIR)/lib/
	cp -r $(CALBUNDLE)/data/. $(CALDIR)/data/
	@printf '#!/bin/sh\nexec "$(CALDIR)/mooncal" "$$@"\n' > $(BINDIR)/mooncal
	chmod 755 $(BINDIR)/mooncal
	sed 's|@BINDIR@|$(BINDIR)|' mooncal/linux/org.moonswing.Mooncal.desktop.in \
		> $(APPSDIR)/org.moonswing.Mooncal.desktop
	install -m 644 mooncal/linux/icons/org.moonswing.Mooncal.svg \
		$(ICONDIR)/org.moonswing.Mooncal.svg

# The file manager, its desktop entry, and its icon. Beside the shell's bundle
# on purpose: that is where the shell's file chooser portal looks for it
# (lib/file_chooser/moonfile_launcher.dart) before it tries PATH.
install-moonfile: build-moonfile
	install -d $(BINDIR) $(FILEDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(FILEBUNDLE)/moonfile $(FILEDIR)/moonfile
	cp -r $(FILEBUNDLE)/lib/. $(FILEDIR)/lib/
	cp -r $(FILEBUNDLE)/data/. $(FILEDIR)/data/
	@printf '#!/bin/sh\nexec "$(FILEDIR)/moonfile" "$$@"\n' > $(BINDIR)/moonfile
	chmod 755 $(BINDIR)/moonfile
	sed 's|@BINDIR@|$(BINDIR)|' moonfile/linux/org.moonswing.Moonfile.desktop.in \
		> $(APPSDIR)/org.moonswing.Moonfile.desktop
	install -m 644 moonfile/linux/icons/org.moonswing.Moonfile.svg \
		$(ICONDIR)/org.moonswing.Moonfile.svg

# Separate target because it writes outside PREFIX and needs root. Without it
# the lock screen still works, falling back to the `login` PAM service.
install-pam:
	install -d $(PAMDIR)
	install -m 644 pam/moonswing $(PAMDIR)/moonswing
	@echo "Installed PAM service to $(PAMDIR)/moonswing."

# Registers the shell as the ScreenCast, InputCapture and FileChooser portal
# backend. No D-Bus activation file: the shell owns the name from session
# start, and screen or input sharing should not be able to start the shell.
install-portal:
	install -d $(PORTALDIR) $(PORTALCONFDIR)
	install -m 644 portal/moonswing.portal $(PORTALDIR)/moonswing.portal
	@if [ -f $(PORTALCONFDIR)/mir-portals.conf ]; then \
		echo "Kept existing $(PORTALCONFDIR)/mir-portals.conf — to use the"; \
		echo "shell's screen-share picker, input capture and file chooser it needs:"; \
		echo "  [preferred]"; \
		echo "  org.freedesktop.impl.portal.ScreenCast=moonswing"; \
		echo "  org.freedesktop.impl.portal.InputCapture=moonswing"; \
		echo "  org.freedesktop.impl.portal.FileChooser=moonswing"; \
	else \
		install -m 644 portal/moonswing-portals.conf \
			$(PORTALCONFDIR)/mir-portals.conf; \
		echo "Installed $(PORTALCONFDIR)/mir-portals.conf."; \
	fi
	@echo "Run 'systemctl --user restart xdg-desktop-portal' to pick this up."

uninstall: uninstall-portal uninstall-moonkan uninstall-moonlab \
		uninstall-moonmonitor uninstall-moonsettings uninstall-mooncal \
		uninstall-moonfile uninstall-mooncalc
	rm -f $(BINDIR)/moonswing $(BINDIR)/moonswing-mcp
	rm -rf $(APPDIR) $(DATADIR)

uninstall-moonkan:
	rm -f $(BINDIR)/moonkan $(APPSDIR)/org.moonswing.Moonkan.desktop \
		$(ICONDIR)/org.moonswing.Moonkan.svg
	rm -rf $(KANDIR)

uninstall-moonlab:
	rm -f $(BINDIR)/moonlab $(APPSDIR)/org.moonswing.Moonlab.desktop \
		$(ICONDIR)/org.moonswing.Moonlab.svg
	rm -rf $(LABDIR)

uninstall-moonmonitor:
	rm -f $(BINDIR)/moonmonitor $(APPSDIR)/org.moonswing.Moonmonitor.desktop \
		$(ICONDIR)/org.moonswing.Moonmonitor.svg
	rm -rf $(MONDIR)

uninstall-moonsettings:
	rm -f $(BINDIR)/moonsettings $(APPSDIR)/org.moonswing.Moonsettings.desktop \
		$(ICONDIR)/org.moonswing.Moonsettings.svg
	rm -rf $(SETDIR)

uninstall-mooncal:
	rm -f $(BINDIR)/mooncal $(APPSDIR)/org.moonswing.Mooncal.desktop \
		$(ICONDIR)/org.moonswing.Mooncal.svg
	rm -rf $(CALDIR)

uninstall-moonfile:
	rm -f $(BINDIR)/moonfile $(APPSDIR)/org.moonswing.Moonfile.desktop \
		$(ICONDIR)/org.moonswing.Moonfile.svg
	rm -rf $(FILEDIR)

uninstall-mooncalc:
	rm -f $(BINDIR)/mooncalc $(APPSDIR)/org.moonswing.Mooncalc.desktop \
		$(ICONDIR)/org.moonswing.Mooncalc.svg
	rm -rf $(CALCDIR)

uninstall-pam:
	rm -f $(PAMDIR)/moonswing

uninstall-portal:
	rm -f $(PORTALDIR)/moonswing.portal
	@echo "Left $(PORTALCONFDIR)/mir-portals.conf in place (user config)."

clean:
	flutter clean
	cd moonkan && flutter clean
	cd moonlab && flutter clean
	cd moonmonitor && flutter clean
	cd moonsettings && flutter clean
	cd mooncal && flutter clean
	cd moonfile && flutter clean
	cd mooncalc && flutter clean
