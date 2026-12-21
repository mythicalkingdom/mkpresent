# mkpresent - a presentation program in Free Pascal / Lazarus, sibling of mkwrite
#   make test    headless tests of the model, ODP, and PDF export (plain fpc, no GUI)
#   make gui     build the program (build/mkpresent) with lazbuild
#   make win       cross-compile build/mkpresent.exe (64 bit Windows) on Linux (tools/cross-win64.sh)
#   make install   install into PREFIX (/usr/local; DESTDIR for packaging) with menu entry and icons
#   make deb       Debian package build/mkpresent_<version>_<arch>.deb (tools/mkdeb.sh)
#   make installer cross-compile, then the Inno Setup installer under wine: installer/Output/mkpresent-<version>-setup.exe
#   make clean
# The text engine (rich text model, layout, ODT, PDF fonts ...) is the project mkdoc, a git submodule (MKDOC=../mkdoc for a sibling checkout).
MKDOC ?= mkdoc
MKGUI ?= mkgui
FPC = fpc -Mobjfpc -Sh -FUbuild/test -Fusrc -Fu$(MKDOC)/src
.DEFAULT_GOAL := test

test:
	mkdir -p build/test
	$(FPC) -obuild/test/slide_test tests/slide_test.pas
	build/test/slide_test
	$(FPC) -obuild/test/odp_test tests/odp_test.pas
	build/test/odp_test
	$(FPC) -obuild/test/edit_test tests/edit_test.pas
	build/test/edit_test
	$(FPC) -obuild/test/autofit_test tests/autofit_test.pas
	build/test/autofit_test
	$(FPC) -obuild/test/helper_slides_test tests/helper_slides_test.pas
	build/test/helper_slides_test
	$(FPC) -obuild/test/master_test tests/master_test.pas
	build/test/master_test
	$(FPC) -obuild/test/theme_test tests/theme_test.pas
	build/test/theme_test
	$(FPC) -obuild/test/slidepdf_test tests/slidepdf_test.pas
	build/test/slidepdf_test
	$(FPC) -obuild/test/outline_test tests/outline_test.pas
	build/test/outline_test
	$(FPC) -obuild/test/outline_media_test tests/outline_media_test.pas
	build/test/outline_media_test
	$(FPC) -obuild/test/pptx_test tests/pptx_test.pas
	build/test/pptx_test
	$(FPC) -obuild/test/table_test tests/table_test.pas
	build/test/table_test
	$(FPC) -obuild/test/section_test tests/section_test.pas
	build/test/section_test
	$(FPC) -obuild/test/link_test tests/link_test.pas
	build/test/link_test
	$(FPC) -obuild/test/shape_test tests/shape_test.pas
	build/test/shape_test
	$(FPC) -obuild/test/rotate_test tests/rotate_test.pas
	build/test/rotate_test
	$(FPC) -obuild/test/rotate_text_test tests/rotate_text_test.pas
	build/test/rotate_text_test
	$(FPC) -obuild/test/gradient_test tests/gradient_test.pas
	build/test/gradient_test
	$(FPC) -obuild/test/picture_test tests/picture_test.pas
	build/test/picture_test
	$(FPC) -obuild/test/anim_test tests/anim_test.pas
	build/test/anim_test
	$(FPC) -obuild/test/dash_test tests/dash_test.pas
	build/test/dash_test
	$(FPC) -obuild/test/shapes_test tests/shapes_test.pas
	build/test/shapes_test
	$(FPC) -obuild/test/slideclip_test tests/slideclip_test.pas
	build/test/slideclip_test
	$(FPC) -obuild/test/mediatime_test tests/mediatime_test.pas
	build/test/mediatime_test
	$(FPC) -obuild/test/group_test tests/group_test.pas
	build/test/group_test
	$(FPC) -obuild/test/group_nest_test tests/group_nest_test.pas
	build/test/group_nest_test

gui:
	mkdir -p build
	lazbuild --ws=gtk2 --opt="-Fu$(abspath $(MKDOC))/src -Fu$(abspath $(MKGUI))/src -Fi$(abspath $(MKGUI))/src" gui/mkpresent.lpi

win:
	tools/cross-win64.sh

PREFIX ?= /usr/local
DESTDIR ?=
install: build/mkpresent
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/doc/mkpresent $(DESTDIR)$(PREFIX)/share/applications $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps
	install -m 755 build/mkpresent $(DESTDIR)$(PREFIX)/bin/mkpresent
	install -m 644 tools/mkpresent.desktop $(DESTDIR)$(PREFIX)/share/applications/mkpresent.desktop
	install -m 644 icons/mkpresent.svg $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps/mkpresent.svg
	for n in 16 32 48 64 128 256; do install -d $(DESTDIR)$(PREFIX)/share/icons/hicolor/$${n}x$${n}/apps; \
	  install -m 644 icons/mkpresent-$$n.png $(DESTDIR)$(PREFIX)/share/icons/hicolor/$${n}x$${n}/apps/mkpresent.png; done
	install -m 644 README.md LICENSE $(DESTDIR)$(PREFIX)/share/doc/mkpresent/

uninstall:
	rm -f $(PREFIX)/bin/mkpresent $(PREFIX)/share/applications/mkpresent.desktop $(PREFIX)/share/icons/hicolor/scalable/apps/mkpresent.svg
	rm -f $(foreach n,16 32 48 64 128 256,$(PREFIX)/share/icons/hicolor/$(n)x$(n)/apps/mkpresent.png)
	rm -f $(PREFIX)/share/doc/mkpresent/README.md $(PREFIX)/share/doc/mkpresent/LICENSE

deb: build/mkpresent
	tools/mkdeb.sh

installer:
	tools/cross-win64.sh installer

clean:
	rm -rf build
.PHONY: test gui clean win install uninstall deb installer
