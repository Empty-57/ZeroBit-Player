import 'package:material_ui/material_ui.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/widgets/sorted_list_view.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';

class const AlbumPreviewPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = MusicCacheController.instance;
    return SortedListView(
      title: '专辑',
      subTitle: '共${c.albumCount}张专辑',
      sections: c.albumSections,
      itemsMap: c.itemsMap.value,
      toRoute: AppRoutes.albumDetails,
      rwScrollOffset: c.rwScrollOffset,
    );
  }
}
