# Build entry points. Use from the repository root:
#
#   make -C scripts/build images     build both container images
#   make -C scripts/build deps       clone pinned upstream trees, patch m1n1
#   make -C scripts/build avd-fw     out/avd-fw/apple/avd-fw-v2-clover.bin
#   make -C scripts/build kernel     out/kernel/Image.gz
#   make -C scripts/build m1n1       out/m1n1/*.macho
#   make -C scripts/build initramfs  out/initramfs/initramfs.gz
#   make -C scripts/build pack       out/boot/$(BOOTSET)/ (needs IBSS_IM4P, DT_IM4P once)
#   make -C scripts/build all        deps avd-fw kernel m1n1 pack
#   make -C scripts/build mesa       out/mesa/mesa-g11.tar.gz
#
# Every target always runs its script: the scripts and the tools inside them
# (git, kbuild, make, ninja) decide what is up to date. Variables such as
# BOOTSET, SPEAKERS, EXTRA_BOOTARGS, FW_DIR, AVD_FW_DIR, AVD_FW_SRC, IBSS_IM4P,
# DT_IM4P, PLATFORM and JOBS are passed through the environment; relative
# paths are taken relative to the repository root.

SH       := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ROOT     := $(abspath $(SH)/../..)
DOCKER   ?= docker
PLATFORM ?= linux/arm64
export PLATFORM DOCKER

.PHONY: all images builder-image mesa-image deps avd-fw kernel m1n1 initramfs pack mesa \
	kernel-clean mesa-clean clean

all: deps avd-fw kernel m1n1 pack

images: builder-image mesa-image

builder-image:
	cd $(ROOT) && $(DOCKER) build --platform $(PLATFORM) -t a12z-builder docker/builder

mesa-image:
	cd $(ROOT) && $(DOCKER) build --platform $(PLATFORM) -t a12z-mesa-builder docker/mesa

deps:
	cd $(ROOT) && $(SH)/deps.sh

avd-fw:
	cd $(ROOT) && $(SH)/build-avd-fw.sh

kernel:
	cd $(ROOT) && $(SH)/build-kernel.sh

m1n1:
	cd $(ROOT) && $(SH)/build-m1n1.sh

initramfs:
	cd $(ROOT) && $(SH)/build-initramfs.sh

pack:
	cd $(ROOT) && $(SH)/pack.sh

mesa:
	cd $(ROOT) && $(SH)/build-mesa.sh

# drop the kernel tree volume (next kernel build clones and patches again)
kernel-clean:
	$(DOCKER) volume rm a12z-src

# drop the Mesa tree volume (next Mesa build fetches and patches again)
mesa-clean:
	$(DOCKER) volume rm a12z-mesa

# build outputs only; build/ (clones) and the volumes stay
clean:
	rm -rf $(ROOT)/out
