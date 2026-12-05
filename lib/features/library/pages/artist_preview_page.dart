import 'package:material_ui/material_ui.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/widgets/sorted_list_view.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';

class const ArtistPreviewPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = MusicCacheController.instance;
    return SortedListView(
      title: '艺术家',
      subTitle: '共${c.artistCount}位艺术家',
      sections: c.artistSections,
      itemsMap: c.itemsMap.value,
      toRoute: AppRoutes.artistDetails,
      rwScrollOffset: c.rwScrollOffset,
    );
  }
}
