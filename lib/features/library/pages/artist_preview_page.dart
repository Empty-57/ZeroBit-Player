import 'package:material_ui/material_ui.dart';
import 'package:signals/signals_flutter.dart';
import 'package:zerobit_player/core/constants/app_routes.dart';
import 'package:zerobit_player/core/widgets/sorted_list_view.dart';
import 'package:zerobit_player/features/library/controller/music_cache_ctrl.dart';
import 'package:zerobit_player/features/setting/controller/setting_ctrl.dart';

class const ArtistPreviewPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = MusicCacheController.instance;
    final s = SettingController.instance;
    return SignalBuilder(
      builder: (_) => SortedListView(
        title: '艺术家',
        subTitle: '共${c.artistCount}位艺术家',
        sections: c.artistSections.value,
        itemsMap: c.itemsMap.value,
        toRoute: AppRoutes.artistDetails,
        rwScrollOffset: c.rwScrollOffset,
        sortType: s.artistSortType.value,
        isReverse: s.artistSortReverse.value,
        groupByLetter: s.artistGroupByLetter.value,
        onSortTypeChanged: (v) => s.setArtistSortType(value: v),
        onReverseChanged: (v) => s.setArtistSortReverse(value: v),
        onGroupByLetterChanged: (v) => s.setArtistGroupByLetter(value: v),
      ),
    );
  }
}
