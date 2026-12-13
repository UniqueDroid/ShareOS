################################################################################
#
# shareos-mediamtx – MediaMTX (camera relay and recorder) for the system app
# "mediamtx"
#
################################################################################

# needs Go 1.27 (buildroot 2026.08.2 has 1.27.3). A new version needs a new
# hash of the vendored tarball: make shareos-mediamtx-source (it fails with
# "No hash found" and leaves the tarball in dl/shareos-mediamtx/)
SHAREOS_MEDIAMTX_VERSION = v1.22.1
SHAREOS_MEDIAMTX_SITE = https://github.com/bluenviron/mediamtx.git
SHAREOS_MEDIAMTX_SITE_METHOD = git
SHAREOS_MEDIAMTX_LICENSE = MIT
SHAREOS_MEDIAMTX_LICENSE_FILES = LICENSE
SHAREOS_MEDIAMTX_GOMOD = github.com/bluenviron/mediamtx
# modules through the Go module proxy (see shareos-tailscale); pure Go
SHAREOS_MEDIAMTX_GO_ENV = GOPROXY=https://proxy.golang.org,direct CGO_ENABLED=0
SHAREOS_MEDIAMTX_GO_ENV += $(SHAREOS_GO_ARCH_ENV)
SHAREOS_MEDIAMTX_BIN_NAME = mediamtx
# without the Raspberry Pi camera and its embedded helper programs
# (patches/shareos-mediamtx)
SHAREOS_MEDIAMTX_TAGS = shareos
SHAREOS_MEDIAMTX_LDFLAGS = -s -w

# what upstream's "go generate" fetches at build time, here as downloads with
# a hash: hls.js for the HLS player page (version and hash from
# internal/servers/hls/hlsjsdownloader) and the version text
SHAREOS_MEDIAMTX_HLSJS_VERSION = v1.7.4
SHAREOS_MEDIAMTX_EXTRA_DOWNLOADS = \
	https://github.com/video-dev/hls.js/releases/download/$(SHAREOS_MEDIAMTX_HLSJS_VERSION)/release.zip

define SHAREOS_MEDIAMTX_GENERATED
	test "$$(cat $(@D)/internal/servers/hls/hlsjsdownloader/VERSION)" = $(SHAREOS_MEDIAMTX_HLSJS_VERSION)
	$(UNZIP) -p $(SHAREOS_MEDIAMTX_DL_DIR)/release.zip dist/hls.min.js > $(@D)/internal/servers/hls/hls.min.js
	test -s $(@D)/internal/servers/hls/hls.min.js
	echo $(SHAREOS_MEDIAMTX_VERSION) > $(@D)/internal/core/VERSION
endef
SHAREOS_MEDIAMTX_POST_EXTRACT_HOOKS += SHAREOS_MEDIAMTX_GENERATED

$(eval $(golang-package))
