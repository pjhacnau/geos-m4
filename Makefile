AS       := /usr/local/sbin/zmac
PYTHON   := python3
BUILD    := build
SRC      := src
TOOLS    := tools

KERNEL_CMD := $(BUILD)/geos-m4.cmd
DESKTOP_SYS := $(BUILD)/desktop.sys
DMK        := $(BUILD)/geos-m4.dmk
BOOT_IMAGE ?= disk/boot-template.dmk
LEGACY_DESKTOP ?= 0

.PHONY: all clean check selftest banktest diskopentest filetest productionlaunch productiondesktop desktoplaunch directorytest desktopimage loadabletest desktoppagingtest viewertest utiltest
.DELETE_ON_ERROR:

all: $(KERNEL_CMD) $(DMK)

$(BUILD):
	mkdir -p $(BUILD)

KERNEL_INPUTS := $(SRC)/kernel/geos_m4.asm $(SRC)/include/platform.inc $(SRC)/include/geos.inc $(SRC)/kernel/disk.asm $(SRC)/kernel/filesystem.asm $(SRC)/kernel/launch.asm $(SRC)/kernel/desktop.asm $(SRC)/kernel/desktop_manager.asm $(SRC)/kernel/desktop_load_test.asm $(SRC)/kernel/desktop_launch_test.asm $(SRC)/kernel/bank.asm $(SRC)/kernel/common.asm $(SRC)/kernel/interrupt.asm $(SRC)/kernel/keyboard.asm $(SRC)/kernel/graphics.asm $(SRC)/kernel/mouse.asm $(SRC)/kernel/text.asm $(SRC)/kernel/screen.asm $(SRC)/kernel/bitmap.asm $(SRC)/kernel/sprites.asm $(SRC)/kernel/util.asm $(SRC)/kernel/util_test.asm $(SRC)/kernel/font.inc $(SRC)/kernel/cursor.inc $(SRC)/kernel/patterns.inc $(SRC)/kernel/gfxscene.inc $(TOOLS)/set_cmd_start.py $(TOOLS)/cmdfile.py

ifeq ($(LEGACY_DESKTOP),1)
$(KERNEL_CMD): $(KERNEL_INPUTS) | $(BUILD)
	$(AS) -z -I $(SRC)/include -I $(SRC)/kernel $(ASFLAGS) --oo cmd,lst -o $@ -o $(BUILD)/geos-m4.lst $<
	$(PYTHON) $(TOOLS)/set_cmd_start.py $@ 0xB000
else
$(KERNEL_CMD) $(DESKTOP_SYS) &: $(KERNEL_INPUTS) $(TOOLS)/package_desktop.py $(TOOLS)/extract_desktop_image.py | $(BUILD)
	$(AS) -z -I $(SRC)/include -I $(SRC)/kernel $(ASFLAGS) -DDESKTOP_IMAGE_BUILD --oo cmd,lst -o $(BUILD)/desktop-layout.cmd -o $(BUILD)/geos-m4.lst $(SRC)/kernel/geos_m4.asm
	$(PYTHON) $(TOOLS)/package_desktop.py $(BUILD)/desktop-layout.cmd $(BUILD)/geos-m4.lst $(KERNEL_CMD) $(DESKTOP_SYS)
endif

$(SRC)/kernel/font.inc: $(TOOLS)/gen_font.py resources/bsw9-font.bin
	$(PYTHON) $(TOOLS)/gen_font.py $@

$(SRC)/kernel/cursor.inc: $(TOOLS)/cursor_shape.py
	$(PYTHON) $(TOOLS)/cursor_shape.py $@

$(SRC)/kernel/patterns.inc: $(TOOLS)/gen_patterns.py resources/geos-patterns.bin
	$(PYTHON) $(TOOLS)/gen_patterns.py $@

$(SRC)/kernel/gfxscene.inc: $(TOOLS)/gfx_model.py $(TOOLS)/gen_font.py $(TOOLS)/gen_patterns.py $(TOOLS)/cursor_shape.py resources/bsw9-font.bin resources/geos-patterns.bin
	$(PYTHON) $(TOOLS)/gfx_model.py asm $@

