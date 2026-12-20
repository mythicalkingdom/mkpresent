# mkpresent - a presentation program in Free Pascal / Lazarus, sibling of mkwrite
#   make test    headless tests of the model, ODP, and PDF export (plain fpc, no GUI)
#   make gui     build the program (build/mkpresent) with lazbuild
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

gui:
	mkdir -p build
	lazbuild --ws=gtk2 --opt="-Fu$(abspath $(MKDOC))/src -Fu$(abspath $(MKGUI))/src -Fi$(abspath $(MKGUI))/src" gui/mkpresent.lpi

clean:
	rm -rf build
.PHONY: test gui clean
