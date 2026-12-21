//
//  macho_patch_cli.m
//  Vallum
//
//  Command line wrapper around LCPatchMachOSDKVersion, used by test_macho_sdk_patch.sh.
//  Usage: patch <path> <hex sdk version>
//

#import "MachOUtils.h"

int main(int argc, const char *argv[]) {
	@autoreleasepool {
		if (argc != 3) {
			fprintf(stderr, "usage: %s <path> <hex sdk version>\n", argv[0]);
			return 2;
		}
		uint32_t version = (uint32_t)strtoul(argv[2], NULL, 16);
		NSString *result = LCPatchMachOSDKVersion(argv[1], version);
		printf("%s\n", result.UTF8String);
	}
	return 0;
}
