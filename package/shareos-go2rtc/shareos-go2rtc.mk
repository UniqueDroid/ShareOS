################################################################################
#
# shareos-go2rtc – go2rtc (camera relay) for the system app "go2rtc"
#
################################################################################

# A new version needs a new hash of the vendored tarball: make
# shareos-go2rtc-source (it fails with "No hash found" and leaves the tarball
# in dl/shareos-go2rtc/)
SHAREOS_GO2RTC_VERSION = v1.10.0
SHAREOS_GO2RTC_SITE = https://github.com/AlexxIT/go2rtc.git
SHAREOS_GO2RTC_SITE_METHOD = git
SHAREOS_GO2RTC_LICENSE = MIT
SHAREOS_GO2RTC_LICENSE_FILES = LICENSE
SHAREOS_GO2RTC_GOMOD = github.com/AlexxIT/go2rtc
# modules through the Go module proxy (see shareos-tailscale); pure Go
SHAREOS_GO2RTC_GO_ENV = GOPROXY=https://proxy.golang.org,direct CGO_ENABLED=0
SHAREOS_GO2RTC_GO_ENV += $(SHAREOS_GO_ARCH_ENV)
SHAREOS_GO2RTC_BIN_NAME = go2rtc
SHAREOS_GO2RTC_LDFLAGS = -s -w

$(eval $(golang-package))
