AS       := /usr/local/sbin/zmac
PYTHON   := python3
BUILD    := build
SRC      := src
TOOLS    := tools

KERNEL_CMD := $(BUILD)/geos-m4.cmd
DMK        := $(BUILD)/geos-m4.dmk
BOOT_IMAGE ?= ../TRS80_LSDOS631L/LSDOS631L/L631BOOT.dsk

.PHONY: all clean check selftest banktest diskopentest filetest productionlaunch desktoplaunch directorytest
.DELETE_ON_ERROR:

all: $(KERNEL_CMD) $(DMK)

$(BUILD):
	mkdir -p $(BUILD)

$(KERNEL_CMD): $(SRC)/kernel/geos_m4.asm $(SRC)/include/platform.inc $(SRC)/include/geos.inc $(SRC)/kernel/disk.asm $(SRC)/kernel/filesystem.asm $(SRC)/kernel/launch.asm $(SRC)/kernel/desktop.asm $(SRC)/kernel/desktop_launch_test.asm $(SRC)/kernel/bank.asm $(SRC)/kernel/common.asm $(SRC)/kernel/interrupt.asm $(SRC)/kernel/keyboard.asm $(SRC)/kernel/graphics.asm $(SRC)/kernel/mouse.asm $(SRC)/kernel/text.asm $(SRC)/kernel/screen.asm $(SRC)/kernel/bitmap.asm $(SRC)/kernel/sprites.asm $(SRC)/kernel/font.inc $(SRC)/kernel/cursor.inc $(SRC)/kernel/patterns.inc $(SRC)/kernel/gfxscene.inc $(TOOLS)/set_cmd_start.py | $(BUILD)
	$(AS) -z -I $(SRC)/include -I $(SRC)/kernel $(ASFLAGS) --oo cmd,lst -o $@ -o $(BUILD)/geos-m4.lst $<
	$(PYTHON) $(TOOLS)/set_cmd_start.py $@ 0xB000

$(SRC)/kernel/font.inc: $(TOOLS)/gen_font.py
	$(PYTHON) $(TOOLS)/gen_font.py $@

$(SRC)/kernel/cursor.inc: $(TOOLS)/cursor_shape.py
	$(PYTHON) $(TOOLS)/cursor_shape.py $@

$(SRC)/kernel/gfxscene.inc: $(TOOLS)/gfx_model.py
	$(PYTHON) $(TOOLS)/gfx_model.py asm $@

$(DMK): $(KERNEL_CMD) $(BOOT_IMAGE) $(TOOLS)/build_dmk.py | $(BUILD)
	$(PYTHON) $(TOOLS)/build_dmk.py --boot-image $(BOOT_IMAGE) \
		--kernel $(KERNEL_CMD) --output $@

check: $(KERNEL_CMD) $(DMK)
	$(PYTHON) $(TOOLS)/test_boot_ranges.py
	$(PYTHON) $(TOOLS)/inspect_cmd.py $(KERNEL_CMD)
	$(PYTHON) $(TOOLS)/check_dmk.py $(DMK) $(KERNEL_CMD)
	$(PYTHON) $(TOOLS)/check_geos_fs.py $(DMK)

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
	$(MAKE) ASFLAGS="-DGEOS_FILE_SELFTEST -DDESKTOP_SELFTEST"
	$(PYTHON) $(TOOLS)/run_file_selftest.py $(DMK)

# Exercise the non-selftest StartAppl path and its return to the interrupt loop.
productionlaunch:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DPRODUCTION_LAUNCH_SELFTEST"
	$(PYTHON) $(TOOLS)/run_production_launch_test.py $(DMK)

desktoplaunch:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DDESKTOP_LAUNCH_SELFTEST"
	$(PYTHON) $(TOOLS)/run_desktop_launch_test.py $(DMK)

directorytest:
	$(MAKE) clean
	$(MAKE) ASFLAGS="-DDIRECTORY_SELFTEST"
	$(PYTHON) $(TOOLS)/run_directory_test.py $(DMK)
