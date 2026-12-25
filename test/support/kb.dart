import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/scan/tree.dart';

const mb = 1000000;
const gb = 1000000000;

const testVariables = {
  '~': '/h',
  r'$TMP': '/private/var/folders/xx/yy/T',
  r'$CACHE': '/private/var/folders/xx/yy/C',
  r'$GOMODCACHE': '/h/go/pkg/mod',
  r'$GOCACHE': '/h/Library/Caches/go-build',
  r'$PNPM_STORE': '/h/Library/pnpm/store',
};

Future<ScanResult> scanFake(FakeDisk d) => Scanner(() => d, isolates: 0).scan(scanRoots('/h'));
