.PHONY: all clean install enable disable uninstall info schemas test zip pack install-zip logs

# Corporate fork: a distinct UUID so extensions.gnome.org updates of the
# upstream NetIdent (netident@compilesoftware.nl) never overwrite it.
UUID = netident-corp@local
SRC = src
DIST = dist
INSTALLBASE = $(HOME)/.local/share/gnome-shell/extensions
INSTALLDIR = $(INSTALLBASE)/$(UUID)

# Integer version stamped on local installs. extensions.gnome.org tells
# GNOME Shell to replace a local install whose integer matches an unreviewed
# or rejected upload with the published build, so a development install
# must carry a number the site will never assign.
DEV_VERSION = 999

all: schemas

clean:
	rm -f $(SRC)/schemas/gschemas.compiled
	rm -rf $(DIST)/_build $(DIST)/_pack $(DIST)/$(UUID).zip $(DIST)/$(UUID).shell-extension.zip

schemas: $(SRC)/schemas/gschemas.compiled

$(SRC)/schemas/gschemas.compiled: $(SRC)/schemas/org.gnome.shell.extensions.netident.gschema.xml
	glib-compile-schemas $(SRC)/schemas/

install: schemas
	rm -rf $(INSTALLDIR)
	mkdir -p $(INSTALLDIR)/schemas $(INSTALLDIR)/icons
	sed 's/"version": [0-9]*,/"version": $(DEV_VERSION),/' $(SRC)/metadata.json > $(INSTALLDIR)/metadata.json
	cp $(SRC)/*.js $(INSTALLDIR)/
	cp $(SRC)/stylesheet-dark.css $(SRC)/stylesheet-light.css $(INSTALLDIR)/
	cp $(SRC)/stylesheet-dark.css $(INSTALLDIR)/stylesheet.css
	cp $(SRC)/schemas/*.xml $(SRC)/schemas/gschemas.compiled $(INSTALLDIR)/schemas/
	cp -r $(SRC)/icons/* $(INSTALLDIR)/icons/
	@echo "Installed to $(INSTALLDIR) as development version $(DEV_VERSION)"
	@echo "Run 'make enable' to enable, then log out and back in to reload GNOME Shell"

enable:
	gnome-extensions enable $(UUID)

disable:
	gnome-extensions disable $(UUID)

uninstall: disable
	rm -rf $(INSTALLDIR)

info:
	gnome-extensions show $(UUID)

test: install enable
	@echo ""
	@echo "Installed and enabled. Log out and back in to reload, then run:"
	@echo "  make logs"

zip:
	@rm -rf $(DIST)/_build $(DIST)/$(UUID).zip
	@mkdir -p $(DIST)/_build/schemas $(DIST)/_build/icons
	cp $(SRC)/metadata.json $(DIST)/_build/
	cp $(SRC)/*.js $(DIST)/_build/
	cp $(SRC)/stylesheet-dark.css $(SRC)/stylesheet-light.css $(DIST)/_build/
	cp $(SRC)/stylesheet-dark.css $(DIST)/_build/stylesheet.css
	cp $(SRC)/schemas/*.xml $(DIST)/_build/schemas/
	cp -r $(SRC)/icons/* $(DIST)/_build/icons/
	cd $(DIST)/_build && zip -qr ../$(UUID).zip .
	@rm -rf $(DIST)/_build
	@echo "Created $(DIST)/$(UUID).zip"

# Package with the official tool. gnome-extensions pack picks up
# extension.js, prefs.js, metadata.json, stylesheet.css and the schema XML; every other module (customVpn.js included) must be listed
# as --extra-source.
EXTRA_JS = $(filter-out extension.js prefs.js,$(notdir $(wildcard $(SRC)/*.js)))
PACK_ZIP = $(DIST)/$(UUID).shell-extension.zip

pack: schemas
	@rm -rf $(DIST)/_pack $(PACK_ZIP)
	@mkdir -p $(DIST)/_pack
	cp -r $(SRC)/. $(DIST)/_pack/
	cp $(SRC)/stylesheet-dark.css $(DIST)/_pack/stylesheet.css
	cd $(DIST)/_pack && gnome-extensions pack --force --out-dir=.. \
		$(foreach f,$(EXTRA_JS),--extra-source=$(f)) \
		--extra-source=stylesheet-dark.css \
		--extra-source=stylesheet-light.css \
		--extra-source=icons
	@# Newer gnome-extensions pack no longer bundles compiled schemas; add
	@# them so the zip also works on shells that do not compile on install.
	cd $(DIST)/_pack && zip -q ../$(UUID).shell-extension.zip schemas/gschemas.compiled
	@rm -rf $(DIST)/_pack
	@echo "Created $(PACK_ZIP)"

install-zip: pack
	gnome-extensions install --force $(PACK_ZIP)
	@echo "Installed $(UUID). Log out and back in (Wayland) before 'make enable'."

logs:
	journalctl -b /usr/bin/gnome-shell --no-pager 2>/dev/null | grep -i "netident" | tail -30 || echo "No netident logs found"
