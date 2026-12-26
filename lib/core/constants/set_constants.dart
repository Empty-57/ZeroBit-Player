abstract class SortType() {
  static const int title = 0;
  static const int artist = 1;
  static const int album = 2;
  static const int duration = 3;
  static const int editTime = 4;
  static const int createTime = 5;
  static const int trackNumber = 6;
}

/// 专辑与艺术家预览页的排序方式
abstract class GroupSortType() {
  static const int name = 0;
  static const int songCount = 1;
  static const int duration = 2;
}

abstract class SpectrogramStyleType() {
  static const int none = 0;
  static const int rect = 1;
  static const int pixel = 2;
  static const int waveform = 3;
  static const int wave = 4;
}

abstract class LrcAlignmentType() {
  static const int left = 0;
  static const int center = 1;
  static const int right = 2;
}

abstract class PlayModeType() {
  static const int loop = 0;
  static const int queue = 1;
  static const int random = 2;
}

abstract class LyricSourceType() {
  static const int local = 0;
  static const int embedded = 1;
  static const int net = 2;
}
