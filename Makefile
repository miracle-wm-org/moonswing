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

PAMDIR  ?= /etc/pam.d

# The portal backend is discovered through XDG_DATA_HOME / XDG_CONFIG_HOME,
# not PREFIX: xdg-desktop-portal only searches those (plus system dirs), so
# a custom PREFIX cannot move them.
XDG_DATA_HOME   ?= $(HOME)/.local/share
XDG_CONFIG_HOME ?= $(HOME)/.config
PORTALDIR    := $(XDG_DATA_HOME)/xdg-desktop-portal/portals
PORTALCONFDIR := $(XDG_CONFIG_HOME)/xdg-desktop-portal

.PHONY: all build build-mcp build-moonkan install install-moonkan install-pam \
	install-portal uninstall uninstall-moonkan uninstall-pam uninstall-portal clean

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

install: build build-mcp install-portal install-moonkan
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

# The standalone board, and a desktop entry so a launcher finds it.
install-moonkan: build-moonkan
	install -d $(BINDIR) $(KANDIR) $(APPSDIR) $(ICONDIR)
	install -m 755 $(KANBUNDLE)/moonkan $(KANDIR)/moonkan
	cp -r $(KANBUNDLE)/lib/. $(KANDIR)/lib/
	cp -r $(KANBUNDLE)/data/. $(KANDIR)/data/
	@printf '#!/bin/sh\nexec "$(KANDIR)/moonkan" "$$@"\n' > $(BINDIR)/moonkan
	chmod 755 $(BINDIR)/moonkan
	install -m 644 assets/moonkan-icon.svg $(ICONDIR)/org.moonswing.Moonkan.svg
	sed 's|@BINDIR@|$(BINDIR)|' moonkan/linux/org.moonswing.Moonkan.desktop.in \
		> $(APPSDIR)/org.moonswing.Moonkan.desktop

# Separate target because it writes outside PREFIX and needs root. Without it
# the lock screen still works, falling back to the `login` PAM service.
install-pam:
	install -d $(PAMDIR)
	install -m 644 pam/moonswing $(PAMDIR)/moonswing
	@echo "Installed PAM service to $(PAMDIR)/moonswing."

# Registers the shell as the ScreenCast and InputCapture portal backend. No
# D-Bus activation file: the shell owns the name from session start, and screen
# or input sharing should not be able to start the shell.
install-portal:
	install -d $(PORTALDIR) $(PORTALCONFDIR)
	install -m 644 portal/moonswing.portal $(PORTALDIR)/moonswing.portal
	@if [ -f $(PORTALCONFDIR)/mir-portals.conf ]; then \
		echo "Kept existing $(PORTALCONFDIR)/mir-portals.conf — to use the"; \
		echo "shell's screen-share picker and input capture it needs:"; \
		echo "  [preferred]"; \
		echo "  org.freedesktop.impl.portal.ScreenCast=moonswing"; \
		echo "  org.freedesktop.impl.portal.InputCapture=moonswing"; \
	else \
		install -m 644 portal/moonswing-portals.conf \
			$(PORTALCONFDIR)/mir-portals.conf; \
		echo "Installed $(PORTALCONFDIR)/mir-portals.conf."; \
	fi
	@echo "Run 'systemctl --user restart xdg-desktop-portal' to pick this up."

uninstall: uninstall-portal uninstall-moonkan
	rm -f $(BINDIR)/moonswing $(BINDIR)/moonswing-mcp
	rm -rf $(APPDIR) $(DATADIR)

uninstall-moonkan:
	rm -f $(BINDIR)/moonkan $(APPSDIR)/org.moonswing.Moonkan.desktop \
		$(ICONDIR)/org.moonswing.Moonkan.svg
	rm -rf $(KANDIR)

uninstall-pam:
	rm -f $(PAMDIR)/moonswing

uninstall-portal:
	rm -f $(PORTALDIR)/moonswing.portal
	@echo "Left $(PORTALCONFDIR)/mir-portals.conf in place (user config)."

clean:
	flutter clean
	cd moonkan && flutter clean