$(DMK): $(KERNEL_CMD) $(if $(filter 0,$(LEGACY_DESKTOP)),$(DESKTOP_SYS)) $(BOOT_IMAGE) $(TOOLS)/build_dmk.py | $(BUILD)
	$(PYTHON) $(TOOLS)/build_dmk.py --boot-image $(BOOT_IMAGE) \
		--kernel $(KERNEL_CMD) $(if $(filter 0,$(LEGACY_DESKTOP)),--desktop $(DESKTOP_SYS)) --output $@

check: $(KERNEL_CMD) $(DMK)
	$(PYTHON) $(TOOLS)/test_boot_ranges.py
	$(PYTHON) $(TOOLS)/test_resources.py
	$(PYTHON) $(TOOLS)/test_clean_dmk.py $(BOOT_IMAGE) $(DMK)
	$(PYTHON) $(TOOLS)/inspect_cmd.py $(KERNEL_CMD)
	$(PYTHON) $(TOOLS)/check_dmk.py $(DMK) $(KERNEL_CMD)
	$(PYTHON) $(TOOLS)/check_geos_fs.py $(DMK) $(if $(filter 0,$(LEGACY_DESKTOP)),$(DESKTOP_SYS))

# Extract the application portion of a joint assembly for inspection.
desktopimage: $(KERNEL_CMD)
	$(AS) -z -I $(SRC)/include -I $(SRC)/kernel $(ASFLAGS) -DDESKTOP_IMAGE_BUILD --oo cmd,lst -o $(BUILD)/desktop-layout.cmd -o $(BUILD)/desktop-layout.lst $(SRC)/kernel/geos_m4.asm
	$(PYTHON) $(TOOLS)/extract_desktop_image.py $(BUILD)/desktop-layout.cmd $(BUILD)/desktop-layout.lst $(BUILD)/desktop.bin
	$(PYTHON) $(TOOLS)/test_desktop_image.py

loadabletest:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DLOADABLE_DESKTOP_SELFTEST"
	$(PYTHON) $(TOOLS)/run_loadable_desktop_test.py $(DMK)

clean:
	rm -rf $(BUILD)


# Boot the DISK_SELFTEST build in xtrs and check the disk round trip.
selftest:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DDISK_SELFTEST -DINT_SELFTEST -DKBD_SELFTEST -DGFX_SELFTEST -DMSE_SELFTEST"
	$(PYTHON) $(TOOLS)/run_selftest.py $(DMK)

# Boot the BANK_SELFTEST + APP_AREA_TEST build in xtrs: bank probing, RAM
# services, and that the kernel leaves the application area untouched.
banktest:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DBANK_SELFTEST -DAPP_AREA_TEST"
	$(PYTHON) $(TOOLS)/run_bank_selftest.py $(DMK)

diskopentest: all
	$(PYTHON) $(TOOLS)/run_disk_open_test.py $(DMK)

# Boot a GEOS_FILE_SELFTEST image with sequential and VLIR records on disk.
filetest:
	$(MAKE) clean
	$(MAKE) LEGACY_DESKTOP=1 ASFLAGS="-DGEOS_FILE_SELFTEST -DDESKTOP_SELFTEST"
	$(PYTHON) $(TOOLS)/run_file_selftest.py $(DMK)

# Exercise the non-selftest StartAppl path and its return to the interrupt loop.
productionlaunch:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DPRODUCTION_LAUNCH_SELFTEST"
	$(PYTHON) $(TOOLS)/run_production_launch_test.py $(DMK)

productiondesktop: all
	$(PYTHON) $(TOOLS)/run_production_desktop_test.py $(DMK)

desktoppagingtest: all
	$(PYTHON) $(TOOLS)/run_desktop_paging_test.py $(DMK)

viewertest: all
	$(PYTHON) $(TOOLS)/run_desktop_viewer_test.py $(DMK)

desktoplaunch:
	$(MAKE) clean
	$(MAKE) LEGACY_DESKTOP=1 ASFLAGS="-DDESKTOP_LAUNCH_SELFTEST"
	$(PYTHON) $(TOOLS)/run_desktop_launch_test.py $(DMK)

# Exercise the memory, math and number-display services through the call gate.
utiltest:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DUTIL_SELFTEST"
	$(PYTHON) $(TOOLS)/run_util_test.py $(DMK)

directorytest:
	$(MAKE) clean
	$(MAKE) LEGACY_DESKTOP=1 ASFLAGS="-DDIRECTORY_SELFTEST"
	$(PYTHON) $(TOOLS)/run_directory_test.py $(DMK)
