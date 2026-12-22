src_dir := $(dir $(lastword $(MAKEFILE_LIST)))

c_src := eth_test.c

ADD_incs += -I$(src_dir)/../../../src/eth

include $(inc_dir)/common.mk

default: log_requested_tgt $(bld_dir)/eth_test.elf $(bld_dir)/eth_test.hex $(bld_dir)/eth_test.dump

log_requested_tgt:
	@echo eth_test.hex>> $(bld_dir)/test_info

clean:
	$(RM) $(c_objs) $(asm_objs) \
		$(bld_dir)/eth_test.elf \
		$(bld_dir)/eth_test.hex \
		$(bld_dir)/eth_test.dump