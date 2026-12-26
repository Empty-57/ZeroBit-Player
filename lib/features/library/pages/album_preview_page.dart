import 'package:material_ui/material_ui.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/widgets/sorted_list_view.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';

class const AlbumPreviewPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = MusicCacheController.instance;
    final s = SettingController.instance;
    return SignalBuilder(
      builder: (_) => SortedListView(
        title: '专辑',
        subTitle: '共${c.albumCount}张专辑',
        sections: c.albumSections.value,
        itemsMap: c.itemsMap.value,
        toRoute: AppRoutes.albumDetails,
        rwScrollOffset: c.rwScrollOffset,
        sortType: s.albumSortType.value,
        isReverse: s.albumSortReverse.value,
        groupByLetter: s.albumGroupByLetter.value,
        onSortTypeChanged: (v) => s.setAlbumSortType(value: v),
        onReverseChanged: (v) => s.setAlbumSortReverse(value: v),
        onGroupByLetterChanged: (v) => s.setAlbumGroupByLetter(value: v),
      ),
    );
  }
}
