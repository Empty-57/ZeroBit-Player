import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zerobit_player/features/library/models/folder_tree_model.dart';

void main() {
  group('buildFolderRoots', () {
    test('按文件夹在前、文件在后排序（忽略大小写）并汇总 songCount', () {
      final rootPath = p.join('music_root');
      final subB = p.join(rootPath, 'b_album', 'track2.flac');
      final subA1 = p.join(rootPath, 'A_album', 'z.mp3');
      final subA2 = p.join(rootPath, 'A_album', 'a.flac');
      final rootFile = p.join(rootPath, 'single.wav');

      final roots = buildFolderRoots({
        rootPath: [subB, subA1, subA2, rootFile],
      });

      expect(roots, hasLength(1));
      final root = roots.single;
      expect(root.isFolder, isTrue);
      expect(root.songCount, 4);
      expect(root.children.map((n) => n.name).toList(), [
        'A_album',
        'b_album',
        'single',
      ]);

      final albumA = root.children.first;
      expect(albumA.songCount, 2);
      expect(albumA.children.map((n) => n.name).toList(), ['a', 'z']);
      expect(albumA.children.every((n) => !n.isFolder), isTrue);
    });
  });

  group('flattenVisibleRows', () {
    test('仅展平已展开目录并正确计算缩进竖线状态', () {
      final rootPath = p.join('music_root');
      final albumPath = p.join(rootPath, 'Album');
      final f1 = p.join(albumPath, '01.flac');
      final f2 = p.join(albumPath, '02.flac');
      final rootFile = p.join(rootPath, 'bonus.mp3');

      final roots = buildFolderRoots({
        rootPath: [f1, f2, rootFile],
      });

      // 仅展开根目录时，子目录里的文件不可见
      final collapsedRows = flattenVisibleRows(
        roots: roots,
        expandedPaths: {rootPath},
      );
      expect(collapsedRows.map((r) => r.node.name).toList(), [
        rootPath,
        'Album',
        'bonus',
      ]);
      expect(collapsedRows[0].lines, isEmpty);
      expect(collapsedRows[1].lines, [true]); // Album 后面还有 bonus
      expect(collapsedRows[2].lines, [false]); // bonus 是最后一个

      // 展开子目录后，子节点继承父级竖线状态
      final expandedRows = flattenVisibleRows(
        roots: roots,
        expandedPaths: {rootPath, albumPath},
      );
      expect(expandedRows.map((r) => r.node.name).toList(), [
        rootPath,
        'Album',
        '01',
        '02',
        'bonus',
      ]);
      expect(expandedRows[2].lines, [true, true]); // 01 后有 02，父级后有 bonus
      expect(expandedRows[3].lines, [true, false]); // 02 是末项，父级后有 bonus
      expect(expandedRows[2].parent?.name, 'Album');
    });
  });
}
