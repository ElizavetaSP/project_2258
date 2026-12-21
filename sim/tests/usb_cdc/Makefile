src_dir := $(dir $(lastword $(MAKEFILE_LIST)))

c_src := usb_cdc_test.c

ADD_incs += -I$(src_dir)/../../../src/usb

include $(inc_dir)/common.mk

default: log_requested_tgt $(bld_dir)/usb_cdc_test.elf $(bld_dir)/usb_cdc_test.hex $(bld_dir)/usb_cdc_test.dump

log_requested_tgt:
	@echo usb_cdc_test.hex>> $(bld_dir)/test_info

clean:
	$(RM) $(c_objs) $(asm_objs) \
		$(bld_dir)/usb_cdc_test.elf \
		$(bld_dir)/usb_cdc_test.hex \
		$(bld_dir)/usb_cdc_test.dump

