import 'dart:io';

import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:path/path.dart' as p;

/// Moves things between real temporary folders. Free space is what the test says.
class FakePlatform implements PlatformServices {
  FakePlatform({this.trashFolder = '/nowhere', this.apps = const [], this.access = true});

  final String trashFolder;
  final List<RunningApp> apps;
  bool access;
  VolumeFacts Function() facts = () => const VolumeFacts(total: 500000000000, free: 38000000000);
  void Function(String path)? beforeTrash;
  final trashed = <String>[], revealed = <String>[];
  int settingsOpened = 0;

  @override
  Future<TrashResult> trash(String path) async {
    beforeTrash?.call(path);
    var place = p.join(trashFolder, p.basename(path));
    while (FileSystemEntity.typeSync(place, followLinks: false) != FileSystemEntityType.notFound) {
      place = '$place 2';
    }
    try {
      _move(path, place);
    } on FileSystemException catch (e) {
      return TrashResult.failed(e.message);
    }
    trashed.add(path);
    return TrashResult.moved(place);
  }

  @override
  Future<String?> restore(String from, String to) async {
    if (FileSystemEntity.typeSync(to) != FileSystemEntityType.notFound) return 'Something is there';
    try {
      _move(from, to);
      return null;
    } on FileSystemException catch (e) {
      return e.message;
    }
  }

  static void _move(String from, String to) => FileSystemEntity.isDirectorySync(from)
      ? Directory(from).renameSync(to)
      : File(from).renameSync(to);

  @override
  Future<VolumeFacts> volumeFacts(String path) async => facts();
  @override
  Future<List<RunningApp>> runningApps() async => apps;
  @override
  Future<bool> fullDiskAccess() async => access;
  @override
  Future<void> openFullDiskAccessSettings() async => settingsOpened++;
  @override
  Future<void> reveal(String path) async => revealed.add(path);

  String? chosen;
  @override
  Future<String?> chooseFolder() async => chosen;
}
